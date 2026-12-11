import 'package:flutter/material.dart';

import '../data/comic.dart';
import '../data/library.dart';
import 'book_object.dart';
import 'cover_atmosphere.dart';
import 'localized_text.dart';
import 'manxia_motion_kit.dart';
import 'room_design.dart';
import 'room_motion.dart';

class RoomHome extends StatelessWidget {
  const RoomHome({
    super.key,
    required this.library,
    required this.web,
    required this.resume,
    required this.onRead,
    required this.onOpen,
    required this.onSettings,
    required this.onQueue,
    required this.onUpdates,
  });

  final Library library;
  final bool web;
  final ReadingRecord? resume;
  final ValueChanged<Comic> onRead, onOpen;
  final VoidCallback onSettings, onQueue, onUpdates;

  static double progress(ReadingRecord record) => record.total <= 0
      ? 0
      : ((record.page + 1) / record.total).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final history = library.history.take(8).toList();
    final current = resume;
    final queue = library.readingQueue;
    final next = current == null
        ? queue.books.firstOrNull
        : queue.nextAfter(current.comic);
    final updates = library.books
        .where((book) => library.updates[book.path]?['changed'] == true)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RoomPageHeading(
          title: '主页',
          actions: [
            IconButton(
              tooltip: translate('设置', Localizations.localeOf(context)),
              onPressed: onSettings,
              icon: const Icon(Icons.account_circle_outlined, size: 25),
            ),
          ],
        ),
        if (current != null) ...[
          const SizedBox(height: 14),
          _resumeCard(context, current),
        ],
        if (updates.isNotEmpty || next != null) ...[
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (updates.isNotEmpty)
                Expanded(
                  child: _bentoPanel(
                    context,
                    title: '收藏更新',
                    comic: updates.first,
                    icon: Icons.new_releases_outlined,
                    onPressed: onUpdates,
                    count: updates.length,
                    accentDot: true,
                  ),
                ),
              if (updates.isNotEmpty && next != null) const SizedBox(width: 12),
              if (next != null)
                Expanded(
                  child: _bentoPanel(
                    context,
                    title: '待读下一本',
                    comic: next,
                    icon: Icons.playlist_play_rounded,
                    onPressed: onQueue,
                  ),
                ),
            ],
          ),
        ],
        if (history.isNotEmpty) ...[
          const SizedBox(height: 26),
          Row(
            children: [
              Expanded(
                child: LocalizedText(
                  '最近读过',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    letterSpacing: -.2,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: .09),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: ManxiaOdometerText(
                  '${history.length}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: scheme.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = (constraints.maxWidth / 3.45).clamp(78.0, 128.0);
              return SizedBox(
                height:
                    width * 1.37 +
                    MediaQuery.textScalerOf(context).scale(52) +
                    16,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: history.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 14),
                  itemBuilder: (context, i) {
                    final record = history[i];
                    final pct = (progress(record) * 100).round();
                    return SizedBox(
                      width: width,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => onRead(record.comic),
                        onLongPress: () => onOpen(record.comic),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(13),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: .14),
                                    blurRadius: 12,
                                    offset: const Offset(0, 6),
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(13),
                                child: SizedBox(
                                  width: width,
                                  height: width * 1.37,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      ComicCover(record.comic, web: web),
                                      Positioned(
                                        left: 6,
                                        right: 6,
                                        bottom: 6,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.black.withValues(
                                              alpha: .54,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              999,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Expanded(
                                                child: ClipRRect(
                                                  borderRadius:
                                                      BorderRadius.circular(2),
                                                  child: LinearProgressIndicator(
                                                    value: progress(record),
                                                    minHeight: 2.5,
                                                    color: Colors.white,
                                                    backgroundColor: Colors
                                                        .white
                                                        .withValues(alpha: .28),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 5),
                                              Text(
                                                '$pct%',
                                                style: const TextStyle(
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: Colors.white,
                                                  fontFeatures: [
                                                    FontFeature.tabularFigures(),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              record.comic.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelMedium
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              record.chapterTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ],
      ],
    );
  }

  Widget _bentoPanel(
    BuildContext context, {
    required String title,
    required Comic comic,
    required IconData icon,
    required VoidCallback onPressed,
    int? count,
    bool accentDot = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return RoomCoverPanel(
      onTap: onPressed,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 34,
                height: 48,
                child: ComicCover(comic, web: web, cacheWidth: 120),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (accentDot)
                        Container(
                          width: 7,
                          height: 7,
                          margin: const EdgeInsets.only(right: 6),
                          decoration: BoxDecoration(
                            color: scheme.primary,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: scheme.primary.withValues(alpha: .45),
                                blurRadius: 6,
                              ),
                            ],
                          ),
                        )
                      else ...[
                        Icon(icon, size: 15, color: scheme.primary),
                        const SizedBox(width: 5),
                      ],
                      Expanded(
                        child: LocalizedText(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (count != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.primary.withValues(alpha: .12),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: ManxiaOdometerText(
                            '$count',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: scheme.primary,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    comic.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _resumeCard(BuildContext context, ReadingRecord record) {
    final highContrast = MediaQuery.highContrastOf(context);
    final foreground = highContrast
        ? Theme.of(context).colorScheme.onSurface
        : Colors.white;
    final pct = (progress(record) * 100).round();
    return RoomCoverPanel(
      onTap: () => onRead(record.comic),
      background: Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xff232a42),
                  Color(0xff141c2c),
                  Color(0xff27354c),
                ],
              ),
            ),
          ),
          CoverAtmosphere(
            url: record.comic.cover,
            web: web,
            coverWidth: 280,
            motion: library.motion,
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.black.withValues(alpha: .18),
                  Colors.black.withValues(alpha: .46),
                ],
              ),
            ),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 14, 18),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            ManxiaInteractiveBook3D(
              width: 88,
              height: 122,
              radius: 11,
              enabled: library.motion,
              child: ComicCover(record.comic, web: web, cacheWidth: 280),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: foreground.withValues(alpha: .14),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: foreground.withValues(alpha: .20),
                            width: .6,
                          ),
                        ),
                        child: LocalizedText(
                          '继续阅读',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: .4,
                            color: foreground,
                          ),
                        ),
                      ),
                      const Spacer(),
                      PopupMenuButton<int>(
                        tooltip: translate(
                          '更多操作',
                          Localizations.localeOf(context),
                        ),
                        popUpAnimationStyle: RoomMotion.sheet(context),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        icon: Icon(Icons.more_horiz, color: foreground, size: 20),
                        onSelected: (index) =>
                            index == 0 ? onOpen(record.comic) : onQueue(),
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 0, child: LocalizedText('漫画详情')),
                          PopupMenuItem(value: 1, child: LocalizedText('待读队列')),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    record.comic.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontFamily: 'ArchiveSerif',
                      fontSize: 19,
                      height: 1.25,
                      color: foreground,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    record.chapterTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: foreground.withValues(alpha: .82),
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (record.total > 0) ...[
                    Row(
                      children: [
                        ManxiaOdometerText(
                          '${record.page + 1} / ${record.total}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: foreground,
                          ),
                        ),
                        const SizedBox(width: 8),
                        ManxiaOdometerText(
                          '$pct%',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: foreground.withValues(alpha: .74),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: progress(record),
                        color: foreground,
                        backgroundColor: foreground.withValues(alpha: .24),
                        minHeight: 3.5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
