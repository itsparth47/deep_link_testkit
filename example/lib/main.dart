import 'package:deep_link_testkit/deep_link_testkit.dart';
import 'package:flutter/foundation.dart';
// Use SDK Material across Flutter 3.35+ without a third-party dependency.
// ignore: deprecated_member_use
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
  LinkRequest? pending;
  late final kit = DeepLinkTestkit(
    policy: LinkPolicy(
      hosts: const {'demo.example'},
      acceptPath: (path) => RegExp(r'^/items/[0-9]+$').hasMatch(path),
    ),
    navigate: (request) {
      final target = request.uri.path;
      if (!signedIn) {
        pending = request;
        request.authRedirect(Uri.parse('/login'));
        router.go('/login', extra: request);
      } else {
        router.go(target, extra: request);
      }
    },
  );
  late final GoRouter router = GoRouter(
    routes: [
      ShellRoute(
        builder: _shell,
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Center(child: Text('Home')),
          ),
          GoRoute(
            path: '/login',
            builder: (_, _) => Center(
              child: FilledButton(
                onPressed: () {
                  signedIn = true;
                  router.go(pending?.uri.path ?? '/', extra: pending);
                  pending = null;
                },
                child: const Text('Sign in'),
              ),
            ),
          ),
          GoRoute(
            path: '/items/:id',
            builder: (context, state) => Center(
              child: Text(
                'Item ${state.pathParameters["id"]}',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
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
    adapter = GoRouterAdapter(
      kit,
      delegate,
      () {
        final matches = delegate.currentConfiguration;
        return matches.isEmpty || matches.isError ? null : matches.uri;
      },
      readRequest: () {
        final extra = delegate.currentConfiguration.extra;
        return extra is LinkRequest ? extra : null;
      },
    );
  }

  @override
  void dispose() {
    adapter.dispose();
    router.dispose();
    kit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    debugShowCheckedModeBanner: false,
    routerConfig: router,
  );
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
