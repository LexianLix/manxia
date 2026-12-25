import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/comic.dart';
import '../data/library.dart';
import 'book_link.dart';
import 'comic_image.dart';
import 'localized_text.dart';
import 'room_motion.dart';

typedef _DropSlot = ({int row, int gap});

class CabinetShelf extends StatefulWidget {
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

  @override
  State<CabinetShelf> createState() => _CabinetShelfState();
}

class _CabinetShelfState extends State<CabinetShelf>
    with SingleTickerProviderStateMixin {
  static const orderKey = 'shelfSpineOrder';
  final openSeries = <String>{};
  final rowKeys = <int, GlobalKey>{};
  final indicator = ValueNotifier<_DropSlot?>(null);
  late final edgeScroll = createTicker(scrollAtEdge);
  Comic? dragging;
  Offset? pointer;
  Duration? lastTick;
  List<List<_StandingBook>> rows = [];
  List<Comic> order = const [];
  Map<String, List<Comic>> series = const {};
  Map<String, String> bookSeries = const {};

  Library get library => widget.library;

  List<Comic> get orderedBooks {
    final originals = library.books;
    final byPath = {for (final book in originals) book.path: book};
    final saved = library.option<List>(orderKey, const []);
    final paths = {
      for (final path in saved)
        if (path is String && byPath.containsKey(path)) path,
    };
    // Preserve the relative order of books moved in v0.6.1 cabinets.
    for (var start = 0; start < originals.length; start += 12) {
      final end = math.min(start + 12, originals.length);
      final pending = <({String path, int index, Offset place})>[];
      for (var i = start; i < end; i++) {
        final book = originals[i];
        if (paths.contains(book.path)) continue;
        final index = i - start;
        final position = library.meta(book)['cabinetPlacement'];
        final x = position is Map ? position['x'] : null;
        final y = position is Map ? position['y'] : null;
        final place = x is num && y is num && x.isFinite && y.isFinite
            ? Offset(x.toDouble().clamp(0, 1), y.toDouble().clamp(0, 1))
            : Offset(.16 + index % 4 * .225, (index ~/ 4 + .51) / 3);
        pending.add((path: book.path, index: i, place: place));
      }
      pending.sort((a, b) {
        final row = (a.place.dy * 3).floor().compareTo(
          (b.place.dy * 3).floor(),
        );
        if (row != 0) return row;
        final column = a.place.dx.compareTo(b.place.dx);
        return column == 0 ? a.index.compareTo(b.index) : column;
      });
      paths.addAll(pending.map((item) => item.path));
    }
    return paths.map((path) => byPath[path]!).toList();
  }

  Rect? viewport(ScrollableState? scrollable) {
    final box = scrollable?.context.findRenderObject();
    return box is RenderBox && box.attached && box.hasSize
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
  }

  void startDrag(Comic comic, Offset? position) {
    if (dragging != null) return;
    dragging = comic;
    if (position != null) updateDrag(comic, position);
  }

  void updateDrag(Comic comic, Offset position) {
    if (dragging?.path != comic.path) return;
    pointer = position;
    indicator.value = targetAt(position);
    final bounds = viewport(Scrollable.maybeOf(context));
    if (bounds != null && edgeVelocity(bounds, position) != 0) {
      if (!edgeScroll.isActive) edgeScroll.start();
    } else {
      stopEdgeScroll();
    }
  }

  double edgeVelocity(Rect bounds, Offset position) {
    if (position.dx < bounds.left ||
        position.dx > bounds.right ||
        position.dy < bounds.top - 12 ||
        position.dy > bounds.bottom + 12) {
      return 0;
    }
    // Leave room for the floating phone dock while dragging down.
    final band = math.min(82.0, bounds.height / 4);
    final up = (bounds.top + band - position.dy) / band;
    final down = (position.dy - (bounds.bottom - band)) / band;
    return (down.clamp(0.0, 1.0) - up.clamp(0.0, 1.0)) * 620;
  }

  void scrollAtEdge(Duration elapsed) {
    final point = pointer;
    final scrollable = Scrollable.maybeOf(context);
    final bounds = viewport(scrollable);
    if (dragging == null ||
        point == null ||
        bounds == null ||
        scrollable == null ||
        !scrollable.position.hasContentDimensions) {
      stopEdgeScroll();
      return;
    }
    final velocity = edgeVelocity(bounds, point);
    final position = scrollable.position;
    final delta = (elapsed - (lastTick ?? Duration.zero)).inMicroseconds;
    lastTick = elapsed;
    final distance = velocity * delta.clamp(0, 32000) / 1000000;
    final next = (position.pixels + distance).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (velocity == 0 ||
        velocity < 0 && next <= position.minScrollExtent ||
        velocity > 0 && next >= position.maxScrollExtent) {
      if (next != position.pixels) position.jumpTo(next);
      stopEdgeScroll();
    } else if (next != position.pixels) {
      position.jumpTo(next);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && dragging != null && pointer != null) {
        indicator.value = targetAt(pointer!);
      }
    });
  }

  void stopEdgeScroll() {
    edgeScroll.stop();
    lastTick = null;
  }

  _DropSlot? targetAt(Offset point) {
    final bounds = viewport(Scrollable.maybeOf(context));
    if (bounds == null || !bounds.contains(point)) return null;
    for (final entry in rowKeys.entries) {
      final box = entry.value.currentContext?.findRenderObject();
      if (box is! RenderBox ||
          !box.attached ||
          !box.hasSize ||
          entry.key >= rows.length) {
        continue;
      }
      // A kept-alive row outside the viewport has a singular paint transform.
      final origin = box.localToGlobal(Offset.zero);
      if (!origin.dx.isFinite || !origin.dy.isFinite) continue;
      final local = box.globalToLocal(point);
      if (!(Offset.zero & box.size).contains(local)) continue;
      final row = rows[entry.key];
      var edge = 0.0;
      var gap = 0;
      while (gap < row.length && local.dx >= edge + row[gap].extent / 2) {
        edge += row[gap].extent;
        gap++;
      }
      final drop = (row: entry.key, gap: gap);
      return insertionAnchor(drop) == null ? null : drop;
    }
    return null;
  }

  ({String path, bool before})? insertionAnchor(_DropSlot drop) {
    final moving = dragging?.path;
    if (moving == null) return null;
    final name = bookSeries[moving];
    final row = rows[drop.row];
    String? anchor(_StandingBook volume) {
      if (volume.comic.path == moving && !volume.box) return null;
      if (name != null) {
        return !volume.box && volume.series == name ? volume.comic.path : null;
      }
      final members = series[volume.series];
      return members?.first.path ?? volume.comic.path;
    }

    final right = drop.gap < row.length ? anchor(row[drop.gap]) : null;
    if (right != null) return (path: right, before: true);
    final left = drop.gap > 0 ? anchor(row[drop.gap - 1]) : null;
    return left == null ? null : (path: left, before: false);
  }

  void endDrag(Comic moving, {bool cancelled = false}) {
    if (dragging?.path != moving.path) return;
    final position = pointer;
    final drop = cancelled || position == null ? null : targetAt(position);
    final anchor = drop == null ? null : insertionAnchor(drop);
    stopEdgeScroll();
    dragging = null;
    pointer = null;
    indicator.value = null;
    if (anchor == null) return;
    final previous = order.map((book) => book.path).toList();
    final siblings = series[bookSeries[moving.path]];
    final members = siblings?.map((book) => book.path).toSet();
    final relevant = members == null
        ? previous
        : previous.where(members.contains).toList();
    final sorted = List<String>.of(relevant)..remove(moving.path);
    final index = sorted.indexOf(anchor.path);
    if (index < 0) return;
    final insertion = index + (anchor.before ? 0 : 1);
    if (relevant.indexOf(moving.path) == insertion) return;
    sorted.insert(insertion, moving.path);
    var member = 0;
    final changed = members == null
        ? sorted
        : [
            for (final path in previous)
              if (members.contains(path)) sorted[member++] else path,
          ];
    final currentLibrary = library;
    currentLibrary.setOption(orderKey, changed);
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: const LocalizedText('已调整书架顺序'),
        behavior: SnackBarBehavior.floating,
        action: SnackBarAction(
          label: translate('撤销', Localizations.localeOf(context)),
          onPressed: () {
            if (identical(currentLibrary.options[orderKey], changed)) {
              currentLibrary.setOption(orderKey, previous);
            }
          },
        ),
      ),
    );
  }

  @override
  void dispose() {
    edgeScroll.dispose();
    indicator.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    order = orderedBooks;
    final visible = widget.books.map((book) => book.path).toSet();
    final displayed = order
        .where((book) => visible.contains(book.path))
        .toList();
    series = {};
    for (final book in displayed) {
      final value = library.meta(book)['series'];
      if (value is! String || value.trim().isEmpty) continue;
      (series[value.trim()] ??= []).add(book);
    }
    series.removeWhere((_, members) => members.length < 2);
    bookSeries = {
      for (final entry in series.entries)
        for (final member in entry.value) member.path: entry.key,
    };
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final width = widget.width;
    final highContrast = MediaQuery.highContrastOf(context);
    final height = width < 540 ? 174.0 : 210.0;
    final normal = (width / 9).clamp(31.0, 48.0);
    rows = [];
    var remaining = 0.0;
    var index = 0;
    void addVolume(Comic book, {String? name, bool box = false}) {
      final featured = !box && name == null && index % 17 == 0;
      final tilt = box
          ? 0.0
          : index % 9 == 6
          ? -.105
          : index % 11 == 8
          ? .08
          : 0.0;
      final volumeHeight = box
          ? height - 15
          : height - [20, 32, 14, 25, 17, 29, 10][index % 7];
      final spine = box
          ? normal * 2.15
          : featured
          ? height * .54
          : normal + [1, -2, 5, 0, -5][index % 5];
      final volume = _StandingBook(
        comic: book,
        width: math.min(
          spine,
          math.max(0, width - 2 - tilt.abs() * volumeHeight),
        ),
        height: volumeHeight,
        tilt: tilt,
        featured: featured,
        series: name,
        box: box,
      );
      if (volume.extent > remaining || rows.isEmpty) {
        rows.add([]);
        remaining = width;
      }
      rows.last.add(volume);
      remaining -= volume.extent;
      index++;
    }

    for (final book in displayed) {
      final name = bookSeries[book.path];
      if (name == null) {
        addVolume(book);
        continue;
      }
      final members = series[name]!;
      if (members.first.path != book.path) continue;
      addVolume(book, name: name, box: true);
      if (openSeries.contains(name)) {
        for (final member in members) {
          addVolume(member, name: name);
        }
      }
    }
    rowKeys.removeWhere((index, _) => index >= rows.length);
    return SliverFixedExtentList.builder(
      itemExtent: height + 24,
      itemCount: rows.length,
      itemBuilder: (context, index) => Stack(
        key: rowKeys.putIfAbsent(index, GlobalKey.new),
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
                  if (volume.box)
                    Padding(
                      key: ValueKey(('series', volume.series)),
                      padding: const EdgeInsets.only(right: 2),
                      child: _SeriesBox(
                        name: volume.series!,
                        books: series[volume.series]!,
                        web: widget.web,
                        width: volume.width,
                        height: volume.height,
                        expanded: openSeries.contains(volume.series),
                        onPressed: () => setState(() {
                          if (!openSeries.remove(volume.series)) {
                            openSeries.add(volume.series!);
                          }
                        }),
                      ),
                    )
                  else
                    _ShelfVolume(
                      key: ValueKey(volume.comic.path),
                      volume: volume,
                      web: widget.web,
                      onOpen: widget.onOpen,
                      onDragStart: (point) => startDrag(volume.comic, point),
                      onDragUpdate: (point) => updateDrag(volume.comic, point),
                      onDragEnd: ({bool cancelled = false}) =>
                          endDrag(volume.comic, cancelled: cancelled),
                      updated:
                          library.updates[volume.comic.path]?['changed'] ==
                          true,
                    ),
              ],
            ),
          ),
          IgnorePointer(
            child: ValueListenableBuilder(
              valueListenable: indicator,
              builder: (_, drop, _) {
                if (drop?.row != index) return const SizedBox.shrink();
                var x = 0.0;
                for (final item in rows[index].take(drop!.gap)) {
                  x += item.extent;
                }
                return Align(
                  alignment: Alignment.topLeft,
                  child: Padding(
                    padding: EdgeInsets.only(
                      left: (x - 1).clamp(0, math.max(0, width - 3)),
                      top: 14,
                    ),
                    child: Container(
                      width: 3,
                      height: height - 10,
                      decoration: BoxDecoration(
                        color: colors.primary,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                );
              },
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
    this.series,
    this.box = false,
  });

  final Comic comic;
  final double width, height, tilt;
  final bool featured, box;
  final String? series;
  double get extent => width + 2 + tilt.abs() * height;
}

class _ShelfVolume extends StatefulWidget {
  const _ShelfVolume({
    super.key,
    required this.volume,
    required this.web,
    required this.onOpen,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
    required this.updated,
  });

  final _StandingBook volume;
  final bool web, updated;
  final ValueChanged<Comic> onOpen;
  final ValueChanged<Offset?> onDragStart;
  final ValueChanged<Offset> onDragUpdate;
  final void Function({bool cancelled}) onDragEnd;

  @override
  State<_ShelfVolume> createState() => _ShelfVolumeState();
}

class _ShelfVolumeState extends State<_ShelfVolume>
    with AutomaticKeepAliveClientMixin {
  Offset? pointer;
  bool active = false;

  @override
  bool get wantKeepAlive => active;

  void setDragging(bool value) {
    active = value;
    updateKeepAlive();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final volume = widget.volume;
    final book = volume.comic;
    final binding = _Spine(
      volume: volume,
      web: widget.web,
      updated: widget.updated,
    );
    return SizedBox(
      width: volume.extent,
      height: volume.height,
      child: Align(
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
              web: widget.web,
              cover: binding,
              onOpen: widget.onOpen,
              builder: (cover, open) => Listener(
                onPointerDown: (event) => pointer = event.position,
                onPointerCancel: (_) {
                  if (!active) return;
                  widget.onDragEnd(cancelled: true);
                  setDragging(false);
                },
                child: LongPressDraggable<Comic>(
                  data: book,
                  maxSimultaneousDrags: 1,
                  onDragStarted: () {
                    setDragging(true);
                    widget.onDragStart(pointer);
                  },
                  onDragUpdate: (details) =>
                      widget.onDragUpdate(details.globalPosition),
                  onDragEnd: (_) {
                    if (!mounted || !active) return;
                    widget.onDragEnd();
                    setDragging(false);
                  },
                  feedback: SizedBox(
                    width: volume.width,
                    height: volume.height,
                    child: RepaintBoundary(child: binding),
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
    );
  }
}

class _SeriesBox extends StatelessWidget {
  const _SeriesBox({
    required this.name,
    required this.books,
    required this.web,
    required this.width,
    required this.height,
    required this.expanded,
    required this.onPressed,
  });

  final String name;
  final List<Comic> books;
  final bool web, expanded;
  final double width, height;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final border = BorderRadius.circular(6);
    final foreground = expanded ? scheme.onPrimaryContainer : scheme.onSurface;
    final label = Theme.of(
      context,
    ).textTheme.labelSmall?.copyWith(color: foreground);
    final caption = translate(
      '{series} · {count} 本',
      Localizations.localeOf(context),
      arguments: {'series': name, 'count': books.length},
    );
    return Semantics(
      expanded: expanded,
      child: Tooltip(
        message: caption,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onPressed,
            borderRadius: border,
            child: AnimatedContainer(
              duration: RoomMotion.duration(context, RoomMotion.feedback),
              curve: RoomMotion.ease,
              width: width,
              height: height,
              padding: const EdgeInsets.fromLTRB(5, 6, 5, 5),
              decoration: BoxDecoration(
                color: expanded
                    ? scheme.primaryContainer
                    : scheme.surfaceContainerHighest,
                borderRadius: border,
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Column(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final book in books.take(3))
                            Expanded(
                              child: ComicImage(
                                book.cover,
                                web: web,
                                cacheWidth: 96,
                                animate: false,
                                fallback: ColoredBox(
                                  color: scheme.surfaceContainer,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: label,
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: LocalizedText(
                          '{count} 本漫画',
                          arguments: {'count': books.length},
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: label,
                        ),
                      ),
                      Icon(
                        expanded ? Icons.expand_less : Icons.expand_more,
                        size: 15,
                        color: foreground,
                      ),
                    ],
                  ),
                ],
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

  /// Rich archival hardcover cloth-binding palettes keyed deterministically
  /// per comic so the 3D spine shelf looks like a curated Japanese bookstore.
  static (Color base, Color band, Color ink) _clothPalette(Comic book) {
    const swatches = [
      (Color(0xff233A4D), Color(0xffD9B06C), Color(0xffFAF6EE)), // Indigo & Gold
      (Color(0xff6B2E29), Color(0xffE7C389), Color(0xffFDF7F0)), // Crimson Cloth
      (Color(0xff2B473D), Color(0xffC8D6B9), Color(0xffF5F8F2)), // Forest Linen
      (Color(0xff3C3449), Color(0xffDFC29B), Color(0xffFAF6F0)), // Plum Hardcover
      (Color(0xff8C5835), Color(0xffF0D5A8), Color(0xffFFFBF5)), // Terracotta
      (Color(0xffEDE6D8), Color(0xffB94A3E), Color(0xff231F1B)), // Ivory Tankobon
      (Color(0xff1F262E), Color(0xffE0785B), Color(0xffF6F4EF)), // Charcoal Ink
      (Color(0xff3B5566), Color(0xffE8CFA0), Color(0xffF8F5EE)), // Slate Blue
    ];
    final hash = book.path.codeUnits.fold<int>(
      book.title.length * 31,
      (h, c) => (h * 37 + c) & 0x7fffffff,
    );
    return swatches[hash % swatches.length];
  }

  @override
  Widget build(BuildContext context) {
    final book = volume.comic;
    final title = book.title;
    final eastAsian = RegExp(r'[　-鿿]').hasMatch(title);
    final binding = BorderRadius.circular(volume.featured ? 4 : 5);
    final (cloth, foil, ink) = _clothPalette(book);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: binding,
        boxShadow: const [
          BoxShadow(
            color: Color(0x42141a1d),
            blurRadius: 5,
            offset: Offset(2, 2.5),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: binding,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: cloth),
            Opacity(
              opacity: volume.featured ? 1.0 : .34,
              child: ComicImage(
                book.cover,
                web: web,
                fit: BoxFit.cover,
                cacheWidth:
                    volume.featured ||
                        MediaQuery.devicePixelRatioOf(context) >= 2
                    ? 192
                    : 128,
                animate: false,
                fallback: volume.featured
                    ? _ArchivalCoverFallback(
                        title: title,
                        cloth: cloth,
                        foil: foil,
                        ink: ink,
                      )
                    : ColoredBox(color: cloth),
              ),
            ),
            // Realistic cylindrical spine ridge lighting & binding crease
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Color(0x660b0f13),
                    Color(0x36ffffff),
                    Color(0x0010171c),
                    Color(0x280b0f13),
                    Color(0x6e080b0e),
                  ],
                  stops: [0, .14, .34, .82, 1],
                ),
              ),
            ),
            if (!volume.featured) ...[
              // Top & bottom archival gilded spine bands
              Positioned(
                top: 9,
                left: 0,
                right: 0,
                height: 2,
                child: ColoredBox(color: foil.withValues(alpha: .72)),
              ),
              Positioned(
                bottom: 9,
                left: 0,
                right: 0,
                height: 2,
                child: ColoredBox(color: foil.withValues(alpha: .72)),
              ),
              // Subtle cover thumbnail stamp at top of spine
              Positioned(
                top: 15,
                left: 5,
                right: 5,
                height: 22,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2.5),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: foil.withValues(alpha: .48),
                        width: .6,
                      ),
                    ),
                    child: ComicImage(
                      book.cover,
                      web: web,
                      fit: BoxFit.cover,
                      cacheWidth: 96,
                      animate: false,
                      fallback: ColoredBox(color: foil.withValues(alpha: .22)),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                top: 42,
                bottom: 14,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: RotatedBox(
                        quarterTurns: eastAsian ? 0 : 1,
                        child: Text(
                          eastAsian
                              ? title.characters.take(8).join('\n')
                              : title,
                          maxLines: eastAsian ? 8 : 1,
                          textAlign: TextAlign.center,
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                            color: ink,
                            fontSize: 11,
                            fontFamily: 'ArchiveSerif',
                            fontWeight: FontWeight.w700,
                            height: 1.08,
                            shadows: [
                              Shadow(
                                color: Colors.black.withValues(
                                  alpha: ink.computeLuminance() > .5 ? .45 : 0,
                                ),
                                blurRadius: 3,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
            if (updated)
              PositionedDirectional(
                top: 0,
                end: 5,
                child: Container(
                  width: 5,
                  height: 14,
                  decoration: const BoxDecoration(
                    color: Color(0xffE5483F),
                    borderRadius: BorderRadius.vertical(
                      bottom: Radius.circular(2),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ArchivalCoverFallback extends StatelessWidget {
  const _ArchivalCoverFallback({
    required this.title,
    required this.cloth,
    required this.foil,
    required this.ink,
  });

  final String title;
  final Color cloth, foil, ink;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: cloth,
    child: Padding(
      padding: const EdgeInsets.all(7),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(2.5),
          border: Border.all(color: foil.withValues(alpha: .58), width: .85),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                width: 18,
                height: 1.5,
                color: foil.withValues(alpha: .72),
              ),
              Text(
                title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: ink,
                  fontFamily: 'ArchiveSerif',
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  height: 1.22,
                ),
              ),
              Container(
                width: 12,
                height: 1.5,
                color: foil.withValues(alpha: .52),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ShelfLight extends CustomPainter {
  const _ShelfLight(this.dark, this.highContrast, this.outline);

  final bool dark, highContrast;
  final Color outline;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height - 24;
    final surface = Rect.fromLTWH(0, y - 5, size.width, 15);
    final paint = Paint();
    if (!highContrast) {
      final glow = Rect.fromLTWH(0, 0, size.width, y);
      canvas.drawRect(
        glow,
        paint
          ..shader = RadialGradient(
            center: const Alignment(-.50, -.75),
            radius: 1.0,
            colors: [
              dark ? const Color(0x18F0C896) : const Color(0x20D6B894),
              Colors.transparent,
            ],
          ).createShader(glow),
      );
      // Soft contact shadow directly under the oak/walnut shelf ledge
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          surface.shift(const Offset(0, 6)),
          const Radius.circular(4),
        ),
        paint
          ..shader = null
          ..color = dark ? const Color(0x900A0908) : const Color(0x363A2E23)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
      );
      paint.maskFilter = null;
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(surface, const Radius.circular(3.5)),
      paint
        ..color = outline
        ..shader = highContrast
            ? null
            : LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0, .28, .36, 1],
                colors: dark
                    ? const [
                        Color(0xff3B332D),
                        Color(0xff4A4038),
                        Color(0xff2B2420),
                        Color(0xff1C1815),
                      ]
                    : const [
                        Color(0xffECE3D5),
                        Color(0xffF6EFE4),
                        Color(0xffD4C3AC),
                        Color(0xffB9A388),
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
