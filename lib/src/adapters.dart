import 'dart:async';
import 'package:flutter/widgets.dart';
import 'kit.dart';

/// Observe named top routes, including pops and replacements.
class TestkitNavigatorObserver extends NavigatorObserver {
  /// Install in MaterialApp.navigatorObservers.
  TestkitNavigatorObserver(this.kit);

  /// Destination sink.
  final DeepLinkTestkit kit;
  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    final name = topRoute.settings.name;
    kit.observe(name == null ? null : Uri.tryParse(name));
  }

  /// Push a named location without waiting for the page to pop.
  static void push(GlobalKey<NavigatorState> key, String location) {
    final navigator = key.currentState;
    if (navigator == null) throw StateError('Navigator is not mounted');
    unawaited(navigator.pushNamed<void>(location));
  }
}

/// Bind go_router's delegate and currentConfiguration.uri via public callbacks.
class GoRouterAdapter {
  /// Attach once after constructing the router.
  GoRouterAdapter(this.kit, this.delegate, this.readLocation) {
    delegate.addListener(_update);
    _update();
  }

  /// Timeline to update.
  final DeepLinkTestkit kit;

  /// Supply router.routerDelegate.
  final Listenable delegate;

  /// Return the committed URI, or null for an error page.
  final Uri? Function() readLocation;
  void _update() => kit.observe(readLocation());

  /// Detach before disposing the router.
  void dispose() => delegate.removeListener(_update);
}
