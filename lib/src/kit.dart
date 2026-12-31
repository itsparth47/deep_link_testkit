import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'package:flutter/foundation.dart';

/// A policy for absolute app links and custom schemes.
class LinkPolicy {
  /// Each required parameter must occur exactly once and pass its predicate.
  const LinkPolicy({
    this.schemes = const {'https'},
    this.hosts,
    this.requiredParameters = const {},
    this.acceptPath,
  });

  /// Allowed lowercase schemes.
  final Set<String> schemes;

  /// Allowed lowercase hosts. Null accepts any nonempty host.
  final Set<String>? hosts;

  /// Predicates receive decoded values.
  final Map<String, bool Function(String)> requiredParameters;

  /// Optional check on the encoded path.
  final bool Function(String)? acceptPath;

  /// Throws a source-free FormatException on invalid input.
  Uri validate(String input) {
    try {
      if (RegExp(r'[\s\\]|%(?![0-9a-fA-F]{2})').hasMatch(input)) {
        throw const FormatException();
      }
      final uri = Uri.parse(input);
      if (!schemes.contains(uri.scheme) ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          !(hosts?.contains(uri.host) ?? true) ||
          !(acceptPath?.call(uri.path) ?? true)) {
        throw const FormatException();
      }
      final params = uri.queryParametersAll;
      for (final rule in requiredParameters.entries) {
        final values = params[rule.key];
        if (values == null ||
            values.length != 1 ||
            values.single.isEmpty ||
            !rule.value(values.single)) {
          throw const FormatException();
        }
      }
      return uri;
    } on FormatException {
      throw const FormatException('Invalid URI, path or parameters');
    }
  }
}

/// One chronological diagnostic.
enum LinkStage {
  /// Input failed validation.
  rejected,

  /// Validated input.
  received,

  /// Repeated input within the configured window.
  duplicate,

  /// Application reported an authentication redirect.
  authRedirect,

  /// Navigation callback returned.
  dispatched,

  /// Navigation callback threw.
  failed,

  /// Router reported a route.
  destination,
}

/// Immutable display data shared by the panel and JSON export.
class LinkEvent {
  LinkEvent._(
    this.time,
    this.stage,
    this.location,
    LinkRequest? request,
    this.expected,
    this.matches,
  ) : id = request?.id,
      simulated = request?.simulated,
      elapsed = request?._timer.elapsed;

  /// Time from the supplied clock.
  final DateTime time;

  /// Kind of observation.
  final LinkStage stage;

  /// Sanitized URI or a fixed placeholder.
  final String location;

  /// Request number, or null for independent router observations.
  final int? id;

  /// Null for independent observations, false for app-supplied input.
  final bool? simulated;

  /// Time since dispatch began, including any later observations.
  final Duration? elapsed;

  /// Sanitized target supplied when this request started.
  final String? expected;

  /// Exact URI comparison before redaction, only for expected destinations.
  final bool? matches;

  /// Serialize only display data.
  Map<String, Object?> toJson() => {
    'time': time.toUtc().toIso8601String(),
    'id': id,
    'simulated': simulated,
    'stage': stage.name,
    'location': location,
    'elapsedUs': elapsed?.inMicroseconds,
    'expected': expected,
    'matches': matches,
  };
}

/// A single dispatch. Keep this handle through redirects and async boundaries.
class LinkRequest {
  LinkRequest._(this.uri, this.id, this.simulated, this._kit, this._expected)
    : _generation = _kit._generation;

  /// Original validated URI. Treat as sensitive.
  final Uri uri;

  /// Unique within this kit, including across clears.
  final int id;

  /// Whether this request originated from simulation.
  final bool simulated;
  final DeepLinkTestkit _kit;
  final Uri? _expected;
  final int _generation;
  final _timer = Stopwatch()..start();
  Uri? _actual;
  bool _dispatched = false;
  bool _failed = false;

  /// False after failure, clear or disposal.
  bool get isActive =>
      !_failed && !_kit._closed && _generation == _kit._generation;

  /// Record the guard target before redirecting.
  void authRedirect(Uri target) =>
      _kit._add(LinkStage.authRedirect, target, this);

  /// Report a committed route explicitly when the router delivers it later.
  void observe(Uri? location) => _kit.observe(location, request: this);

  /// Check only this request's last committed route after dispatch and settling.
  /// Omit [expected] to use the target supplied at injection.
  void expectDestination([Uri? expected]) {
    final target = expected ?? _expected;
    if (target == null) throw ArgumentError('Provide an expected destination');
    if (!isActive || !_dispatched) {
      throw StateError('Request #$id is incomplete or invalidated');
    }
    _kit._check(target, _actual, 'Request #$id');
  }
}

/// Validates and dispatches links, retaining a bounded in-memory history.
class DeepLinkTestkit extends ChangeNotifier {
  /// Duplicates are flagged and still dispatched.
  DeepLinkTestkit({
    required this.navigate,
    this.policy = const LinkPolicy(),
    this.capacity = 100,
    this.duplicateWindow = const Duration(seconds: 2),
    Set<String> visibleParameters = const {},
    this.redactPathSegment,
    DateTime Function()? clock,
  }) : visibleParameters = Set.unmodifiable(visibleParameters),
       _clock = clock ?? DateTime.now {
    if (capacity < 1) {
      throw RangeError.value(capacity, 'capacity', 'Must be positive');
    }
    if (duplicateWindow.isNegative) throw ArgumentError.value(duplicateWindow);
  }

  /// App-owned dispatch function.
  final FutureOr<void> Function(LinkRequest) navigate;

  /// Validation rules.
  final LinkPolicy policy;

  /// Maximum events and maximum distinct recent URIs.
  final int capacity;

