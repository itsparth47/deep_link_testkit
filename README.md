# deep_link_testkit

Exercise a Flutter app's link handler, trace sign-in redirects and check the
route that actually became active. Works with asynchronous callbacks and
any state manager. Flutter 3.35+ and Dart 3.9+ are required.

[Flutter DevTools](https://docs.flutter.dev/tools/devtools/deep-links) checks
platform configuration and domain associations. [deeplink_cli](https://pub.dev/packages/deeplink_cli)
can send links to devices. Use this kit to investigate what your Dart code
does after delivery.

## Try the demo

From a checkout, run `flutter pub get`, then `cd example && flutter run -d macos`
with Xcode installed. Simulate `https://demo.example/items/42?token=fake`,
sign in and look for Item 42. See [the full app](example/lib/main.dart).

## Connect an app

Before publication, add a local dependency and run `flutter pub get`:

```yaml
dependencies:
  deep_link_testkit:
    path: ../deep_link_testkit
```

Import `package:deep_link_testkit/deep_link_testkit.dart` and Flutter Material.
Keep one kit per navigation stack. For Navigator, register the observer
and key on MaterialApp and define a named /item route.

```dart
final key = GlobalKey<NavigatorState>();
final kit = DeepLinkTestkit(
  policy: LinkPolicy(
    hosts: const {'demo.example'},
    acceptPath: (path) => path == '/item',
    requiredParameters: {'id': (s) => int.tryParse(s) != null},
  ),
  navigate: (request) {
    // Pass decoded data into your application here.
    TestkitNavigatorObserver.push(key, request.uri.path);
  },
);
final observer = TestkitNavigatorObserver(kit);
// MaterialApp(navigatorKey: key, navigatorObservers: [observer], ...)
```

In a widget test after mounting the app:

```dart
await kit.simulate('https://demo.example/item?id=42');
await tester.pumpAndSettle();
kit.expectDestination(Uri.parse('/item'));
```

For **go_router**, supply a navigate callback calling
`router.go(request.uri.path)` after validating and mapping the target.
Attach this adapter once. It uses callbacks so Navigator-only apps need
no go_router dependency.

```dart
final delegate = router.routerDelegate;
final adapter = GoRouterAdapter(kit, delegate, () {
  final match = delegate.currentConfiguration;
  return match.isEmpty || match.isError ? null : match.uri;
});
```

* Forward provider input with `await kit.receive(uri.toString())`. Choose one
  ingestion path to avoid routing twice. App input has no verified OS provenance.
* In your guard call `request.authRedirect(Uri.parse('/login'))` before
  navigating. Keep the pending destination in app state and resume after login.
  Redirects are explicitly reported. The kit never infers authentication.
* Validation requires an absolute URI with an allowed scheme (HTTPS by default),
  a host and no credentials. Configure lowercase schemes and hosts. Required
  parameters must occur once and be nonempty. Extra keys are allowed.
  Apply app-specific checks for ports, encoded paths and redirect targets.
  Invalid links throw FormatException. Dispatch errors propagate to the caller.
* Events are oldest first. Request IDs correlate asynchronous callbacks.
  Duplicate detection compares parsed URIs across both sources within a sliding
  two-second window by default. Repeats still dispatch. Both history and the
  recent URI cache default to 100 entries.
* Dispatch completion only means the callback returned. Router observations
  are independent of request IDs. Check the latest observed URI after settling,
  including query and fragment. This checks state, so it can also match an
  already-active page. Verify visible UI separately. Unnamed routes clear
  the observed destination. Use one observer per Navigator.
* Mount `DeepLinkPanel(kit: kit)` inside a bounded Material route under
  `kDebugMode`. Dispose the adapter before the router, then dispose the kit.

## Privacy

Timeline entries and assertion messages hide query values by default and
strip fragments and credentials. Only allowlist public query keys with
`visibleParameters`. Paths, hosts and key names remain visible. The input
field shows typed text. Use synthetic data. Raw URIs are available to
callbacks and retained in memory for duplicate and destination checks until
eviction, replacement, clear or disposal. Caller errors may contain secrets.
The panel can trigger real application actions. Keep it out of release builds.

## Verification

Run `dart format lib test example/lib example/test example/integration_test`,
`flutter analyze`, `flutter test`, `dart doc` and `dart pub publish --dry-run`.
In example, run `flutter test` and `flutter test integration_test -d macos`.

Both flows simulate input inside Dart. They do not exercise platform delivery,
domain verification or cold starts. For OS testing use a separately configured
app and a real associated domain. Launch a link externally with Android
`adb shell am start -W -a android.intent.action.VIEW -d 'https://your.domain/item?id=42'`
or iOS Simulator `xcrun simctl openurl booted 'https://your.domain/item?id=42'`.
Check the receiving app, provider callback and visible route. Repeat with the
app running and terminated, independently verifying process startup.
Cold-start behavior has not been verified.

MIT licensed. See [CHANGELOG](CHANGELOG.md).

For browser integration coverage without Xcode, run
`flutter test --platform chrome test/browser_integration.dart` from example.
This runs the same integration binding and scenario in Chrome's test harness.
For local Dartdoc generation ensure `FLUTTER_ROOT` points to the Flutter SDK.
# deep_link_testkit
