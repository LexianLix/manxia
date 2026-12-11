import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:manxia/data/comic.dart';
import 'package:manxia/data/discovery.dart';
import 'package:manxia/data/dm5_source.dart';
import 'package:manxia/data/follow_updates.dart';
import 'package:manxia/data/library.dart';

class _UpdateSource extends Dm5Source {
  _UpdateSource(this.snapshot);
  final Discovery snapshot;
  bool failing = true;
  final calls = <String>[];
  @override
  Future<ComicDetail> detail(Comic comic) async {
    calls.add(comic.path);
    if (comic.path == snapshot.books[1].path && failing) {
      throw SourceException('offline');
    }
    return ComicDetail(comic, [const Chapter('/new-ch/', '第2话')]);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'follow updates retain unread state, support batch read and retry only failed books',
    () async {
      SharedPreferences.setMockInitialValues({});
      final library = Library(await SharedPreferences.getInstance());
      await library.load();
      final snapshot = Discovery.fromJson(
        jsonDecode(await rootBundle.loadString('assets/discovery.json')),
      );
      await library.toggle(snapshot.books[0]);
      await library.toggle(snapshot.books[1]);
      library.updates[snapshot.books[0].path] = {
        'latest': '第1话',
        'latestPath': '/old-ch/',
      };
      final source = _UpdateSource(snapshot);
      addTearDown(source.close);

      await FollowChecker.check(library, source);
      expect(library.updates[snapshot.books.first.path]!['changed'], true);
      expect(
        library.updates[snapshot.books[1].path]!['checkError'],
        contains('offline'),
      );
      await library.markUpdatesRead([snapshot.books.first.path]);
      expect(library.updates[snapshot.books.first.path]!['changed'], false);

      source.failing = false;
      await FollowChecker.check(library, source, failedOnly: true);
      expect(
        source.calls.where((p) => p == snapshot.books.first.path),
        hasLength(1),
      );
      expect(
        source.calls.where((p) => p == snapshot.books[1].path),
        hasLength(2),
      );
      expect(library.updates[snapshot.books[1].path]!['checkError'], isNull);
      library.dispose();
    },
  );
}
