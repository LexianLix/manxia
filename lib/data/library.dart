import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'comic.dart';
import 'library_features.dart';
import 'metadata_backups.dart';
import 'library_notice.dart';
import 'retired_sources.dart';

class Library extends ChangeNotifier with LibraryFeatures {
  Library(this.prefs);
  @override
  final SharedPreferences prefs;
  MetadataBackups? backups;
  List<({String key, List<Comic> books})>? _editionCache;
  @override
  void dispose() {
    backups?.dispose();
    closeNotices();
    super.dispose();
  }

  @override
  List<Comic> favorites = [];
  List<Comic> samples = [];
  @override
  List<ReadingRecord> history = [];
  bool demo = false, dark = false, motion = true, grid = false, rtl = false;
  String mode = 'page';
  @override
  Future<void> restore(
    Map<String, dynamic> j, {
    bool restoreOptions = false,
  }) async {
    _editionCache = null;
    await super.restore(j, restoreOptions: restoreOptions);
    _editionCache = null;
    demo = false;
    notifyListeners();
  }

  Future<void> load() async {
    loadFeatures();
    _editionCache = null;
    if (retireSourcePlugins(options)) await persistFeatures(notify: false);
    samples = Comic.decode(await rootBundle.loadString('assets/catalog.json'));
    // Old demo preferences must never populate the user's collection.
    dark = prefs.getBool('dark') ?? false;
    motion = prefs.getBool('motion') ?? true;
    grid = prefs.getBool('grid') ?? false;
    rtl = prefs.getBool('rtl') ?? false;
    mode = prefs.getString('readerMode') ?? 'page';
    try {
      favorites = Comic.decode(prefs.getString('favorites') ?? '[]');
    } catch (_) {
      favorites = [];
    }
    try {
      history = (jsonDecode(prefs.getString('history') ?? '[]') as List)
          .map((j) => ReadingRecord.fromJson(j))
          .toList();
    } catch (_) {
      history = [];
    }
    for (final record in history) {
      if (journal.forComic(record.comic).isEmpty) {
        journal.remember(record, force: true);
      }
    }
    notifyListeners();
  }

  List<Comic> get books {
    final hidden = <String>{};
    final collected = {for (final book in favorites) book.path};
    for (final (:books, key: _) in _editionGroups) {
      final visible = books.where((book) => collected.contains(book.path));
      hidden.addAll(visible.skip(1).map((book) => book.path));
    }
    return hidden.isEmpty
        ? favorites
        : favorites.where((book) => !hidden.contains(book.path)).toList();
  }

  List<({String key, List<Comic> books})> get _editionGroups =>
      _editionCache ??= _readEditionGroups().toList();

  Iterable<({String key, List<Comic> books})> _readEditionGroups() sync* {
    for (final entry in metadata.entries) {
      final editions = entry.value['sourceEditions'];
      if (editions is! List) continue;
      final books = <Comic>[];
      for (final entry in editions.take(16)) {
        if (entry is! Map<String, dynamic>) continue;
        try {
          final comic = Comic.fromJson(entry);
          if (comic.path.isNotEmpty &&
              !books.any((book) => book.path == comic.path)) {
            books.add(comic);
          }
        } catch (_) {
          // A malformed optional link cannot prevent opening the library.
        }
      }
      if (books.length > 1) {
        yield (key: entry.key, books: List.unmodifiable(books));
      }
    }
  }

  ({String key, List<Comic> books})? _editionGroup(Comic comic) =>
      _editionGroups
          .where((group) => group.books.any((book) => book.path == comic.path))
          .firstOrNull;

  List<Comic> editionsOf(Comic comic) => _editionGroup(comic)?.books ?? [comic];

  ReadingRecord? shelfRecord(Comic comic) {
    final group = _editionGroup(comic);
    if (group == null) return record(comic);
    final paths = group.books.map((book) => book.path).toSet();
    return history
        .where((entry) => paths.contains(entry.comic.path))
        .firstOrNull;
  }

  Future<void> reorderShelf(List<Comic> visible) {
    final saved = {for (final comic in favorites) comic.path: comic};
    return reorder([
      for (final book in visible) ...[
        book,
        for (final edition in editionsOf(book))
          if (edition.path != book.path)
            if (saved[edition.path] case final Comic sibling) sibling,
      ],
    ]);
  }