  /// Sliding interval measured from the last identical validated URI.
  final Duration duplicateWindow;

  /// Only these exact query names may display values.
  final Set<String> visibleParameters;

  /// Return true to mask a decoded segment at its zero-based position.
  /// Applies to all diagnostics. A throwing predicate hides the entire URI.
  final bool Function(int index, String segment)? redactPathSegment;

  final DateTime Function() _clock;
  final _events = Queue<LinkEvent>();
  final _recent = <Uri, DateTime>{};
  int _serial = 0;
  int _generation = 0;
  bool _closed = false;
  Uri? _current;

  /// Oldest first, immutable snapshot.
  List<LinkEvent> get events => List.unmodifiable(_events);

  /// Chronological JSON of the bounded sanitized timeline.
  String exportLog() => const JsonEncoder.withIndent('  ').convert(events);

  String _display(Uri uri) {
    try {
      final redact = redactPathSegment;
      final segments = uri.pathSegments;
      final clean = uri
          .replace(
            userInfo: '',
            pathSegments: redact == null || uri.path.isEmpty
                ? null
                : [
                    for (var i = 0; i < segments.length; i++)
                      redact(i, segments[i]) ? 'REDACTED' : segments[i],
                  ],
            queryParameters: {
              for (final e in uri.queryParametersAll.entries)
                e.key: visibleParameters.contains(e.key)
                    ? e.value
                    : List.filled(e.value.length, 'REDACTED'),
            },
          )
          .removeFragment();
      final result = clean.toString().replaceFirst(RegExp(r'\?$'), '');
      // Uri.replace(pathSegments:) drops the slash on relative route names.
      return uri.path.startsWith('/') &&
              !uri.hasAuthority &&
              !uri.hasScheme &&
              !result.startsWith('/')
          ? '/$result'
          : result;
    } catch (_) {
      return '[redacted]';
    }
  }

  void _add(LinkStage stage, Uri? uri, [LinkRequest? request]) {
    if (_closed || request != null && !request.isActive) return;
    final expected = request?._expected;
    if (_events.length == capacity) _events.removeFirst();
    _events.add(
      LinkEvent._(
        _clock(),
        stage,
        uri == null ? '—' : _display(uri),
        request,
        expected == null ? null : _display(expected),
        expected != null && stage == LinkStage.destination
            ? expected == uri
            : null,
      ),
    );
    notifyListeners();
  }

  /// Inject a synthetic link without asking the OS to resolve it.
  Future<LinkRequest> simulate(String input, {Uri? expectedDestination}) =>
      _run(input, true, expectedDestination);

  /// Forward a link supplied by an application or provider.
  Future<LinkRequest> receive(String input, {Uri? expectedDestination}) =>
      _run(input, false, expectedDestination);

  Future<LinkRequest> _run(String input, bool simulated, Uri? expected) async {
    if (_closed) throw StateError('Testkit disposed');
    final id = ++_serial;
    late final Uri uri;
    try {
      uri = policy.validate(input);
    } on FormatException {
      _add(
        LinkStage.rejected,
        null,
        LinkRequest._(Uri(), id, simulated, this, expected),
      );
      rethrow;
    }
    final request = LinkRequest._(uri, id, simulated, this, expected);
    final now = _clock();
    _recent.removeWhere(
      (_, t) => now.isBefore(t) || now.difference(t) > duplicateWindow,
    );
    final repeated = _recent.remove(uri) != null;
    if (_recent.length == capacity) _recent.remove(_recent.keys.first);
    _recent[uri] = now;
    _add(LinkStage.received, uri, request);
    if (repeated) _add(LinkStage.duplicate, uri, request);
    if (!request.isActive) return request;
    try {
      // Zone-local context survives awaits without a global "last request".
      await runZoned(() => navigate(request), zoneValues: {this: request});
      request._dispatched = true;
      _add(LinkStage.dispatched, uri, request);
      return request;
    } catch (_) {
      _add(LinkStage.failed, null, request);
      request._failed = true;
      rethrow;
    }
  }

  /// Record a committed route, using the dispatch zone unless explicitly tagged.
  /// Null invalidates unnamed routes. Stale handles produce no events.
  void observe(Uri? location, {LinkRequest? request}) {
    request ??= Zone.current[this] as LinkRequest?;
    _record(location, request);
  }

  /// Record a router notification without inferring its origin from the zone.
  void observeRouter(Uri? location, {LinkRequest? request}) =>
      _record(location, request);

  void _record(Uri? location, LinkRequest? request) {
    if (_closed) return;
    if (request != null) {
      if (!identical(request._kit, this)) {
        throw ArgumentError('Foreign request');
      }
      if (!request.isActive) return;
      request._actual = location;
    }
    _current = location;
    _add(LinkStage.destination, location, request);
  }

  void _check(Uri expected, Uri? actual, String label) {
    if (actual != expected) {
      throw StateError(
        '$label expected ${_display(expected)}, observed ${actual == null ? "no named route" : _display(actual)}',
      );
    }
  }

  /// Check the last observation for one request, never a previous route.
  void expectDestination(Uri expected, {required LinkRequest request}) {
    if (!identical(request._kit, this)) throw ArgumentError('Foreign request');
    request.expectDestination(expected);
  }

  /// Check global router state only. This cannot prove a link navigated.
  void expectCurrentDestination(Uri expected) =>
      _check(expected, _current, 'Router');

  /// Invalidate request handles and forget history, route and duplicate cache.
  /// In-flight app callbacks are not cancelled.
  void clear() {
    _generation++;
    _events.clear();
    _recent.clear();
    _current = null;
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    clear();
    super.dispose();
  }
}
