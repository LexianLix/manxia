import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:manxia/data/comic.dart';
import 'package:manxia/data/library.dart';

import 'features_test.dart' as fixtures;

const primary = Comic(path: '/manhua-test/', title: '同一部漫画', cover: '');
const other = Comic(
  path: 'custom:other:/comic',
  title: '同一部漫画新版',
  cover: '',
  sourceId: 'other',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'linked editions share a shelf slot and keep their own positions through reload and backup',
    () async {
      final model = await fixtures.library();
      await model.toggle(primary);
      await model.toggle(other);
      expect(await model.linkEdition(primary, other), true);
      expect(model.books.map((book) => book.path), [primary.path]);
      await model.save(
        ReadingRecord(
          comic: other,
          chapterPath: 'custom:other:/21',
          chapterTitle: '第21话',
          page: 12,
          total: 20,
          updatedAt: 2,
        ),
      );
      expect(model.record(primary), isNull);
      expect(model.shelfRecord(primary)?.page, 12);
      await model.save(
        ReadingRecord(
          comic: primary,
          chapterPath: '/m20/',
          chapterTitle: '第20话',
          page: 5,
          total: 20,
          updatedAt: 3,
        ),
      );
      await model.reorderShelf(model.books);
      expect(model.favorites.length, 2);
      final reloaded = Library(model.prefs);
      await reloaded.load();
      expect(reloaded.editionsOf(other).length, 2);
      expect(reloaded.record(primary)?.page, 5);
      expect(reloaded.record(other)?.page, 12);
      final olderBackup =
          jsonDecode(jsonEncode(model.backup())) as Map<String, dynamic>;
      await reloaded.unlinkEdition(primary, other);
      await reloaded.restore(olderBackup);
      expect(reloaded.editionsOf(other).length, 1);
      expect(reloaded.books.length, 2);
      expect(reloaded.record(other)?.page, 12);
      reloaded.dispose();
      model.dispose();
    },
  );

  test(
    'removing a linked collection keeps the relation and marks both favorites',
    () async {
      final model = await fixtures.library();
      await model.toggle(primary);
      await model.toggle(other);
      await model.linkEdition(primary, other);
      await model.toggle(other);
      expect(model.books, isEmpty);
      expect(model.editionsOf(other).length, 2);
      expect(
        model.tombstones.keys,
        containsAll(['book:${primary.path}', 'book:${other.path}']),
      );
      model.dispose();
    },
  );
}
