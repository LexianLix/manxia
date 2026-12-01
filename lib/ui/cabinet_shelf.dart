import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/comic.dart';
import '../data/library.dart';
import '../data/offline_library.dart';
import 'book_object.dart';
import 'localized_text.dart';

/// Books keep their original path and metadata. The optional placement is a
/// normalized position within one cabinet, independent of screen dimensions.
class CabinetShelf extends StatefulWidget {
  const CabinetShelf({
    super.key,
    required this.books,
    required this.library,
    required this.web,
    required this.onOpen,
  });

  final List<Comic> books;
  final Library library;
  final bool web;
  final ValueChanged<Comic> onOpen;

  @override
  State<CabinetShelf> createState() => _CabinetShelfState();
}

class _CabinetShelfState extends State<CabinetShelf> {
  static const perCabinet = 12;
  int page = 0;
  String? dragging;
  Offset? dragStart, dragPosition;

  Map? savedPlacement(Comic book) {
    final value = widget.library.meta(book)['cabinetPlacement'];
    return value is Map ? value : null;
  }

  Offset placement(Comic book, int index) {
    final saved = savedPlacement(book);
    final x = saved?['x'], y = saved?['y'];
    if (x is num && y is num && x.isFinite && y.isFinite) {
      return Offset(x.toDouble(), y.toDouble());
    }
    final column = index % 4, row = index ~/ 4;
    return Offset(
      .16 + column * .225 + [0, -.014, .019, -.009][column],
      (row + .51) / 3 + [0, -.012, .008, -.015][column],
    );
  }

  void drop(Comic book) {
    final position = dragPosition;
    if (dragging != book.path || position == null) return;
    setState(() {
      dragging = null;
      dragStart = dragPosition = null;
    });
    widget.library.setMeta(book, {
      'cabinetPlacement': {
        'x': position.dx,
        'y': position.dy,
        'order': DateTime.now().microsecondsSinceEpoch,
      },
    });
  }

