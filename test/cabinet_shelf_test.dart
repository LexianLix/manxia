import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manxia/data/comic.dart';
import 'package:manxia/data/library.dart';
import 'package:manxia/ui/cabinet_shelf.dart';

import 'features_test.dart' as fixtures;

void main() {
  testWidgets(
    'a cabinet book can move freely and reopen at its saved position',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final model = (await tester.runAsync(fixtures.library))!;
      final book = model.samples.first;
      Comic? opened;

      Widget screen(Library library) => MaterialApp(
        home: Scaffold(
          body: CabinetShelf(
            books: [book],
            library: library,
            web: false,
            onOpen: (value) => opened = value,
          ),
        ),
      );

      await tester.pumpWidget(screen(model));
      await tester.pumpAndSettle();
      final cover = find.byKey(ValueKey(book.path));
      final before = tester.getCenter(cover);
      final drag = await tester.startGesture(before);
      await tester.pump(const Duration(milliseconds: 660));
      await drag.moveBy(const Offset(84, 114));
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      final after = tester.getCenter(cover);
      expect((after - before).dx, closeTo(84, .01));
      expect((after - before).dy, closeTo(114, .01));
      expect(opened, isNull);

      final reloaded = (await tester.runAsync(() async {
        final library = Library(model.prefs);
        await library.load();
        return library;
      }))!;
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(screen(reloaded));
      await tester.pumpAndSettle();
      expect(tester.getCenter(cover), after);
      await tester.tap(cover);
      expect(opened?.path, book.path);
      await tester.pumpWidget(const SizedBox());
      model.dispose();
      reloaded.dispose();
    },
  );
}
