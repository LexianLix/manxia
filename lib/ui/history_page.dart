import 'localized_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/library.dart';
import '../data/dm5_source.dart';
import '../data/comic.dart';
import 'book_object.dart';
import 'manxia_motion_kit.dart';
import 'reader_page.dart';
import 'room_design.dart';

class HistoryPage extends StatefulWidget {
  const HistoryPage({
    super.key,
    required this.library,
    required this.source,
    required this.web,
  });
  final Library library;
  final Dm5Source source;
  final bool web;
  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  String query = '';
  bool marks = false;
  bool favoritesOnly = false;
  void read(ReadingRecord r) => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => ReaderPage(
        comic: r.comic,
        chapter: Chapter(r.chapterPath, r.chapterTitle),
        library: widget.library,
        source: widget.source,
        web: widget.web,
        initialPage: r.page,
        initialPosition: r.position,
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.library,
    builder: (c, _) {
      final scheme = Theme.of(context).colorScheme;
      final dark = scheme.brightness == Brightness.dark;
      final records = widget.library.history
          .where(
            (r) => '${r.comic.title} ${r.chapterTitle}'.toLowerCase().contains(
              query.toLowerCase(),
            ),
          )
          .toList();
      final filteredMarks = widget.library.bookmarks
          .where(
            (b) =>
                (!favoritesOnly || b['favorite'] == true) &&
                '${b['comic']['title']} ${b['note']} ${b['chapterTitle']}'
                    .toLowerCase()
                    .contains(query.toLowerCase()),
          )
          .toList();
      String? lastDate;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const RoomPageHeading(title: '阅读足迹'),
          LocalizedText(
            '沿着书签，回到故事停下的地方。',
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 18),
          TextField(
            onChanged: (v) => setState(() => query = v),
            decoration: InputDecoration(
              filled: true,
              fillColor: scheme.surfaceContainerLowest.withValues(
                alpha: dark ? .72 : .92,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: BorderSide(
                  color: scheme.onSurface.withValues(alpha: .10),
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: BorderSide(
                  color: scheme.onSurface.withValues(alpha: .10),
                ),
              ),
              hint: const LocalizedText('搜索漫画、章节或笔记'),
              prefixIcon: const Icon(Icons.search, size: 20),
            ),
          ),
          const SizedBox(height: 14),
          ManxiaLensTabs<bool>(
            expand: true,
            value: marks,
            labels: const {false: '最近阅读', true: '书签与笔记'},
            onChanged: (v) => setState(() => marks = v),
          ),
          const SizedBox(height: 20),
          if (marks) ...[
            Row(
              children: [
                FilterChip(
                  label: const LocalizedText('只看页面收藏'),
                  selected: favoritesOnly,
                  onSelected: (v) {
                    HapticFeedback.selectionClick();
                    setState(() => favoritesOnly = v);
                  },
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: .10),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: ManxiaOdometerText(
                    '${filteredMarks.length}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: scheme.primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (widget.library.bookmarks.isEmpty)
              const Padding(
                padding: EdgeInsets.all(32),
                child: LocalizedText('阅读时点击书签，即可在这里保存某一页和笔记。'),
              ),
            for (final b in filteredMarks)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: ManxiaSwipeActionTile(
                  rightLabel: '翻到这一页',
                  leftLabel: '删除书签',
                  onSwipeRight: () => read(
                    ReadingRecord(
                      comic: Comic.fromJson(
                        Map<String, dynamic>.from(b['comic']),
                      ),
                      chapterPath: b['chapterPath'],
                      chapterTitle: b['chapterTitle'],
                      page: b['page'],
                      position: (b['position'] as num? ?? 0).toDouble(),
                      total: 0,
                      updatedAt: 0,
                    ),
                  ),
                  onSwipeLeft: () => widget.library.removeBookmark(b['id']),
                  child: Material(
                    color: scheme.surfaceContainerLowest.withValues(
                      alpha: dark ? .75 : .92,
                    ),
                    borderRadius: BorderRadius.circular(18),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => read(
                        ReadingRecord(
                          comic: Comic.fromJson(
                            Map<String, dynamic>.from(b['comic']),
                          ),
                          chapterPath: b['chapterPath'],
                          chapterTitle: b['chapterTitle'],
                          page: b['page'],
                          position: (b['position'] as num? ?? 0).toDouble(),
                          total: 0,
                          updatedAt: 0,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 3.5,
                              height: 46,
                              margin: const EdgeInsets.only(top: 2, right: 12),
                              decoration: BoxDecoration(
                                color: b['favorite'] == true
                                    ? scheme.primary
                                    : scheme.primary.withValues(alpha: .35),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      if (b['favorite'] == true)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            right: 5,
                                          ),
                                          child: Icon(
                                            Icons.bookmark_rounded,
                                            size: 15,
                                            color: scheme.primary,
                                          ),
                                        ),
                                      Expanded(
                                        child: Text(
                                          b['comic']['title'] as String,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontFamily: 'ArchiveSerif',
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  LocalizedText(
                                    '{chapter} · 第 {page} 页',
                                    arguments: {
                                      'chapter': b['chapterTitle'],
                                      'page': (b['page'] as int) + 1,
                                    },
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: scheme.primary,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  if ((b['note'] as String? ?? '').isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 5),
                                      child: Text(
                                        b['note'] as String,
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          height: 1.5,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: translate(
                                '删除书签',
                                Localizations.localeOf(context),
                              ),
                              icon: const Icon(
                                Icons.bookmark_remove_outlined,
                                size: 19,
                              ),
                              onPressed: () =>
                                  widget.library.removeBookmark(b['id']),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ] else ...[
            if (records.isEmpty)
              const Padding(
                padding: EdgeInsets.all(32),
                child: LocalizedText('这里还没有足迹，去翻开第一本漫画吧。'),
              ),
            for (final r in records) ...[
              if (lastDate !=
                  DateTime.fromMillisecondsSinceEpoch(
                    r.updatedAt,
                  ).toIso8601String().substring(0, 10))
                Padding(
                  padding: const EdgeInsets.only(top: 16, bottom: 10),
                  child: Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        lastDate = DateTime.fromMillisecondsSinceEpoch(
                          r.updatedAt,
                        ).toIso8601String().substring(0, 10),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: .5,
                          color: scheme.primary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Container(
                          height: .7,
                          color: scheme.onSurface.withValues(alpha: .10),
                        ),
                      ),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: ManxiaSwipeActionTile(
                  rightLabel: '继续阅读',
                  leftLabel: '移除足迹',
                  onSwipeRight: () => read(r),
                  onSwipeLeft: () => widget.library.removeHistory(r.comic),
                  child: Material(
                    color: scheme.surfaceContainerLowest.withValues(
                      alpha: dark ? .75 : .92,
                    ),
                    borderRadius: BorderRadius.circular(18),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => read(r),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                        child: Row(
                          children: [
                            DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(9),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: .14),
                                    blurRadius: 8,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(9),
                                child: SizedBox(
                                  width: 48,
                                  height: 66,
                                  child: ComicCover(r.comic, web: widget.web),
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    r.comic.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: 'ArchiveSerif',
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  LocalizedText(
                                    '{chapter} · 第 {page} / {total} 页',
                                    arguments: {
                                      'chapter': r.chapterTitle,
                                      'page': r.page + 1,
                                      'total': r.total,
                                    },
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                  if (r.total > 0) ...[
                                    const SizedBox(height: 7),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(3),
                                      child: LinearProgressIndicator(
                                        value: ((r.page + 1) / r.total)
                                            .clamp(0.0, 1.0),
                                        minHeight: 3,
                                        backgroundColor: scheme.primary
                                            .withValues(alpha: .12),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: translate(
                                '移除这条足迹',
                                Localizations.localeOf(context),
                              ),
                              icon: Icon(
                                Icons.close_rounded,
                                size: 18,
                                color: scheme.onSurfaceVariant,
                              ),
                              onPressed: () =>
                                  widget.library.removeHistory(r.comic),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ],
      );
    },
  );
}
