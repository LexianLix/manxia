import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/comic.dart';
import '../data/library.dart';
import 'book_link.dart';
import 'comic_image.dart';

class CabinetShelf extends StatelessWidget {
  const CabinetShelf({
    super.key,
    required this.books,
    required this.library,
    required this.web,
    required this.onOpen,
    required this.width,
  });

  final List<Comic> books;
  final Library library;
  final bool web;
  final double width;
  final ValueChanged<Comic> onOpen;

  List<Comic> get orderedBooks {
    final originals = library.books;
    final byPath = {for (final book in originals) book.path: book};
    final order = library.option<List>('shelfSpineOrder', const []);
    final paths = {
      for (final path in order)
        if (path is String && byPath.containsKey(path)) path,
    };
    // Carry forward the visual order of books moved in the v0.6.1 cabinets.
    for (var start = 0; start < originals.length; start += 12) {
      final end = math.min(start + 12, originals.length);
      final indices = List.generate(end - start, (i) => i);
      Offset place(int i) {
        final position = library.meta(originals[start + i])['cabinetPlacement'];
        final x = position is Map ? position['x'] : null;
        final y = position is Map ? position['y'] : null;
        if (x is num && y is num && x.isFinite && y.isFinite) {
          return Offset(x.toDouble().clamp(0, 1), y.toDouble().clamp(0, 1));
        }
        return Offset(.16 + i % 4 * .225, (i ~/ 4 + .51) / 3);
      }

      indices.sort((a, b) {
        final first = place(a), second = place(b);
        final row = (first.dy * 3).floor().compareTo((second.dy * 3).floor());
        if (row != 0) return row;
        final column = first.dx.compareTo(second.dx);
        return column == 0 ? a.compareTo(b) : column;
      });
      paths.addAll(indices.map((i) => originals[start + i].path));
    }
    return paths.map((path) => byPath[path]!).toList();
  }

  void move(Comic moving, Comic target, List<Comic> order) {
    if (moving.path == target.path) return;
    final paths = order.map((book) => book.path).toList();
    final from = paths.indexOf(moving.path);
    final to = paths.indexOf(target.path);
    if (from < 0 || to < 0) return;
    paths
      ..removeAt(from)
      ..insert(to, moving.path);
    library.setOption('shelfSpineOrder', paths);
  }

