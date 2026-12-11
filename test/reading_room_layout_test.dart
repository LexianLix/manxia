import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manxia/main.dart';
import 'package:manxia/ui/glass_navigation.dart';
import 'package:manxia/data/library.dart';
import 'features_test.dart' as fixtures;

void main() {
  for (final size in [
    const Size(411, 731),
    const Size(390, 844),
    const Size(844, 390),
  ]) {
    testWidgets('bookroom resume hero stays above navigation at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      late Library library;
      await tester.runAsync(() async {
        library = await fixtures.library();
        await library.toggle(fixtures.comic);
        await library.save(fixtures.record(3, 10));
      });
      await tester.pumpWidget(ManxiaApp(library: library));
      await tester.pumpAndSettle();
      final action = find.text('继续阅读');
      expect(action.hitTestable(), findsOneWidget);
      if (size.height >= 700) {
        expect(
          tester.getRect(action).bottom,
          lessThan(tester.getRect(find.byType(FrostedNavigation)).top),
          reason:
              'The primary resume CTA must sit cleanly above the floating dock',
        );
      }
      await tester.pumpWidget(const SizedBox());
      library.dispose();
    });
  }
}
