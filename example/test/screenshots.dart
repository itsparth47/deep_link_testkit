// Run explicitly with flutter test test/screenshots.dart from example.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:testkit_example/main.dart';

void main() {
  testWidgets('render documentation screenshots', (tester) async {
    final root = Platform.environment['FLUTTER_ROOT']!;
    final fonts = '$root/bin/cache/artifacts/material_fonts';
    Future<ByteData> data(String file) async =>
        ByteData.sublistView(await File('$fonts/$file').readAsBytes());
    await tester.runAsync(() async {
      await (FontLoader('Roboto')
            ..addFont(data('Roboto-Regular.ttf'))
            ..addFont(data('Roboto-Medium.ttf')))
          .load();
      await (FontLoader(
        'MaterialIcons',
      )..addFont(data('MaterialIcons-Regular.otf'))).load();
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(440, 904);
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key: key, child: const Demo()));
    await tester.pumpAndSettle();
    Future<void> capture(String name) async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(
          '../doc/screenshots/$name.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }

    await tester.enterText(
      find.byKey(const Key('deep-link-input')),
      'https://demo.example/items/42?token=sample',
    );
    await tester.enterText(
      find.byKey(const Key('expected-destination')),
      '/items/42',
    );
    await tester.tap(find.text('Simulate'));
    await tester.pumpAndSettle();
    await capture('redirect');
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    await capture('destination');
  });
}