  @override
  Widget build(BuildContext context) {
    final order = orderedBooks;
    final visible = books.map((book) => book.path).toSet();
    final displayed = order.where((book) => visible.contains(book.path));
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final highContrast = MediaQuery.highContrastOf(context);
    final height = width < 540 ? 174.0 : 210.0;
    final normal = (width / 9).clamp(31.0, 48.0);
    final rows = <List<_StandingBook>>[];
    var remaining = 0.0;
    var index = 0;
    for (final book in displayed) {
      final featured = index % 17 == 0;
      final tilt = index % 9 == 6
          ? -.105
          : index % 11 == 8
          ? .08
          : 0.0;
      final spine = featured
          ? height * .54
          : normal +
                switch (index % 5) {
                  0 => 1.0,
                  1 => -2.0,
                  2 => 5.0,
                  3 => 0.0,
                  _ => -5.0,
                };
      final volume = _StandingBook(
        comic: book,
        width: math.min(spine, math.max(0, width - 2)),
        height: height - [20, 32, 14, 25, 17, 29, 10][index % 7],
        tilt: tilt,
        featured: featured,
      );
      if (volume.extent > remaining || rows.isEmpty) {
        rows.add([]);
        remaining = width;
      }
      rows.last.add(volume);
      remaining -= volume.extent;
      index++;
    }
    return SliverFixedExtentList.builder(
      itemExtent: height + 24,
      itemCount: rows.length,
      itemBuilder: (context, index) => Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: CustomPaint(
              painter: _ShelfLight(dark, highContrast, colors.outline),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: height,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final volume in rows[index])
                  _ShelfVolume(
                    key: ValueKey(volume.comic.path),
                    volume: volume,
                    web: web,
                    onOpen: onOpen,
                    onMove: (book) => move(book, volume.comic, order),
                    updated:
                        library.updates[volume.comic.path]?['changed'] == true,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StandingBook {
  const _StandingBook({
    required this.comic,
    required this.width,
    required this.height,
    required this.tilt,
    required this.featured,
  });

  final Comic comic;
  final double width, height, tilt;
  final bool featured;
  double get extent => width + 2 + tilt.abs() * height;
}

class _ShelfVolume extends StatelessWidget {
  const _ShelfVolume({
    super.key,
    required this.volume,
    required this.web,
    required this.onOpen,
    required this.onMove,
    required this.updated,
  });

  final _StandingBook volume;
  final bool web, updated;
  final ValueChanged<Comic> onOpen, onMove;

  @override
  Widget build(BuildContext context) {
    final book = volume.comic;
    final binding = _Spine(volume: volume, web: web, updated: updated);
    return SizedBox(
      width: volume.extent,
      height: volume.height,
      child: DragTarget<Comic>(
        onWillAcceptWithDetails: (details) => details.data.path != book.path,
        onAcceptWithDetails: (details) => onMove(details.data),
        builder: (context, candidates, rejects) => Align(
          alignment: volume.tilt < 0
              ? Alignment.bottomRight
              : Alignment.bottomLeft,
          child: Transform.rotate(
            angle: volume.tilt,
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              width: volume.width,
              height: volume.height,
              child: BookLink(
                comic: book,
                web: web,
                cover: binding,
                onOpen: onOpen,
                builder: (cover, open) => LongPressDraggable<Comic>(
                  data: book,
                  maxSimultaneousDrags: 1,
                  feedback: SizedBox(
                    width: volume.width,
                    height: volume.height,
                    child: binding,
                  ),
                  childWhenDragging: Opacity(opacity: .28, child: cover),
                  child: Tooltip(
                    message: book.title,
                    excludeFromSemantics: true,
                    triggerMode: TooltipTriggerMode.manual,
                    child: Semantics(
                      button: true,
                      label: book.title,
                      child: Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          onTap: open,
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            foregroundDecoration: candidates.isEmpty
                                ? null
                                : BoxDecoration(
                                    border: Border.all(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.primary,
                                      width: 2,
                                    ),
                                  ),
                            child: cover,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Spine extends StatelessWidget {
  const _Spine({
    required this.volume,
    required this.web,
    required this.updated,
  });

  final _StandingBook volume;
  final bool web, updated;

  @override
  Widget build(BuildContext context) {
    final book = volume.comic;
    final title = book.title;
    final eastAsian = RegExp(r'[　-鿿]').hasMatch(title);
    final binding = BorderRadius.circular(volume.featured ? 3 : 5);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: binding,
        boxShadow: const [
          BoxShadow(
            color: Color(0x3f141a1d),
            blurRadius: 4,
            offset: Offset(2, 2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: binding,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ComicImage(
              book.cover,
              web: web,
              fit: BoxFit.cover,
              cacheWidth: 192,
              fallback: const ColoredBox(color: Color(0xff48616a)),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Color(0x7410171c),
                    Color(0x45ffffff),
                    Color(0x0010171c),
                    Color(0x7010171c),
                  ],
                  stops: [0, .12, .34, 1],
                ),
              ),
            ),
            if (!volume.featured)
              Align(
                alignment: Alignment.bottomCenter,
                child: Container(
                  margin: const EdgeInsets.fromLTRB(4, 7, 4, 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 3,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xd0293740),
                    borderRadius: BorderRadius.circular(2),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: RotatedBox(
                      quarterTurns: eastAsian ? 0 : 1,
                      child: Text(
                        eastAsian ? title.characters.take(8).join('\n') : title,
                        maxLines: eastAsian ? 8 : 1,
                        textAlign: TextAlign.center,
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(
                          color: Color(0xfff7f3e9),
                          fontSize: 11,
                          fontFamily: 'ArchiveSerif',
                          fontWeight: FontWeight.w600,
                          height: 1.06,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (updated)
              const PositionedDirectional(
                top: 0,
                end: 5,
                child: SizedBox(
                  width: 4,
                  height: 13,
                  child: ColoredBox(color: Color(0xfff8d48d)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ShelfLight extends CustomPainter {
  const _ShelfLight(this.dark, this.highContrast, this.outline);

  final bool dark, highContrast;
  final Color outline;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height - 24;
    final surface = Rect.fromLTWH(0, y - 5, size.width, 14);
    final paint = Paint();
    if (!highContrast) {
      final glow = Rect.fromLTWH(0, 0, size.width, y);
      canvas.drawRect(
        glow,
        paint
          ..shader = RadialGradient(
            center: const Alignment(-.55, -.7),
            radius: .96,
            colors: [
              dark ? const Color(0x195addff) : const Color(0x26b6d6dd),
              Colors.transparent,
            ],
          ).createShader(glow),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          surface.shift(const Offset(0, 6)),
          const Radius.circular(3),
        ),
        paint
          ..shader = null
          ..color = dark ? const Color(0x8610171c) : const Color(0x38334855)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
      paint.maskFilter = null;
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(surface, const Radius.circular(3)),
      paint
        ..color = outline
        ..shader = highContrast
            ? null
            : LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0, .39, .43, 1],
                colors: dark
                    ? const [
                        Color(0xff394952),
                        Color(0xff596c78),
                        Color(0xff34454e),
                        Color(0xff232c35),
                      ]
                    : const [
                        Color(0xffcedde0),
                        Color(0xffecf3f4),
                        Color(0xffa5bbc3),
                        Color(0xff879da9),
                      ],
              ).createShader(surface),
    );
  }

  @override
  bool shouldRepaint(_ShelfLight oldDelegate) =>
      dark != oldDelegate.dark ||
      highContrast != oldDelegate.highContrast ||
      outline != oldDelegate.outline;
}
