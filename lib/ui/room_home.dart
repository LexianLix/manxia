import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/comic.dart';
import '../data/library.dart';
import 'book_object.dart';
import 'cover_atmosphere.dart';
import 'localized_text.dart';
import 'manxia_motion_kit.dart';
import 'room_design.dart';

/// Editorial Apple-Books / Panels inspired Bookroom Hero Stage:
/// zero-friction 1-tap resume with full-bleed cover atmosphere & 3D tankobon.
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
    this.onDiscover,
    this.showHeading = false,
  });

  final Library library;
  final bool web;
  final ReadingRecord? resume;
  final ValueChanged<Comic> onRead, onOpen;
  final VoidCallback onSettings, onQueue, onUpdates;
  final VoidCallback? onDiscover;
  final bool showHeading;

  static double progress(ReadingRecord record) => record.total <= 0
      ? 0
      : ((record.page + 1) / record.total).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final current = resume;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showHeading)
          RoomPageHeading(
            title: '书房',
            actions: [
              IconButton(
                tooltip: translate('设置', Localizations.localeOf(context)),
                onPressed: onSettings,
                icon: const Icon(Icons.account_circle_outlined, size: 24),
              ),
            ],
          ),
        if (current != null)
          _readingHeroStage(context, current)
        else
          _emptyWelcomeStage(context),
      ],
    );
  }

  Widget _emptyWelcomeStage(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(22, 26, 22, 24),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? [const Color(0xff1E1C24), const Color(0xff141319)]
              : [const Color(0xffF1E8DA), const Color(0xffF9F5EE)],
        ),
        border: Border.all(
          color: scheme.onSurface.withValues(alpha: dark ? .10 : .08),
          width: .8,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? .30 : .06),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(999),
            ),
            child: LocalizedText(
              '私人漫画书房',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: .6,
                color: scheme.primary,
              ),
            ),
          ),
          const SizedBox(height: 14),
          LocalizedText(
            '挑一本喜欢的漫画，\n安静翻开第一页。',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              fontFamily: 'ArchiveSerif',
              height: 1.35,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 18),
          if (onDiscover != null)
            FilledButton.icon(
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                shape: const StadiumBorder(),
              ),
              onPressed: () {
                HapticFeedback.selectionClick();
                onDiscover!();
              },
              icon: const Icon(Icons.explore_outlined, size: 18),
              label: const LocalizedText('去发现好漫画'),
            ),
        ],
      ),
    );
  }

  Widget _readingHeroStage(BuildContext context, ReadingRecord record) {
    final scheme = Theme.of(context).colorScheme;
    final highContrast = MediaQuery.highContrastOf(context);
    final fg = highContrast ? scheme.onSurface : Colors.white;
    final pct = (progress(record) * 100).round();
    final compact = MediaQuery.sizeOf(context).width < 360;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .22),
            blurRadius: 26,
            spreadRadius: -6,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Material(
          color: const Color(0xff1A1A20),
          child: InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              onRead(record.comic);
            },
            onLongPress: () => onOpen(record.comic),
            child: Stack(
              children: [
                if (!highContrast) ...[
                  Positioned.fill(
                    child: CoverAtmosphere(
                      url: record.comic.cover,
                      web: web,
                      coverWidth: 360,
                      motion: library.motion,
                    ),
                  ),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Colors.black.withValues(alpha: .26),
                            Colors.black.withValues(alpha: .62),
                          ],
                        ),
                      ),
                    ),
                  ),
                ] else
                  Positioned.fill(child: ColoredBox(color: scheme.surfaceContainerLow)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      ManxiaInteractiveBook3D(
                        width: compact ? 96 : 116,
                        height: compact ? 136 : 164,
                        radius: 13,
                        enabled: library.motion,
                        child: ComicCover(
                          record.comic,
                          web: web,
                          cacheWidth: 340,
                        ),
                      ),
                      const SizedBox(width: 20),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: fg.withValues(alpha: .16),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: fg.withValues(alpha: .22),
                                      width: .6,
                                    ),
                                  ),
                                  child: LocalizedText(
                                    '正在阅读',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: .5,
                                      color: fg,
                                    ),
                                  ),
                                ),
                                const Spacer(),
                                InkWell(
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () => onOpen(record.comic),
                                  child: Padding(
                                    padding: const EdgeInsets.all(6),
                                    child: Icon(
                                      Icons.info_outline_rounded,
                                      size: 18,
                                      color: fg.withValues(alpha: .78),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              record.comic.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.headlineSmall
                                  ?.copyWith(
                                    fontFamily: 'ArchiveSerif',
                                    fontSize: 21,
                                    height: 1.24,
                                    fontWeight: FontWeight.w700,
                                    color: fg,
                                  ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              record.chapterTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: fg.withValues(alpha: .82),
                              ),
                            ),
                            const SizedBox(height: 12),
                            if (record.total > 0) ...[
                              Row(
                                children: [
                                  ManxiaOdometerText(
                                    '${record.page + 1} / ${record.total}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: fg,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  ManxiaOdometerText(
                                    '$pct%',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: fg.withValues(alpha: .70),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: progress(record),
                                  color: fg,
                                  backgroundColor: fg.withValues(alpha: .22),
                                  minHeight: 3.5,
                                ),
                              ),
                              const SizedBox(height: 14),
                            ],
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: highContrast
                                    ? scheme.primary
                                    : Colors.white.withValues(alpha: .94),
                                borderRadius: BorderRadius.circular(999),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: .22),
                                    blurRadius: 12,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.play_arrow_rounded,
                                    size: 18,
                                    color: highContrast
                                        ? Colors.white
                                        : const Color(0xff1A1A20),
                                  ),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: LocalizedText(
                                      '继续阅读',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: highContrast
                                            ? Colors.white
                                            : const Color(0xff1A1A20),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
