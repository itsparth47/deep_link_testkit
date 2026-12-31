# Link lab

Run `flutter pub get` and `flutter run -d macos` here with Xcode installed.
Paste `https://demo.example/items/42?token=fake` into Deep link, press Simulate,
then Sign in. The guard resumes at Item 42. Repeat while signed in to skip
the guard. Restart to reset the mock session. The panel is debug-only.

Run `flutter test` for the widget flow and `flutter test integration_test -d macos`
for the same scenario in a running app. Both inject the URL in Dart.

Enter `/items/42` as the expected destination to see the comparison change
after login. Run `flutter test --platform chrome test/browser_integration.dart`
for the browser scenario. To regenerate both README screenshots, set
`FLUTTER_ROOT` to your SDK directory and run `flutter test test/screenshots.dart`.
