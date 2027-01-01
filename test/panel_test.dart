import 'package:deep_link_testkit/deep_link_testkit.dart';
// Use SDK Material across Flutter 3.35+ without a third-party dependency.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('group, compare raw URIs, filter and copy sanitized history', (
    tester,
  ) async {
    final kit = DeepLinkTestkit(
      redactPathSegment: (i, _) => i == 1,
      navigate: (request) => request.observe(Uri.parse(request.uri.path)),
    );
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = call.arguments['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await kit.receive('https://app/demo/secret');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DeepLinkPanel(kit: kit)),
      ),
    );
    await tester.enterText(
      find.byKey(const Key('deep-link-input')),
      'https://app/demo/secret?code=secret',
    );
    await tester.enterText(
      find.byKey(const Key('expected-destination')),
      '/demo/secret2',
    );
    await tester.tap(find.text('Simulate'));
    await tester.pumpAndSettle();
    expect(find.text('Expected  /demo/REDACTED'), findsOneWidget);
    expect(find.text('Mismatch'), findsOneWidget);
    expect(find.textContaining('Dispatch '), findsWidgets);
    expect(find.textContaining('secret'), findsNothing);
    await tester.tap(find.text('all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('mismatches').last);
    await tester.pumpAndSettle();
    expect(find.text('#1  ·  App'), findsNothing);
    expect(find.text('#2  ·  Simulation'), findsOneWidget);
    await tester.tap(find.byTooltip('Copy sanitized JSON'));
    await tester.pumpAndSettle();
    expect(copied, kit.exportLog());
    expect(copied, isNot(contains('secret')));
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(kit.events, isEmpty);
    expect(find.text('No matching events'), findsOneWidget);
  });
}
