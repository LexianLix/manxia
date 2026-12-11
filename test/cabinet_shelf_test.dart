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
    final end = tester.getTopLeft(findBook(second)) + const Offset(10, 70);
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

  testWidgets('series opens in place and edge dragging can be undone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final books = [
      for (var i = 0; i < 70; i++)
        Comic(path: '/book-$i/', title: '漫画 $i', cover: ''),
    ];
    final library = (await tester.runAsync(() async {
      final state = await fixtures.library();
      for (final book in books) {
        await state.toggle(book);
      }
      for (final book in books.take(2)) {
        await state.setMeta(book, {'series': '星际漫游'});
      }
      return state;
    }))!;
    final controller = ScrollController();
    addTearDown(controller.dispose);
    addTearDown(library.dispose);
    Comic? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: library,
            builder: (_, _) => CustomScrollView(
              controller: controller,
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
      ),
    );
    final cover = find.byKey(ValueKey(books.first.path));
    expect(cover, findsNothing);
    await tester.tap(find.text('星际漫游'));
    await tester.pumpAndSettle();
    expect(cover, findsOneWidget);
    await tester.tap(cover);
    expect(opened?.path, books.first.path);
    await tester.tap(find.text('星际漫游'));
    await tester.pumpAndSettle();
    expect(cover, findsNothing);

    final moving = find.byKey(ValueKey(books[2].path));
    final original = library.books.map((book) => book.path).toList();
    final drag = await tester.startGesture(tester.getCenter(moving));
    await tester.pump(const Duration(milliseconds: 650));
    await drag.moveTo(const Offset(192, 810));
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(controller.offset, greaterThan(198));
    await drag.moveTo(const Offset(180, 630));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    final order = library.option<List>('shelfSpineOrder', []);
    expect(order.indexOf(books[2].path), greaterThan(10));
    await tester.tap(find.byType(SnackBarAction));
    await tester.pumpAndSettle();
    expect(library.option<List>('shelfSpineOrder', []), original);
    controller.jumpTo(0);
    await tester.pumpAndSettle();
    final cancelled = await tester.startGesture(tester.getCenter(moving));
    await tester.pump(const Duration(milliseconds: 650));
    await cancelled.moveTo(const Offset(210, 625));
    await tester.pump();
    await cancelled.cancel();
    await tester.pumpAndSettle();
    expect(library.option<List>('shelfSpineOrder', []), original);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
