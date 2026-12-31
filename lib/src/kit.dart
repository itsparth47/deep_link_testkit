import 'dart:async';
import 'dart:collection';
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

/// Immutable display data. No raw query values by default.
class LinkEvent {
  const LinkEvent._(
    this.time,
    this.stage,
    this.location,
    this.id,
    this.simulated,
  );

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
}

/// Explicit request context safe to pass across asynchronous guards.
class LinkRequest {
  LinkRequest._(this.uri, this.id, this.simulated, this._kit);

  /// Original validated URI. Treat as sensitive.
  final Uri uri;

  /// Unique within this kit.
  final int id;

  /// Whether this request originated from simulation.
  final bool simulated;
  final DeepLinkTestkit _kit;

  /// Record the guard's target before redirecting.
  void authRedirect(Uri target) =>
      _kit._add(LinkStage.authRedirect, target, this);
}

/// Validates and dispatches links, retaining a bounded in-memory history.
class DeepLinkTestkit extends ChangeNotifier {
  /// Duplicates are flagged and still dispatched.
  DeepLinkTestkit({
    required this.navigate,
    this.policy = const LinkPolicy(),
    this.capacity = 100,
    this.duplicateWindow = const Duration(seconds: 2),
    this.visibleParameters = const {},
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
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
  final DateTime Function() _clock;
  final _events = Queue<LinkEvent>();
  final _recent = <Uri, DateTime>{};
  int _serial = 0;
  bool _closed = false;
  Uri? _current;

  /// Oldest first, immutable snapshot.
  List<LinkEvent> get events => List.unmodifiable(_events);

  String _display(Uri uri) {
    try {
      final clean = uri
          .replace(
            userInfo: '',
            queryParameters: {
              for (final e in uri.queryParametersAll.entries)
                e.key: visibleParameters.contains(e.key)
                    ? e.value
                    : List.filled(e.value.length, 'REDACTED'),
            },
          )
          .removeFragment();
      return clean.toString().replaceFirst(RegExp(r'\?$'), '');
    } on FormatException {
      return '[invalid]';
    }
  }

  void _add(LinkStage stage, Uri? uri, [LinkRequest? request]) {
    if (_closed) return;
    if (_events.length == capacity) _events.removeFirst();
    _events.add(
      LinkEvent._(
        _clock(),
        stage,
        uri == null ? '—' : _display(uri),
        request?.id,
        request?.simulated,
      ),
    );
    notifyListeners();
  }

  /// Inject a synthetic link without asking the OS to resolve it.
  Future<void> simulate(String input) => _run(input, true);

  /// Forward a link supplied by an application or provider.
  Future<void> receive(String input) => _run(input, false);
  Future<void> _run(String input, bool simulated) async {
    if (_closed) throw StateError('Testkit disposed');
    final id = ++_serial;
    late final Uri uri;
    try {
      uri = policy.validate(input);
    } on FormatException {
      _add(LinkStage.rejected, null, LinkRequest._(Uri(), id, simulated, this));
      rethrow;
    }
    final request = LinkRequest._(uri, id, simulated, this);
    final now = _clock();
    _recent.removeWhere(
      (_, t) => now.isBefore(t) || now.difference(t) > duplicateWindow,
    );
    final repeated = _recent.remove(uri) != null;
    if (_recent.length == capacity) _recent.remove(_recent.keys.first);
    _recent[uri] = now;
    _add(LinkStage.received, uri, request);
    if (repeated) _add(LinkStage.duplicate, uri, request);
    try {
      await navigate(request);
      _add(LinkStage.dispatched, uri, request);
    } catch (_) {
      _add(LinkStage.failed, null, request);
      rethrow;
    }
  }

  /// Record the actual route. Null invalidates an unnamed destination.
  void observe(Uri? location) {
    if (_closed) return;
    _current = location;
    _add(LinkStage.destination, location);
  }

  /// Check the last observed URI including its full query, after settling.
  void expectDestination(Uri expected) {
    if (_current != expected) {
      throw StateError(
        'Expected ${_display(expected)}, observed ${_current == null ? "no named route" : _display(_current!)}',
      );
    }
  }

  /// Forget history, destination and duplicate cache.
  void clear() {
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
