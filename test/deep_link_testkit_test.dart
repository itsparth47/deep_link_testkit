import 'package:deep_link_testkit/deep_link_testkit.dart';
// Use SDK Material across Flutter 3.35+ without a third-party dependency.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('allowlist protects repeated and encoded keys and strips fragments', () {
    final kit = DeepLinkTestkit(
      navigate: (_) {},
      visibleParameters: const {'page'},
    );
    kit.observe(Uri.parse('/items?page=2&%74oken=one&token=two#three'));
    expect(
      kit.events.single.location,
      '/items?page=2&token=REDACTED&token=REDACTED',
    );
  });
  test('delegate listener detaches and errors invalidate previous matches', () {
    final route = ValueNotifier<Uri?>(Uri.parse('/'));
    final kit = DeepLinkTestkit(navigate: (_) {});
    final adapter = GoRouterAdapter(kit, route, () => route.value);
    kit.expectCurrentDestination(Uri.parse('/'));
    route.value = null;
    expect(
      () => kit.expectCurrentDestination(Uri.parse('/')),
      throwsStateError,
    );
    adapter.dispose();
    route.value = Uri.parse('/other');
    expect(kit.events.length, 2);
    route.dispose();
    kit.dispose();
  });
  test('reject malformed and ambiguous parameters before dispatch', () async {
    final kit = DeepLinkTestkit(
      navigate: (_) => fail('unexpected dispatch'),
      policy: LinkPolicy(
        hosts: const {'app'},
        requiredParameters: {'id': (s) => int.tryParse(s) != null},
      ),
    );
    for (final input in [
      '/x',
      'http://app?id=1',
      'https://other?id=1',
      'https://app?id=%',
      'https://app',
      'https://app?id=a',
      'https://app?id=2&id=3',
      'https://user:secret@app?id=1',
    ]) {
      await expectLater(kit.simulate(input), throwsFormatException);
    }
    expect(
      kit.events.every(
        (e) => e.stage == LinkStage.rejected && e.location == '—',
      ),
      isTrue,
    );
  });
  test('bounded timeline, duplicate window and guard correlation', () async {
    var now = DateTime.utc(2026);
    final kit = DeepLinkTestkit(
      capacity: 7,
      clock: () => now,
      navigate: (r) {
        expect(r.uri.queryParameters['token'], 'secret');
        r.authRedirect(Uri.parse('/login?returnUrl=secret#secret'));
      },
    );
    const input = 'https://app/x?token=secret#secret';
    await kit.receive(input);
    await kit.simulate(input);
    expect(kit.events.first.simulated, isFalse);
    expect(
      kit.events.where((e) => e.stage == LinkStage.duplicate).single.id,
      2,
    );
    expect(kit.events.last.simulated, isTrue);
    expect(kit.events.map((e) => e.location).join(), isNot(contains('secret')));
    now = now.add(const Duration(seconds: 3));
    await kit.simulate(input);
    expect(kit.events.length, 7);
    expect(kit.events.where((e) => e.id == 3).length, 3);
    expect(
      () => kit.expectCurrentDestination(Uri.parse('/login')),
      throwsStateError,
    );
    kit.clear();
    expect(kit.events, isEmpty);
  });
  test(
    'failure propagates without logging error or leaking assertion values',
    () async {
      final kit = DeepLinkTestkit(navigate: (_) => throw StateError('secret'));
      await expectLater(kit.simulate('https://app'), throwsStateError);
      expect(kit.events.last.stage, LinkStage.failed);
      kit.observe(Uri.parse('/x?a=secret'));
      expect(
        () => kit.expectCurrentDestination(Uri.parse('/x?a=secret2')),
        throwsA(
          predicate((e) => e is StateError && !e.toString().contains('secret')),
        ),
      );
    },
  );
  testWidgets('named Navigator push, pop and panel validation', (tester) async {
    final key = GlobalKey<NavigatorState>();
    late LinkRequest pushed;
    final kit = DeepLinkTestkit(
      navigate: (r) {
        pushed = r;
        TestkitNavigatorObserver.push(key, r.uri.path);
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        navigatorObservers: [TestkitNavigatorObserver(kit)],
        home: Scaffold(body: DeepLinkPanel(kit: kit)),
        routes: {'/x': (_) => const Scaffold(body: Text('Details'))},
      ),
    );
    await tester.tap(find.text('Simulate'));
    await tester.pumpAndSettle();
    expect(find.text('Simulation failed'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('deep-link-input')),
      'https://app/x',
    );
    await tester.tap(find.text('Simulate'));
    await tester.pumpAndSettle();
    pushed.expectDestination(Uri.parse('/x'));
    key.currentState!.pop();
    await tester.pumpAndSettle();
    kit.expectCurrentDestination(Uri.parse('/'));
  });
}