  @override
  Widget build(BuildContext context) {
    final count = (widget.books.length / perCabinet).ceil();
    final current = page.clamp(0, math.max(0, count - 1)).toInt();
    final visible = widget.books
        .skip(current * perCabinet)
        .take(perCabinet)
        .toList();
    final order = List.generate(visible.length, (index) => index)
      ..sort((a, b) {
        if (visible[a].path == dragging) return 1;
        if (visible[b].path == dragging) return -1;
        final first = savedPlacement(visible[a])?['order'];
        final second = savedPlacement(visible[b])?['order'];
        final comparison = (first is num ? first : 0).compareTo(
          second is num ? second : 0,
        );
        return comparison == 0 ? a.compareTo(b) : comparison;
      });
    final scheme = Theme.of(context).colorScheme;
    final highContrast = MediaQuery.highContrastOf(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840),
          child: LayoutBuilder(
            builder: (context, box) {
              final width = box.maxWidth;
              final height = (width * 1.27).clamp(360.0, 675.0);
              final coverWidth = math.min(width * .224, height * .16);
              final coverHeight = coverWidth * 1.5;
              Offset clamp(Offset value) => Offset(
                value.dx.clamp(
                  (coverWidth / 2 + 9) / width,
                  1 - (coverWidth / 2 + 9) / width,
                ),
                value.dy.clamp(
                  (coverHeight / 2 + 8) / height,
                  1 - (coverHeight / 2 + 8) / height,
                ),
              );
              return SizedBox(
                height: height,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      RepaintBoundary(
                        child: CustomPaint(
                          painter: _CabinetLight(
                            dark: scheme.brightness == Brightness.dark,
                            highContrast: highContrast,
                            surface: scheme.surface,
                          ),
                        ),
                      ),
                      for (final i in order)
                        Builder(
                          key: ValueKey(visible[i].path),
                          builder: (context) {
                            final book = visible[i];
                            final isDragging = dragging == book.path;
                            final point = clamp(
                              (isDragging ? dragPosition : null) ??
                                  placement(book, i),
                            );
                            final offline =
                                OfflineLibrary.instance
                                    ?.chapters(book)
                                    .isNotEmpty ??
                                false;
                            final saved = widget.library.shelfRecord(book);
                            final updates =
                                widget.library.updates[book.path]?['changed'] ==
                                true;
                            final locale = Localizations.localeOf(context);
                            final badges = [
                              if (updates) translate('有更新', locale),
                              if (offline) translate('已下载', locale),
                            ];
                            return Positioned(
                              left: point.dx * width - coverWidth / 2,
                              top: point.dy * height - coverHeight / 2,
                              width: coverWidth,
                              height: coverHeight,
                              child: Semantics(
                                button: true,
                                label: book.title,
                                value: badges.isEmpty
                                    ? null
                                    : badges.join(' · '),
                                child: Tooltip(
                                  message: book.title,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => widget.onOpen(book),
                                    onLongPressStart: (_) {
                                      setState(() {
                                        dragging = book.path;
                                        dragStart = dragPosition = point;
                                      });
                                    },
                                    onLongPressMoveUpdate: (details) {
                                      final start = dragStart;
                                      if (dragging != book.path ||
                                          start == null) {
                                        return;
                                      }
                                      final delta = details.offsetFromOrigin;
                                      setState(
                                        () => dragPosition = clamp(
                                          start +
                                              Offset(
                                                delta.dx / width,
                                                delta.dy / height,
                                              ),
                                        ),
                                      );
                                    },
                                    onLongPressEnd: (_) => drop(book),
                                    onLongPressCancel: () {
                                      if (dragging == book.path) {
                                        setState(() {
                                          dragging = null;
                                          dragStart = dragPosition = null;
                                        });
                                      }
                                    },
                                    child: Transform(
                                      alignment: Alignment.center,
                                      transform: Matrix4.identity()
                                        ..setEntry(3, 2, .001)
                                        ..rotateZ(
                                          isDragging
                                              ? .02
                                              : (i % 4 - 1.5) * .035,
                                        )
                                        ..rotateY((point.dx - .5) * -.42),
                                      child: RepaintBoundary(
                                        child: BookFlight(
                                          enabled:
                                              widget.library.motion &&
                                              !isDragging,
                                          child: BookObject(
                                            book,
                                            web: widget.web,
                                            flattening: .32,
                                            light: .55 - point.dx,
                                            exposure: isDragging ? 1 : .86,
                                            number:
                                                current * perCabinet + i + 1,
                                            hasUpdates: updates,
                                            downloaded: offline,
                                            readProgress:
                                                saved != null && saved.total > 0
                                                ? (saved.page + 1) / saved.total
                                                : null,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 9),
          child: LocalizedText(
            '长按封面拖动摆放',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        if (count > 1)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                onPressed: current == 0
                    ? null
                    : () => setState(() => page = current - 1),
                tooltip: translate('上一页', Localizations.localeOf(context)),
                icon: const Icon(Icons.chevron_left),
              ),
              Text('${current + 1} / $count'),
              IconButton(
                onPressed: current + 1 >= count
                    ? null
                    : () => setState(() => page = current + 1),
                tooltip: translate('下一页', Localizations.localeOf(context)),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
      ],
    );
  }
}

class _CabinetLight extends CustomPainter {
  const _CabinetLight({
    required this.dark,
    required this.highContrast,
    required this.surface,
  });
  final bool dark, highContrast;
  final Color surface;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    final bounds = Offset.zero & size;
    final wall = dark ? const Color(0xff282322) : const Color(0xffe3d2b8);
    canvas.drawRect(bounds, paint..color = highContrast ? surface : wall);
    for (var row = 0; row < 3; row++) {
      final top = row * size.height / 3;
      final height = size.height / 3;
      final stage = Rect.fromLTWH(9, top + 4, size.width - 18, height - 8);
      if (!highContrast) {
        canvas.drawRect(
          stage,
          paint
            ..shader = RadialGradient(
              center: const Alignment(-.54, -.94),
              radius: 1.22,
              colors: dark
                  ? const [
                      Color(0xff7a5840),
                      Color(0xff382b2a),
                      Color(0xff1a1619),
                    ]
                  : const [
                      Color(0xfffff1d6),
                      Color(0xffe0c8a8),
                      Color(0xffad896c),
                    ],
              stops: const [0, .52, 1],
            ).createShader(stage),
        );
        paint.shader = null;
      }
      final front = Rect.fromLTWH(0, top + height - 10, size.width, 10);
      canvas.drawRect(
        front,
        paint..color = dark ? const Color(0xff493329) : const Color(0xff916749),
      );
      canvas.drawLine(
        front.topLeft,
        front.topRight,
        paint
          ..color = const Color(0xffd0a579)
          ..strokeWidth = 1.4,
      );
      if (!highContrast) {
        final beam = Rect.fromLTWH(
          stage.left + 13,
          stage.top + 3,
          stage.width * .42,
          2,
        );
        canvas.drawRect(
          beam,
          paint
            ..color = const Color(0xffffe3ae)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
        );
        paint.maskFilter = null;
      }
    }
  }

  @override
  bool shouldRepaint(_CabinetLight old) =>
      old.dark != dark ||
      old.highContrast != highContrast ||
      old.surface != surface;
}
