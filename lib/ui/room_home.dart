import 'package:flutter/material.dart';

import '../data/comic.dart';
import '../data/library.dart';
import '../data/reading_journal.dart';
import 'book_object.dart';
import 'cover_atmosphere.dart';
import 'localized_text.dart';
import 'reading_stats_page.dart';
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
    required this.onDiscover,
    required this.onSettings,
    required this.onQueue,
    required this.onStatistics,
    required this.onUpdates,
  });

  final Library library;
  final bool web;
  final ReadingRecord? resume;
  final ValueChanged<Comic> onRead, onOpen;
  final VoidCallback onDiscover, onSettings, onQueue, onStatistics, onUpdates;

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
        const SizedBox(height: 22),
        if (current != null)
          _resumeCard(context, current)
        else
          RoomCoverPanel(
            onTap: onDiscover,
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Row(
                children: [
                  Icon(Icons.auto_stories_outlined, color: scheme.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: LocalizedText(
                      '发现漫画',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  const Icon(Icons.arrow_forward),
                ],
              ),
            ),
          ),
        if (updates.isNotEmpty || next != null) ...[
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (updates.isNotEmpty)
                Expanded(
                  child: _panel(
                    context,
                    '收藏更新',
                    updates.first.title,
                    Icons.new_releases_outlined,
                    onUpdates,
                    count: updates.length,
                  ),
                ),
              if (updates.isNotEmpty && next != null) const SizedBox(width: 10),
              if (next != null)
                Expanded(
                  child: _panel(
                    context,
                    '待读下一本',
                    next.title,
                    Icons.playlist_play_rounded,
                    onQueue,
                  ),
                ),
            ],
          ),
        ],
        if (history.isNotEmpty) ...[
          const SizedBox(height: 24),
          LocalizedText('最近读过', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = (constraints.maxWidth / 3.45).clamp(76.0, 126.0);
              return SizedBox(
                height:
                    width * 1.37 +
                    MediaQuery.textScalerOf(context).scale(53) +
                    14,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: history.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 13),
                  itemBuilder: (context, i) {
                    final record = history[i];
                    return SizedBox(
                      width: width,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => onRead(record.comic),
                        onLongPress: () => onOpen(record.comic),
                        child: Column(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(13),
                              child: SizedBox(
                                width: width,
                                height: width * 1.37,
                                child: ComicCover(record.comic, web: web),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              record.comic.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelMedium,
                            ),
                            Text(
                              record.chapterTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            Text(
                              '${(progress(record) * 100).round()}%',
                              style: TextStyle(
                                fontSize: 11,
                                color: scheme.primary,
                              ),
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
        const SizedBox(height: 24),
        _dailyGoal(context),
      ],
    );
  }

  Widget _panel(
    BuildContext context,
    String title,
    String comic,
    IconData icon,
    VoidCallback onPressed, {
    int? count,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return RoomCoverPanel(
      onTap: onPressed,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: scheme.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: LocalizedText(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (count != null) Text('$count'),
              ],
            ),
            const SizedBox(height: 7),
            Text(
              comic,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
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
    return RoomCoverPanel(
      onTap: () => onRead(record.comic),
      background: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xff26314b), Color(0xff172235), Color(0xff293b53)],
          ),
        ),
        child: CoverAtmosphere(
          url: record.comic.cover,
          web: web,
          coverWidth: 256,
          motion: library.motion,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: SizedBox(
                width: 76,
                height: 102,
                child: ComicCover(record.comic, web: web, cacheWidth: 256),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    label: translate('继续阅读', Localizations.localeOf(context)),
                    child: Text(
                      record.comic.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(
                        context,
                      ).textTheme.titleMedium?.copyWith(color: foreground),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    record.chapterTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: foreground.withValues(alpha: .87),
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (record.total > 0) ...[
                    Text(
                      '${record.page + 1} / ${record.total}',
                      style: TextStyle(fontSize: 13, color: foreground),
                    ),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(
                      value: progress(record),
                      color: foreground,
                      backgroundColor: foreground.withValues(alpha: .27),
                      minHeight: 3,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ],
                ],
              ),
            ),
            PopupMenuButton<int>(
              tooltip: translate('更多操作', Localizations.localeOf(context)),
              popUpAnimationStyle: RoomMotion.sheet(context),
              icon: Icon(Icons.more_vert, color: foreground, size: 19),
              onSelected: (index) =>
                  index == 0 ? onOpen(record.comic) : onQueue(),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 0, child: LocalizedText('漫画详情')),
                PopupMenuItem(value: 1, child: LocalizedText('待读队列')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _dailyGoal(BuildContext context) {
    final day = DateTime.now();
    final today =
        ReadingTotals(library.journal, since: day).byDay[readingDay(day)] ?? 0;
    final goal = library.option<int>('dailyReadingGoal', 30).clamp(5, 120);
    final fraction = (today / (goal * Duration.millisecondsPerMinute)).clamp(
      0.0,
      1.0,
    );
    final style = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onStatistics,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 12, 22),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: LocalizedText('今日阅读', style: style.titleMedium),
                  ),
                  PopupMenuButton<int>(
                    tooltip: translate('阅读目标', Localizations.localeOf(context)),
                    icon: const Icon(Icons.tune, size: 18),
                    popUpAnimationStyle: RoomMotion.sheet(context),
                    initialValue: goal,
                    onSelected: (value) =>
                        library.setOption('dailyReadingGoal', value),
                    itemBuilder: (_) => [
                      for (final minutes in [15, 30, 45, 60])
                        PopupMenuItem(
                          value: minutes,
                          child: LocalizedText(
                            '{count} 分钟',
                            arguments: {'count': minutes},
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              SizedBox.square(
                dimension: 166,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox.expand(
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(end: fraction),
                        duration: RoomMotion.duration(context, RoomMotion.page),
                        curve: RoomMotion.ease,
                        builder: (_, value, _) => CircularProgressIndicator(
                          value: value,
                          strokeWidth: 7,
                          strokeCap: StrokeCap.round,
                          backgroundColor: scheme.outlineVariant,
                          semanticsLabel: translate(
                            '阅读目标',
                            Localizations.localeOf(context),
                          ),
                        ),
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          readingDuration(context, today),
                          style: style.titleLarge,
                        ),
                        LocalizedText(
                          '目标 {count} 分钟',
                          arguments: {'count': goal},
                          style: style.bodySmall,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
