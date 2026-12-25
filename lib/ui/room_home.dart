import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/comic.dart';
import '../data/library.dart';
import 'book_object.dart';
import 'localized_text.dart';
import 'manxia_motion_kit.dart';
import 'room_design.dart';
import 'room_motion.dart';

/// Bright, crisp comic-reader Continue Reading strip (Bilibili Comics / Panels
/// Light / Grain aesthetic): pure white elevated card in light mode, compact so
/// the 3-column bookroom cover grid shines immediately above the fold.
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
    this.onBookOrigin,
    this.showHeading = false,
  });

  final Library library;
  final bool web;
  final ReadingRecord? resume;
  final ValueChanged<Comic> onRead, onOpen;
  final VoidCallback onSettings, onQueue, onUpdates;
  final VoidCallback? onDiscover;
  final void Function(Comic comic, Rect rect)? onBookOrigin;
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
          _continueReadingCard(context, current)
        else
          _emptyWelcomeCard(context),
      ],
    );
  }

  Widget _emptyWelcomeCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
      decoration: BoxDecoration(
        color: dark ? const Color(0xff181A20) : Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: scheme.onSurface.withValues(alpha: dark ? .10 : .07),
          width: .8,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? .24 : .045),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: .10),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: LocalizedText(
                    '私人漫画书房',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                LocalizedText(
                  '挑一本喜欢的漫画，\n安静翻开第一页。',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontFamily: 'ArchiveSerif',
                    height: 1.32,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 14),
                if (onDiscover != null)
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: dark
                          ? Colors.white
                          : const Color(0xff161618),
                      foregroundColor: dark
                          ? const Color(0xff161618)
                          : Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      shape: const StadiumBorder(),
                    ),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      onDiscover!();
                    },
                    icon: const Icon(Icons.explore_outlined, size: 17),
                    label: const LocalizedText('去发现好漫画'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _continueReadingCard(BuildContext context, ReadingRecord record) =>
      _TactilePressCard(
        child: _buildContinueReadingCardBody(context, record),
      );

  Widget _buildContinueReadingCardBody(
    BuildContext context,
    ReadingRecord record,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final pct = (progress(record) * 100).round();
    final coverKey = GlobalKey();
    void reportOrigin() {
      final box = coverKey.currentContext?.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize) {
        onBookOrigin?.call(
          record.comic,
          box.localToGlobal(Offset.zero) & box.size,
        );
      }
    }

    return Container(
      decoration: BoxDecoration(
        color: dark ? const Color(0xff181A20) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: scheme.onSurface.withValues(alpha: dark ? .10 : .065),
          width: .8,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? .28 : .05),
            blurRadius: 20,
            spreadRadius: -4,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            reportOrigin();
            onRead(record.comic);
          },
          onLongPress: () {
            reportOrigin();
            onOpen(record.comic);
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 16, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  key: coverKey,
                  width: 74,
                  height: 104,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: dark ? .38 : .14),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: ComicCover(
                      record.comic,
                      web: web,
                      cacheWidth: 240,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: scheme.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          LocalizedText(
                            '正在阅读',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: scheme.primary,
                            ),
                          ),
                          if (record.total > 0) ...[
                            const SizedBox(width: 8),
                            ManxiaOdometerText(
                              '${record.page + 1} / ${record.total} · $pct%',
                              style: TextStyle(
                                fontSize: 11,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                          const Spacer(),
                          InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () => onOpen(record.comic),
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: Icon(
                                Icons.more_horiz_rounded,
                                size: 18,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        record.comic.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              fontWeight: FontWeight.w700,
                              fontSize: 16.5,
                              height: 1.25,
                            ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        record.chapterTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          if (record.total > 0)
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: progress(record),
                                  color: scheme.primary,
                                  backgroundColor: scheme.onSurface.withValues(
                                    alpha: dark ? .12 : .07,
                                  ),
                                  minHeight: 4,
                                ),
                              ),
                            ),
                          if (record.total > 0) const SizedBox(width: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: dark
                                  ? Colors.white
                                  : const Color(0xff161618),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.play_arrow_rounded,
                                  size: 15,
                                  color: dark
                                      ? const Color(0xff161618)
                                      : Colors.white,
                                ),
                                const SizedBox(width: 2),
                                LocalizedText(
                                  '继续阅读',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: dark
                                        ? const Color(0xff161618)
                                        : Colors.white,
                                  ),
                                ),
                              ],
                            ),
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
      ),
    );
  }
}


class _TactilePressCard extends StatefulWidget {
  const _TactilePressCard({required this.child});
  final Widget child;
  @override
  State<_TactilePressCard> createState() => _TactilePressCardState();
}

class _TactilePressCardState extends State<_TactilePressCard> {
  bool _down = false;
  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Listener(
      onPointerDown: (_) {
        if (!_down) setState(() => _down = true);
      },
      onPointerUp: (_) {
        if (_down) setState(() => _down = false);
      },
      onPointerCancel: (_) {
        if (_down) setState(() => _down = false);
      },
      child: AnimatedScale(
        scale: _down && !reduced ? .975 : 1.0,
        duration: RoomMotion.duration(context, RoomMotion.press),
        curve: RoomMotion.ease,
        child: widget.child,
      ),
    );
  }
}
