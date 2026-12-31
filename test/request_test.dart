import 'dart:async';
import 'dart:convert';
import 'package:deep_link_testkit/deep_link_testkit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final route = Uri.parse('/items');
  test(
    'a prior, unrelated or unnamed route cannot satisfy a request',
    () async {
      final kit = DeepLinkTestkit(navigate: (_) {});
      kit.observe(route);
      final request = await kit.simulate(
        'https://demo/items',
        expectedDestination: route,
      );
      kit.observe(route);
      kit.expectCurrentDestination(route);
      expect(() => request.expectDestination(), throwsStateError);
      request.observe(route);
      request.expectDestination();
      request.observe(null);
      expect(
        () => kit.expectDestination(route, request: request),
        throwsStateError,
      );
      final other = DeepLinkTestkit(navigate: (_) {});
      expect(() => other.observe(route, request: request), throwsArgumentError);
      expect(
        () => other.expectDestination(route, request: request),
        throwsArgumentError,
      );
    },
  );
  test('two overlapping dispatch zones complete in reverse order', () async {
    final first = Completer<void>();
    final last = Completer<void>();
    late DeepLinkTestkit kit;
    kit = DeepLinkTestkit(
      navigate: (request) async {
        await (request.simulated ? first : last).future;
        request.authRedirect(Uri.parse('/login'));
        kit.observe(Uri.parse(request.uri.path));
      },
    );
    final a = kit.simulate('https://demo/a');
    final b = kit.receive('https://demo/b');
    last.complete();
    final rb = await b;
    first.complete();
    final ra = await a;
    ra.expectDestination(Uri.parse('/a'));
    rb.expectDestination(Uri.parse('/b'));
    expect(() => ra.expectDestination(Uri.parse('/b')), throwsStateError);
    expect(kit.events.map((e) => e.id), [1, 2, 2, 2, 2, 1, 1, 1]);
    expect(kit.events.last.elapsed, isNotNull);
  });

  test(
    'router metadata correlates delayed commits even outside dispatch',
    () async {
      final routeState = ValueNotifier<Uri?>(route);
      final kit = DeepLinkTestkit(navigate: (_) {});
      LinkRequest? tag;
      final adapter = GoRouterAdapter(
        kit,
        routeState,
        () => routeState.value,
        readRequest: () => tag,
      );
      final a = await kit.simulate('https://demo/a');
      final b = await kit.simulate('https://demo/b');
      tag = b;
      routeState.value = Uri.parse('/b');
      tag = a;
      routeState.value = Uri.parse('/a');
      tag = null;
      routeState.value = route;
      a.expectDestination(Uri.parse('/a'));
      b.expectDestination(Uri.parse('/b'));
      kit.expectCurrentDestination(route);
      adapter.dispose();
      routeState.dispose();
    },
  );

  for (final dispose in [false, true]) {
    test(
      '${dispose ? "dispose" : "clear"} invalidates pending, delayed and completed requests',
      () async {
        final gate = Completer<void>();
        late DeepLinkTestkit kit;
        kit = DeepLinkTestkit(
          navigate: (r) async {
            if (r.id == 2) await gate.future;
            r.authRedirect(Uri.parse('/login'));
            kit.observe(route);
          },
        );
        const input = 'https://demo/items';
        final previous = await kit.simulate(input);
        final pending = kit.simulate(input);
        if (dispose) {
          kit.dispose();
        } else {
          kit.clear();
        }
        previous.observe(route);
        gate.complete();
        final old = await pending;
        old.authRedirect(route);
        expect(old.isActive, isFalse);
        expect(() => previous.expectDestination(route), throwsStateError);
        expect(() => kit.expectCurrentDestination(route), throwsStateError);
        expect(kit.events, isEmpty);
        if (dispose) {
          await expectLater(kit.simulate(input), throwsStateError);
        } else {
          final fresh = await kit.simulate(input);
          expect(fresh.id, 3);
          expect(
            kit.events.any((e) => e.stage == LinkStage.duplicate),
            isFalse,
          );
          fresh.expectDestination(route);
        }
      },
    );
  }
  test('failed navigation cannot later succeed or record events', () async {
    late LinkRequest handle;
    final kit = DeepLinkTestkit(
      navigate: (r) async {
        handle = r;
        r.observe(route);
        expect(() => r.expectDestination(route), throwsStateError);
        throw StateError('error');
      },
    );
    await expectLater(kit.simulate('https://demo'), throwsStateError);
    handle.observe(route);
    expect(() => handle.expectDestination(route), throwsStateError);
    expect(kit.events.last.stage, LinkStage.failed);
  });
  test(
    'sensitive routes stay masked even when identical-looking destinations differ',
    () async {
      final kit = DeepLinkTestkit(
        redactPathSegment: (i, s) => i > 0,
        navigate: (r) {
          r.authRedirect(Uri.parse('/login/secret?next=secret'));
          r.observe(Uri.parse('/reset/secret2?code=secret#secret'));
        },
      );
      final request = await kit.simulate(
        'https://demo/reset/%73ecret%2Fsecret?token=secret&token=secret#secret',
        expectedDestination: Uri.parse('/reset/secret1?code=secret#secret'),
      );
      final log = kit.exportLog();
      expect(log.toLowerCase(), isNot(contains('secret')));
      expect(jsonDecode(log), hasLength(4));
      final event = kit.events.singleWhere(
        (e) => e.stage == LinkStage.destination,
      );
      expect(event.location, '/reset/REDACTED?code=REDACTED');
      expect(event.expected, event.location);
      expect(event.matches, isFalse);
      expect(
        () => request.expectDestination(),
        throwsA(
          predicate((e) => e is StateError && !e.toString().contains('secret')),
        ),
      );
      kit.observe(Uri.parse('https://secret:secret@demo/path/secret'));
      expect(kit.exportLog(), isNot(contains('secret')));
    },
  );
  test(
    'throwing redactor fails closed and raw validation errors stay out of JSON',
    () async {
      final kit = DeepLinkTestkit(
        navigate: (_) {},
        redactPathSegment: (_, s) => throw StateError(s),
      );
      await kit.receive('https://demo/secret');
      await expectLater(
        kit.simulate('malformed secret'),
        throwsFormatException,
      );
      expect(kit.exportLog(), isNot(contains('secret')));
      expect(kit.events.first.location, '[redacted]');
    },
  );
}
