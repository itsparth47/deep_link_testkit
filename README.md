# deep_link_testkit

[![pub.dev](https://img.shields.io/pub/v/deep_link_testkit.svg)](https://pub.dev/packages/deep_link_testkit)
[![Flutter checks](https://github.com/itsparth47/deep_link_testkit/actions/workflows/ci.yml/badge.svg)](https://github.com/itsparth47/deep_link_testkit/actions/workflows/ci.yml)
![Flutter 3.35+](https://img.shields.io/badge/Flutter-3.35%2B-02569B)
![Dart 3.9+](https://img.shields.io/badge/Dart-3.9%2B-0175C2)
[![License MIT](https://img.shields.io/badge/license-MIT-green)](https://github.com/itsparth47/deep_link_testkit/blob/main/LICENSE)

Simulate a link in a Flutter app and check where **that request** landed.
A previous visit to the same page cannot satisfy the assertion. Follow guards,
duplicates and route changes in a debug panel or inspect the sanitized JSON
in tests. Bring your own link provider and state management.

## See a sign-in redirect

| Waiting at the sign-in guard | Same request after sign-in |
| --- | --- |
| ![Request waiting at login with a masked token](https://raw.githubusercontent.com/itsparth47/deep_link_testkit/main/doc/screenshots/redirect.png) | ![Request matched the expected item page](https://raw.githubusercontent.com/itsparth47/deep_link_testkit/main/doc/screenshots/destination.png) |

From a checkout, run `flutter pub get`, then `cd example && flutter run -d macos`
on a Mac with Xcode. Enter `https://demo.example/items/42?token=sample` and
expected destination `/items/42`. Press **Simulate**, then **Sign in**.
The initial mismatch changes to a match when the router commits the item page.
The [example](https://github.com/itsparth47/deep_link_testkit/blob/main/example/lib/main.dart) uses mock authentication.

## Choose the right test

| Question | Tool | What it checks |
| --- | --- | --- |
| Are my domain and platform settings correct? | [Flutter DevTools](https://docs.flutter.dev/tools/devtools/deep-links) | Android App Links and iOS universal link configuration |
| Does the OS open my installed app? | [deeplink_cli](https://pub.dev/packages/deeplink_cli), ADB or simctl | External URL delivery on a device or simulator |
| Did this specific link survive the auth guard? | deep_link_testkit | In-process validation, duplicate detection, redirect trace and destination assertion |
| Is the expected screen visible? | Flutter widget or integration tests | Rendered UI after navigation |

## Quick start with Navigator

Install the [published package](https://pub.dev/packages/deep_link_testkit) from your Flutter app directory.

```sh
flutter pub add deep_link_testkit
```

Alternatively, add the dependency to `pubspec.yaml` and run `flutter pub get`.

```yaml
dependencies:
  deep_link_testkit: ^0.1.0
```

Flutter is the kit's only runtime dependency. Enable `uses-material-design: true`
under `flutter:` in your app's pubspec for the panel icons. Flutter 3.50.4
marks the built-in Material import deprecated. This release keeps that import
for compatibility with Flutter 3.35.0 and scopes the exception to that line.

Use one kit per stack. Register the observer and key on your MaterialApp.
This example accepts only item links with a single numeric ID.

```dart
import 'package:deep_link_testkit/deep_link_testkit.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

final key = GlobalKey<NavigatorState>();
final kit = DeepLinkTestkit(
  policy: LinkPolicy(
    hosts: const {'demo.example'},
    acceptPath: (path) => path == '/item',
    requiredParameters: {'id': (s) => int.tryParse(s) != null},
  ),
  navigate: (request) {
    TestkitNavigatorObserver.push(key, request.uri.path);
  },
);
final app = MaterialApp(
  navigatorKey: key,
  navigatorObservers: [TestkitNavigatorObserver(kit)],
  home: Scaffold(body: DeepLinkPanel(kit: kit)),
  routes: {'/item': (_) => const Scaffold(body: Text('Item'))},
);
```

In a widget test, wait for navigation to settle before checking the request.

```dart
await tester.pumpWidget(app);
final request = await kit.simulate(
  'https://demo.example/item?id=42',
  expectedDestination: Uri.parse('/item'),
);
await tester.pumpAndSettle();
request.expectDestination();
expect(find.text('Item'), findsOneWidget);
```

Alternatively call `request.expectDestination(Uri.parse('/item'))` or
`kit.expectDestination(Uri.parse('/item'), request: request)`. These compare
the full URI including query and fragment before redaction. Passing a target
at injection enables panel comparisons. You still call the assertion yourself.

**Migration from the initial preview** — global checks are now named
`kit.expectCurrentDestination(uri)`. They only check current router state.
`simulate` and `receive` return `Future<LinkRequest>` once dispatch finishes.
Dispatch completion does not guarantee a route commit.

## go_router and asynchronous guards

In the dispatch callback, use `router.go(target, extra: request)` for a validated
target. Attach the adapter once after creating the router. Its public callback
interface keeps go_router optional.

```dart
final delegate = router.routerDelegate;
final adapter = GoRouterAdapter(
  kit,
  delegate,
  () {
    final match = delegate.currentConfiguration;
    return match.isEmpty || match.isError ? null : match.uri;
  },
  readRequest: () {
    final extra = delegate.currentConfiguration.extra;
    return extra is LinkRequest ? extra : null;
  },
);
```

* Before redirecting, call `request.authRedirect(Uri.parse('/login'))`.
  Carry the same request through login and the resumed route. The demo uses
  in-memory extra. For serializable history or existing extras, keep your own
  ID mapping or call `request.observe(uri)` from the actual commit callback.
* Inside the dispatch zone, `kit.observe(uri)` follows the request across
  awaits. Independent framework callbacks can lose that context. Use explicit
  handles for delayed events. Use `kit.observeRouter(uri)` for unrelated
  notifications. Never report the intended URL as evidence of arrival.
* Concurrent calls can finish in any order. Each handle checks its latest
  correlated observation. Missing or unnamed destinations, failed dispatch
  and invalidated handles cannot pass. An unrelated later navigation does
  not change a completed request's historical result.
* Forward provider input with `await kit.receive(uri.toString())`. Use a
  single ingestion path. The app source label cannot prove OS delivery.
* `kit.clear()` invalidates handles, clears history and resets duplicate
  detection. Request IDs keep increasing. Clear and disposal ignore late
  correlated events but cannot cancel application work. Check
  `request.isActive` after awaits before side effects. Dispose the adapter,
  router and kit in that order.

## Panel and privacy

Mount `DeepLinkPanel(kit: kit)` in a bounded Material route. The widget renders
nothing in profile and release builds. Programmatic APIs remain callable.
Simulation executes real app callbacks. Use synthetic data in a safe environment.

Groups are ordered by latest activity. Filter by source, duplicate, failure or
latest mismatch. Dispatch time covers the callback. Event offsets show when
later commits happened. **Copy sanitized JSON** copies the entire retained
timeline regardless of filter. Use `kit.exportLog()` for the same JSON in tests.

```dart
final privateKit = DeepLinkTestkit(
  navigate: kit.navigate,
  redactPathSegment: (index, segment) => index > 0,
  visibleParameters: const {'page'},
);
```

This hides the ID in `/reset/123`. Mask every segment with `(_, _) => true`.
By default paths, hosts and query names are visible. Query values are masked
unless explicitly allowed. Fragments and credentials are stripped. Redaction
applies to events, expected and actual destinations, assertion messages and
exports. Matching uses original values, so two masked strings can still differ.
Review logs before sharing. Input fields, app exceptions, request handles and
in-memory routing or duplicate state may contain raw data.

## Limits and verification

* Validation requires an absolute URI, an allowed scheme (HTTPS by default),
  a host and no credentials. Required parameters must occur exactly once
  and be nonempty. Extra keys are allowed. Validate app-specific ports,
  paths and redirect targets separately. Invalid inputs throw FormatException.
* Identical parsed URIs across sources within two seconds are flagged and
  still dispatched. Configure `duplicateWindow` and `capacity`. The default
  limit is 100 events and 100 recent URIs. Older groups can be truncated.
* The included integration scenario injects a URL **inside Dart**. It does
  not test OS resolution, app association or process startup. Native cold
  starts are unverified. Test those separately with a configured app and
  domain. Launch externally with ADB or simctl, confirm the receiving process,
  provider callback and screen, then repeat with the app terminated.

CI covers Flutter 3.35.0 (Dart 3.9.0) and stable. Run locally with
`FLUTTER_ROOT` set to your Flutter SDK directory.

```sh
flutter pub get
dart format --output=none --set-exit-if-changed lib test example/lib example/test example/integration_test
flutter analyze
flutter test
dart doc --validate-links
dart pub publish --dry-run
cd example
flutter test
flutter test --platform chrome test/browser_integration.dart
flutter test integration_test/flow_test.dart -d macos
```

See the [example guide](https://github.com/itsparth47/deep_link_testkit/blob/main/example/README.md), [changelog](https://github.com/itsparth47/deep_link_testkit/blob/main/CHANGELOG.md)
and [MIT license](https://github.com/itsparth47/deep_link_testkit/blob/main/LICENSE).
