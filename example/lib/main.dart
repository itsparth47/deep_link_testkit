import 'package:deep_link_testkit/deep_link_testkit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

void main() => runApp(const Demo());

class Demo extends StatefulWidget {
  const Demo({super.key});
  @override
  State<Demo> createState() => DemoState();
}

class DemoState extends State<Demo> {
  bool signedIn = false;
  String? pending;
  late final kit = DeepLinkTestkit(
    policy: LinkPolicy(
      hosts: const {'demo.example'},
      acceptPath: (path) => RegExp(r'^/items/[0-9]+$').hasMatch(path),
    ),
    navigate: (request) {
      final target = request.uri.path;
      if (!signedIn) {
        pending = target;
        request.authRedirect(Uri.parse('/login'));
        router.go('/login');
      } else {
        router.go(target);
      }
    },
  );
  late final GoRouter router = GoRouter(
    routes: [
      ShellRoute(
        builder: _shell,
        routes: [
          GoRoute(path: '/', builder: (_, _) => const Text('Home')),
          GoRoute(
            path: '/login',
            builder: (_, _) => FilledButton(
              onPressed: () {
                signedIn = true;
                router.go(pending ?? '/');
                pending = null;
              },
              child: const Text('Sign in'),
            ),
          ),
          GoRoute(
            path: '/items/:id',
            builder: (_, state) => Text('Item ${state.pathParameters["id"]}'),
          ),
        ],
      ),
    ],
  );
  late final GoRouterAdapter adapter;
  @override
  void initState() {
    super.initState();
    final delegate = router.routerDelegate;
    adapter = GoRouterAdapter(kit, delegate, () {
      final matches = delegate.currentConfiguration;
      return matches.isEmpty || matches.isError ? null : matches.uri;
    });
  }

  @override
  void dispose() {
    adapter.dispose();
    router.dispose();
    kit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      MaterialApp.router(routerConfig: router);
  Widget _shell(BuildContext context, GoRouterState state, Widget child) =>
      Scaffold(
        appBar: AppBar(title: const Text('Link lab')),
        body: SafeArea(
          child: Column(
            children: [
              SizedBox(height: 96, child: child),
              if (kDebugMode) ...[
                const SelectableText('https://demo.example/items/42'),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: DeepLinkPanel(kit: kit),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
}
