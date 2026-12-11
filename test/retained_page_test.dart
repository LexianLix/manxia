import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:manxia/data/library.dart';
import 'package:manxia/main.dart';

void main() {
  testWidgets(
    'returning to the bookroom preserves selected shelf mode instead of resetting',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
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
      await tester.tap(find.text('3D 书脊'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cabinet-shelf')), findsOneWidget);
      await tester.tap(find.byTooltip('我的'));
      await tester.pumpAndSettle();
      expect(find.text('漫画源与备份'), findsOneWidget);
      await tester.tap(find.byTooltip('书房'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cabinet-shelf')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