  Future<bool> linkEdition(Comic comic, Comic alternate) async {
    if (comic.path == alternate.path) return false;
    final group = _editionGroup(comic);
    final existing = group?.books ?? [comic];
    if (existing.any((book) => book.path == alternate.path)) return true;
    if (editionsOf(alternate).length > 1 || existing.length >= 16) return false;
    final key =
        group?.key ??
        'source-editions:${DateTime.now().microsecondsSinceEpoch}:${comic.path}';
    await _saveEditions(key, [...existing, alternate]);
    return true;
  }

  Future<void> unlinkEdition(Comic comic, Comic alternate) async {
    final group = _editionGroup(comic);
    if (group == null ||
        !group.books.any((book) => book.path == alternate.path)) {
      return;
    }
    final kept = group.books
        .where((book) => book.path != alternate.path)
        .toList();
    // Retain the metadata key across an anchor change so older backups cannot
    // restore the detached edition alongside the latest membership.
    await _saveEditions(group.key, kept);
  }

  Future<void> _saveEditions(String key, List<Comic> books) async {
    final previous = metadata[key]?['updatedAt'] as int? ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    metadata[key] = {
      'sourceEditions': books.map((book) => book.toJson()).toList(),
      'updatedAt': now > previous ? now : previous + 1,
    };
    _editionCache = null;
    await persistFeatures();
  }

  bool contains(Comic c) {
    final paths = editionsOf(c).map((book) => book.path).toSet();
    return favorites.any((book) => paths.contains(book.path));
  }

  ReadingRecord? record(Comic c) =>
      history.where((h) => h.comic.path == c.path).firstOrNull;
  Future<void> toggle(Comic c) async {
    final added = !contains(c);
    if (!added) {
      final paths = editionsOf(c).map((book) => book.path).toSet();
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final book in favorites.where((book) => paths.contains(book.path))) {
        tombstones['book:${book.path}'] = now;
      }
      favorites.removeWhere((book) => paths.contains(book.path));
    } else {
      final now = DateTime.now().millisecondsSinceEpoch;
      favoriteTimes[c.path] = now > (tombstones['book:${c.path}'] ?? -1)
          ? now
          : tombstones['book:${c.path}']! + 1;
      favorites.add(c);
    }
    demo = false;
    notifyListeners();
    await prefs.setBool('demo', demo);
    await persistFeatures();
    final saved = await prefs.setString(
      'favorites',
      jsonEncode(favorites.map((b) => b.toJson()).toList()),
    );
    if (saved && added && contains(c)) {
      announce(LibraryNotice(LibraryNoticeKind.favoriteAdded, title: c.title));
    }
  }

  Future<void> save(ReadingRecord record, {bool checkpoint = false}) async {
    final previous = this.record(record.comic);
    var changed = false;
    if (previous != null &&
        (checkpoint ||
            previous.chapterPath != record.chapterPath ||
            (previous.page - record.page).abs() >= 5)) {
      changed = journal.remember(previous, force: true);
    }
    changed = journal.remember(record, force: checkpoint) || changed;
    history.removeWhere((h) => h.comic.path == record.comic.path);
    history.insert(0, record);
    if (history.length > 100) history.removeLast();
    notifyListeners();
    await prefs.setString(
      'history',
      jsonEncode(history.map((r) => r.toJson()).toList()),
    );
    if (changed) await persistFeatures(notify: false);
  }

  Future<void> setting(String key, bool value) async {
    switch (key) {
      case 'dark':
        dark = value;
      case 'motion':
        motion = value;
      case 'grid':
        grid = value;
      case 'demo':
        demo = value;
      case 'rtl':
        rtl = value;
    }
    notifyListeners();
    await prefs.setBool(key, value);
  }

  Future<void> setMode(String value) async {
    mode = value;
    notifyListeners();
    await prefs.setString('readerMode', value);
  }

  Future<void> clearHistory() async {
    journal.positions.clear();
    tombstones['positions:all'] = DateTime.now().millisecondsSinceEpoch;
    for (final r in history) {
      tombstones['history:${r.comic.path}'] =
          DateTime.now().millisecondsSinceEpoch;
    }
    history.clear();
    notifyListeners();
    await prefs.remove('history');
    await persistFeatures();
  }
}
