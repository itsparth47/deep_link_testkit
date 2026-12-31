import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:testkit_example/main.dart';

void main() {
  testWidgets('simulated protected link resumes after sign in', (tester) async {
    await tester.pumpWidget(const Demo());
    await tester.pumpAndSettle();
    final kit = tester.state<DemoState>(find.byType(Demo)).kit;
    await tester.enterText(
      find.byKey(const Key('deep-link-input')),
      'https://demo.example/items/42?token=secret',
    );
    await tester.tap(find.text('Simulate'));
    await tester.pumpAndSettle();
    final request = tester.state<DemoState>(find.byType(Demo)).pending!;
    request.expectDestination(Uri.parse('/login'));
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Item 42'), findsOneWidget);
    kit.expectDestination(Uri.parse('/items/42'), request: request);
  });
}
