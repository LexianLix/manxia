import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/comic.dart';
import '../data/library.dart';
import '../data/personal_review.dart';
import 'localized_text.dart';
import 'materials.dart';
import 'room_motion.dart';
import 'visible_listenable_builder.dart';

Future<void> editPersonalReview(
  BuildContext context,
  Library library,
  Comic comic,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  barrierColor: Colors.black.withValues(alpha: .22),
  sheetAnimationStyle: RoomMotion.sheet(context),
  builder: (_) => _ReviewEditor(library: library, comic: comic),
);

class PersonalReviewTile extends StatelessWidget {
  const PersonalReviewTile({
    super.key,
    required this.library,
    required this.comic,
    this.showBookTitle = false,
  });
  final Library library;
  final Comic comic;
  final bool showBookTitle;
  @override
  Widget build(BuildContext context) => VisibleListenableBuilder(
    listenable: library,
    builder: (context, _) {
      final scheme = Theme.of(context).colorScheme;
      final score = library.rating(comic);
      final note = library.reviewText(comic);
      final hasReview = score != null || note.isNotEmpty;
      return ListTile(
        key: const ValueKey('personal-review'),
        contentPadding: showBookTitle
            ? const EdgeInsets.symmetric(horizontal: 16, vertical: 8)
            : EdgeInsets.zero,
        leading: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: (hasReview ? scheme.primary : scheme.onSurface).withValues(
              alpha: hasReview ? .13 : .06,
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            hasReview ? Icons.star_rounded : Icons.star_outline_rounded,
            size: 20,
            color: hasReview ? scheme.primary : scheme.onSurfaceVariant,
          ),
        ),
        title: showBookTitle
            ? Text(
                comic.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'ArchiveSerif',
                  fontWeight: FontWeight.w600,
                ),
              )
            : const LocalizedText('我的评分与短评'),
        subtitle: !hasReview
            ? const LocalizedText('记下自己的阅读感受')
            : Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (score != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var i = 1; i <= 5; i++)
                              Icon(
                                i <= score
                                    ? Icons.star_rounded
                                    : Icons.star_outline_rounded,
                                size: 14,
                                color: i <= score
                                    ? scheme.primary
                                    : scheme.onSurface.withValues(alpha: .22),
                              ),
                          ],
                        ),
                      ),
                    if (note.isNotEmpty)
                      Text(
                        note,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.45,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
        trailing: const Icon(Icons.chevron_right, size: 18),
        onTap: () => editPersonalReview(context, library, comic),
      );
    },
  );
}

class _ReviewEditor extends StatefulWidget {
  const _ReviewEditor({required this.library, required this.comic});
  final Library library;
  final Comic comic;
  @override
  State<_ReviewEditor> createState() => _ReviewEditorState();
}

class _ReviewEditorState extends State<_ReviewEditor> {
  late int? stars = widget.library.rating(widget.comic);
  late final text = TextEditingController(
    text: widget.library.reviewText(widget.comic),
  );
  bool saving = false;

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  void _scrubStars(double localX, double totalWidth) {
    if (saving || totalWidth <= 0) return;
    final next = ((localX / totalWidth) * 5).ceil().clamp(1, 5);
    if (next != stars) {
      HapticFeedback.selectionClick();
      setState(() => stars = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: MilkGlass(
        radius: 28,
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: LocalizedText(
                      '我的评分与短评',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: translate('关闭', Localizations.localeOf(context)),
                    onPressed: saving ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
              Text(
                widget.comic.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'ArchiveSerif',
                  fontSize: 15,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 14),
              LayoutBuilder(
                builder: (context, constraints) {
                  final barWidth = constraints.maxWidth.clamp(200.0, 280.0);
                  return GestureDetector(
                    onHorizontalDragStart: (d) =>
                        _scrubStars(d.localPosition.dx, barWidth),
                    onHorizontalDragUpdate: (d) =>
                        _scrubStars(d.localPosition.dx, barWidth),
                    child: Container(
                      width: barWidth,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: .07),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: scheme.primary.withValues(alpha: .14),
                          width: .7,
                        ),
                      ),
                      child: Wrap(
                        alignment: WrapAlignment.spaceEvenly,
                        children: [
                          for (var i = 1; i <= 5; i++)
                            AnimatedScale(
                              scale: !reduced && stars != null && i <= stars!
                                  ? 1.12
                                  : 1.0,
                              duration: const Duration(milliseconds: 180),
                              curve: RoomMotion.ease,
                              child: IconButton(
                                tooltip: translate(
                                  '评分 {count} 星',
                                  Localizations.localeOf(context),
                                  arguments: {'count': i},
                                ),
                                isSelected: stars != null && i <= stars!,
                                onPressed: saving
                                    ? null
                                    : () {
                                        HapticFeedback.selectionClick();
                                        setState(
                                          () => stars = stars == i ? null : i,
                                        );
                                      },
                                icon: Icon(
                                  stars != null && i <= stars!
                                      ? Icons.star_rounded
                                      : Icons.star_outline_rounded,
                                  size: 30,
                                ),
                                color: scheme.primary,
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('review-text'),
                controller: text,
                maxLength: 500,
                minLines: 3,
                maxLines: 6,
                decoration: InputDecoration(
                  filled: true,
                  fillColor: scheme.surfaceContainerLowest.withValues(
                    alpha: .65,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(
                      color: scheme.onSurface.withValues(alpha: .12),
                    ),
                  ),
                  hintText: translate(
                    '写下自己的感想，仅保存在个人书库',
                    Localizations.localeOf(context),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              OverflowBar(
                alignment: MainAxisAlignment.end,
                spacing: 12,
                overflowSpacing: 8,
                children: [
                  TextButton(
                    onPressed: saving
                        ? null
                        : () => setState(() {
                            stars = null;
                            text.clear();
                          }),
                    child: const LocalizedText('清空内容'),
                  ),
                  FilledButton(
                    key: const ValueKey('save-review'),
                    onPressed: saving
                        ? null
                        : () async {
                            setState(() => saving = true);
                            try {
                              await widget.library.setReview(
                                widget.comic,
                                stars,
                                text.text,
                              );
                              if (context.mounted) Navigator.pop(context);
                            } catch (_) {
                              if (mounted) setState(() => saving = false);
                            }
                          },
                    child: const LocalizedText('保存'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
