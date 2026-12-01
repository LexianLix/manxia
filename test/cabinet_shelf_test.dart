import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manxia/data/comic.dart';
import 'package:manxia/data/library.dart';
import 'package:manxia/ui/cabinet_shelf.dart';

import 'features_test.dart' as fixtures;

void main() {
  testWidgets('legacy cabinet placement and spine drag preserve shelf order', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const first = Comic(path: '/one/', title: '第一本', cover: '');
    const second = Comic(path: '/two/', title: '第二本', cover: '');
    const third = Comic(path: '/three/', title: '第三本', cover: '');
    final model = (await tester.runAsync(() async {
      final library = await fixtures.library();
      for (final comic in [first, second, third]) {
        await library.toggle(comic);
      }
      await library.setMeta(first, {
        'cabinetPlacement': {'x': .8, 'y': .17},
      });
      return library;
    }))!;
    Comic? opened;

    Widget screen(Library library) => MaterialApp(
      home: Scaffold(
        body: ListenableBuilder(
          listenable: library,
          builder: (_, _) => CustomScrollView(
            slivers: [
              CabinetShelf(
                width: 390,
                books: library.books,
                library: library,
                web: false,
                onOpen: (value) => opened = value,
              ),
            ],
          ),
        ),
      ),
    );

    await tester.pumpWidget(screen(model));
    await tester.pumpAndSettle();
    Finder findBook(Comic comic) => find.byKey(ValueKey(comic.path));
    double left(Comic comic) => tester.getTopLeft(findBook(comic)).dx;
    expect(left(second), lessThan(left(first)));
    expect(left(third), lessThan(left(first)));

    final start = tester.getCenter(findBook(first));
    final end = tester.getCenter(findBook(second));
    final drag = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 660));
    await drag.moveTo(end);
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    expect(opened, isNull);
    expect(left(first), lessThan(left(second)));

    final reloaded = (await tester.runAsync(() async {
      final library = Library(model.prefs);
      await library.load();
      return library;
    }))!;
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(screen(reloaded));
    await tester.pumpAndSettle();
    expect(left(first), lessThan(left(second)));
    await tester.tap(findBook(first));
    expect(opened?.path, first.path);
    await tester.pumpWidget(const SizedBox());
    model.dispose();
    reloaded.dispose();
  });
}
