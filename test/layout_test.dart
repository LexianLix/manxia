import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:manxia/main.dart';
import 'package:manxia/ui/localized_text.dart';
import 'package:manxia/data/library.dart';

void main() {
  for (final locale in [const Locale('en'), const Locale('zh', 'TW')]) {
    testWidgets('$locale and larger type remain usable on a compact screen', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      late Library library;
      await tester.runAsync(() async {
        SharedPreferences.setMockInitialValues({});
        library = Library(await SharedPreferences.getInstance());
        await library.load();
        await library.setOption(
          'language',
          locale.languageCode == 'en' ? 'en' : 'zh_TW',
        );
        await library.setOption('textScale', 1.5);
        await library.setOption('highContrast', true);
      });
      await tester.pumpWidget(ManxiaApp(library: library));
      await tester.pumpAndSettle();
      expect(find.text(translate('书房', locale)), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip(translate('我的', locale)));
      await tester.pumpAndSettle();
      expect(find.text(translate('我的', locale)), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
  for (final width in [390.0, 754.0, 1440.0]) {
    testWidgets('bookroom and preferences fit a $width pixel viewport', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      late Library library;
      await tester.runAsync(() async {
        SharedPreferences.setMockInitialValues({});
        library = Library(await SharedPreferences.getInstance());
        await library.load();
        for (final book in library.samples) {
          await library.toggle(book);
        }
      });
      await tester.pumpWidget(ManxiaApp(library: library));
      await tester.pumpAndSettle();
      expect(library.favorites, hasLength(7));
      expect(find.byKey(const ValueKey('grid-shelf')), findsOneWidget);
      await tester.tap(find.text('3D 书脊'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cabinet-shelf')), findsOneWidget);
      await tester.tap(find.text('我的').hitTestable().first);
      await tester.pumpAndSettle();
      expect(find.text('夜间阅读室'), findsOneWidget);
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      expect(library.dark, true);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
