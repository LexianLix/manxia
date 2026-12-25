import 'localized_text.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:sensors_plus/sensors_plus.dart';
import '../data/comic.dart';
import '../data/library.dart';
import '../data/offline_library.dart';
import 'book_object.dart';
import 'collection_motion.dart';
import 'content_handoff.dart';
import 'materials.dart';
import 'room_motion.dart';
import 'room_backdrop.dart';
import 'shelf_orbit.dart';

class LivingShelf extends StatefulWidget {
  const LivingShelf({
    super.key,
    required this.books,
    required this.library,
    required this.web,
    required this.onOpen,
    this.onFocus,
    this.onBookOrigin,
    this.onAmbientColor,
    this.onContinue,
    this.onDetails,
    this.onManage,
    this.showOpenAction = true,
    this.showCollectionAction = true,
    this.compactOrbit = false,
    this.fullStage = false,
  });
  final List<Comic> books;
  final Library library;
  final bool web;
  final ValueChanged<Comic> onOpen;
  final ValueChanged<Comic>? onFocus;
  final void Function(Comic, Rect)? onBookOrigin;
  final ValueChanged<Color>? onAmbientColor;
  final ValueChanged<Comic>? onContinue, onDetails, onManage;
  final bool showOpenAction, showCollectionAction, compactOrbit, fullStage;
  @override
  State<LivingShelf> createState() => _LivingShelfState();
}

class _LivingShelfState extends State<LivingShelf>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final position = AnimationController.unbounded(
    vsync: this,
    value: widget.fullStage ? 0 : widget.books.length * 1000.0,
  )..addListener(_detent);
  final pointer = ValueNotifier(Offset.zero);
  final bookKeys = <int, GlobalKey>{};
  late final entrance = AnimationController(
    vsync: this,
    duration: RoomMotion.arrival,
  );
  late final AnimationController parallax =
      AnimationController(vsync: this, duration: RoomMotion.feedback)
        ..addListener(() {
          pointer.value = Offset.lerp(
            pointerFrom,
            pointerTo,
            RoomMotion.ease.transform(parallax.value),
          )!;
        });
  Offset pointerFrom = Offset.zero, pointerTo = Offset.zero;
  double? intendedPosition;
  bool entered = false;
  Color ambient = const Color(0xffa9acb4);
  StreamSubscription<AccelerometerEvent>? tilt;
  double dragExtent = 130;
  Duration lastHaptic = Duration.zero;
  Comic? actionBook;
  int last = -1;
  int index(int i) => widget.fullStage
      ? i.clamp(0, widget.books.length - 1)
      : ((i % widget.books.length) + widget.books.length) % widget.books.length;
  int get selected => index(position.value.round());
  bool get animate =>
      widget.library.motion && !MediaQuery.disableAnimationsOf(context);
  bool sensorEnabled = false, foreground = true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void syncTilt() {
    final enabled =
        !kIsWeb &&
        foreground &&
        animate &&
        TickerMode.valuesOf(context).enabled &&
        widget.library.option<bool>('tilt', false);
    if (enabled == sensorEnabled) return;
    sensorEnabled = enabled;
    tilt?.cancel();
    tilt = null;
    if (enabled) {
      tilt = accelerometerEventStream(samplingPeriod: SensorInterval.uiInterval)
          .listen((e) {
            if (mounted && sensorEnabled) {
              aim(Offset((e.x / 6).clamp(-1, 1), (e.y / 6).clamp(-1, 1)));
            }
          }, onError: (_) {});
    } else {
      aim(Offset.zero);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (mounted) {
      syncTilt();
      if (!foreground) stopTravel();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    syncTilt();
    if (!TickerMode.valuesOf(context).enabled) stopTravel();
    if (!entered) {
      entered = true;
      if (animate) {
        entrance.forward();
      } else {
        entrance.value = 1;
      }
    } else if (!animate) {
      entrance.value = 1;
      position.stop();
      position.value = intendedPosition ?? position.value.roundToDouble();
      parallax.stop();
      pointer.value = Offset.zero;
    }
  }

  @override
  void didUpdateWidget(LivingShelf old) {
    super.didUpdateWidget(old);
    syncTilt();
    if (!sensorEnabled &&
        !widget.library.option<bool>('parallax', true) &&
        pointerTo != Offset.zero) {
      aim(Offset.zero);
    }
    if (old.fullStage != widget.fullStage ||
        !listEquals(
          old.books.map((c) => c.path).toList(),
          widget.books.map((c) => c.path).toList(),
        )) {
      final oldIndex = old.fullStage
          ? position.value.round().clamp(0, old.books.length - 1)
          : ((position.value.round() % old.books.length) + old.books.length) %
                old.books.length;
      final path = old.books[oldIndex].path;
      final found = widget.books.indexWhere((c) => c.path == path);
      position.stop();
      intendedPosition = null;
      actionBook = null;
      bookKeys.clear();
      position.value =
          (widget.fullStage ? 0 : widget.books.length * 1000) +
          (found < 0 ? 0 : found).toDouble();
    }
  }

  void aim(Offset target) {
    if (!mounted) return;
    if (!animate) {
      pointer.value = Offset.zero;
      return;
    }
    pointerFrom = pointer.value;
    pointerTo = target;
    parallax.forward(from: 0);
  }

  Rect? bookBounds() {
    final object = bookKeys[selected]?.currentContext?.findRenderObject();
    return object is RenderBox && object.hasSize
        ? MatrixUtils.transformRect(
            object.getTransformTo(null),
            Offset.zero & object.size,
          )
        : null;
  }

  void openBook(Comic comic, {ValueChanged<Comic>? action}) {
    position.stop();
    parallax.stop();
    intendedPosition = null;
    final bounds = bookBounds();
    if (bounds != null) widget.onBookOrigin?.call(comic, bounds);
    (action ?? widget.onOpen)(comic);
  }

  void _detent() {
    final current = position.value.round();
    if (current != last) {
      last = current;
      if (mounted) setState(() {});
      final focused = widget.books[selected];
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.books[selected].path == focused.path) {
          widget.onFocus?.call(focused);
        }
      });
      final now = WidgetsBinding.instance.currentSystemFrameTimeStamp;
      if (widget.library.option<bool>('haptics', true) &&
          now - lastHaptic > const Duration(milliseconds: 70)) {
        lastHaptic = now;
        HapticFeedback.selectionClick();
      }
    }
  }

  void step(int delta) {
    if (widget.books.length < 2) return;
    snap(
      (position.isAnimating
              ? intendedPosition ?? position.value.roundToDouble()
              : position.value.roundToDouble()) +
          delta,
    );
  }

  void snap(double target, {double? velocity}) {
    if (widget.fullStage) target = index(target.round()).toDouble();
    final carried =
        velocity ?? (position.isAnimating ? position.velocity : 0.0);
    position.stop();
    intendedPosition = target;
    if (!animate) {
      position.value = target;
      return;
    }
    position.animateWith(
      SpringSimulation(
        RoomMotion.settle,
        position.value,
        target,
        carried.clamp(-18, 18),
      ),
    );
  }

  void stopTravel() {
    if (!position.isAnimating) return;
    position.stop();
    intendedPosition = null;
    position.value = widget.fullStage
        ? selected.toDouble()
        : position.value.roundToDouble();
  }

  void release(double velocity) {
    if (!animate) {
      snap(position.value.roundToDouble());
      return;
    }
    if (widget.fullStage) {
      final speed = velocity.clamp(-18.0, 18.0);
      snap((position.value + speed * .24).roundToDouble(), velocity: speed);
      return;
    }
    final glide = ShelfGlideSimulation(position.value, velocity);
    intendedPosition = glide.target;
    position.animateWith(glide);
  }

  Widget orbit(BuildContext context) => SizedBox(
    key: const ValueKey('shelf-orbit'),
    height: switch (MediaQuery.sizeOf(context)) {
      Size(width: >= 1000) => 310,
      Size(:final height) when widget.fullStage => (height - 444).clamp(
        190.0,
        400.0,
      ),
      Size(:final height) when widget.compactOrbit => (height - 560).clamp(
        158.0,
        240.0,
      ),
      Size(:final height) => (height - 530).clamp(184.0, 286.0),
    },
    child: LayoutBuilder(
      builder: (context, box) {
        final count = widget.books.length;
        final downloadedPaths = {
          if (widget.fullStage)
            for (final entry
                in OfflineLibrary.instance?.entries ??
                    const <Map<String, dynamic>>[])
              if (entry['status'] == 'complete') entry['comic']['path'],
        };
        final period = math.min(9, count);
        final density = switch (widget.library.option<String>(
          'shelfDensity',
          'balanced',
        )) {
          'compact' => .9,
          'airy' => 1.1,
          _ => 1.0,
        };
        final radius =
            math.min(box.maxWidth * (count == 2 ? .25 : .40), 310.0) * density;
        final bookWidth = math.min(
          widget.fullStage
              ? (box.maxWidth * .55).clamp(142.0, 245.0)
              : (box.maxWidth * .44).clamp(140.0, 190.0),
          (box.maxHeight - 24) / 1.5,
        );
        final bookHeight = bookWidth * 1.5;
        dragExtent = widget.fullStage
            ? bookWidth * .63
            : (radius * 2 * math.pi / period).clamp(90.0, 200.0);
        return MouseRegion(
          onHover: (e) {
            if (widget.library.option<bool>('parallax', true)) {
              aim(
                Offset(
                  (e.localPosition.dx / box.maxWidth - .5) * 2,
                  (e.localPosition.dy / box.maxHeight - .5) * 2,
                ),
              );
            }
          },
          onExit: (_) => aim(Offset.zero),
          child: Listener(
            onPointerDown: (_) {
              position.stop();
              intendedPosition = null;
              if (actionBook != null) setState(() => actionBook = null);
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (_) {},
              onHorizontalDragUpdate: (d) {
                if (count < 2) return;
                final next = position.value - d.delta.dx / dragExtent;
                position.value = widget.fullStage
                    ? next.clamp(-.18, count - .82)
                    : next;
              },
              onHorizontalDragEnd: (d) {
                if (count > 1) release(-(d.primaryVelocity ?? 0) / dragExtent);
              },
              onHorizontalDragCancel: () =>
                  snap(position.value.roundToDouble()),
              child: AnimatedBuilder(
                animation: Listenable.merge([position, pointer, entrance]),
                builder: (context, _) {
                  final center = widget.fullStage
                      ? selected
                      : position.value.round();
                  final slots = widget.fullStage
                      ? [
                          for (
                            var i = math.max(0, center - 4);
                            i <= math.min(count - 1, center + 4);
                            i++
                          )
                            i,
                        ]
                      : List.generate(
                          math.min(7, count),
                          (i) => center + i - math.min(7, count) ~/ 2,
                        );
                  final poses = {
                    for (final slot in slots)
                      slot: widget.fullStage
                          ? ShelfOrbitPose.flow(slot - position.value)
                          : ShelfOrbitPose(slot - position.value, period),
                  };
                  slots.sort(
                    (a, b) => poses[a]!.depth.compareTo(poses[b]!.depth),
                  );
                  final arrival = animate
                      ? RoomMotion.ease.transform(entrance.value)
                      : 1.0;
                  return Stack(
                    clipBehavior: Clip.hardEdge,
                    children: [
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: RadialGradient(
                              center: const Alignment(0, .35),
                              radius: .8,
                              colors: [
                                (widget.library.option<bool>('coverColor', true)
                                        ? ambient
                                        : Theme.of(context).colorScheme.primary)
                                    .withValues(
                                      alpha:
                                          widget.library.option<String>(
                                                'quality',
                                                'high',
                                              ) ==
                                              'low'
                                          ? .025
                                          : .065,
                                    ),
                                Colors.transparent,
                              ],
                            ),
                          ),
                        ),
                      ),
                      for (final slot in slots)
                        Builder(
                          key: ValueKey(
                            'orbit-${widget.books[index(slot)].path}',
                          ),
                          builder: (context) {
                            final pose = poses[slot]!;
                            final real = index(slot);
                            final item = widget.books[real];
                            final focused = slot == center;
                            final record = widget.fullStage && focused
                                ? widget.library.shelfRecord(item)
                                : null;
                            final hasUpdates =
                                widget.fullStage &&
                                widget.library.updates[item.path]?['changed'] ==
                                    true;
                            final downloaded = downloadedPaths.contains(
                              item.path,
                            );
                            final chapterProgress =
                                record != null && record.total > 0
                                ? (record.page + 1) / record.total
                                : null;
                            final locale = Localizations.localeOf(context);
                            final badges = [
                              if (hasUpdates) translate('有更新', locale),
                              if (downloaded) translate('已下载', locale),
                            ];
                            return Positioned(
                              left:
                                  box.maxWidth / 2 -
                                  bookWidth / 2 +
                                  (widget.fullStage
                                          ? bookWidth * .66
                                          : radius) *
                                      pose.horizontal +
                                  pointer.value.dx * 3,
                              top:
                                  (widget.fullStage
                                      ? (box.maxHeight - bookHeight) / 2
                                      : 12) +
                                  pose.vertical +
                                  pointer.value.dy * 2 +
                                  (1 - arrival) * 10,
                              width: bookWidth,
                              height: bookHeight,
                              child: IgnorePointer(
                                ignoring: pose.opacity < .3,
                                child: Opacity(
                                  opacity: pose.opacity * arrival,
                                  child: Transform(
                                    alignment: Alignment.center,
                                    transform: Matrix4.identity()
                                      ..setEntry(3, 2, .001)
                                      ..scaleByDouble(
                                        pose.scale,
                                        pose.scale,
                                        1,
                                        1,
                                      )
                                      ..rotateY(
                                        pose.yaw + pointer.value.dx * .025,
                                      ),
                                    child: Semantics(
                                      button: true,
                                      value: badges.isEmpty
                                          ? null
                                          : badges.join(' · '),
                                      label: focused
                                          ? '查看${item.title}'
                                          : '选择${item.title}',
                                      child: Tooltip(
                                        message: item.title,
                                        child: GestureDetector(
                                          onLongPress: widget.fullStage
                                              ? () {
                                                  if (!focused) {
                                                    snap(slot.toDouble());
                                                  }
                                                  setState(
                                                    () => actionBook = item,
                                                  );
                                                }
                                              : widget.onManage == null
                                              ? null
                                              : () => widget.onManage!(item),
                                          onTap: () {
                                            if (focused) {
                                              openBook(item);
                                            } else {
                                              snap(slot.toDouble());
                                            }
                                          },
                                          child: MouseRegion(
                                            cursor: SystemMouseCursors.click,
                                            child: RepaintBoundary(
                                              child: BookFlight(
                                                enabled:
                                                    focused &&
                                                    widget.library.motion,
                                                child: BookObject(
                                                  item,
                                                  key: bookKeys.putIfAbsent(
                                                    real,
                                                    GlobalKey.new,
                                                  ),
                                                  web: widget.web,
                                                  number: real + 1,
                                                  exposure: 1,
                                                  flattening: widget.fullStage
                                                      ? .60
                                                      : .24,
                                                  light: 0,
                                                  readProgress: chapterProgress,
                                                  hasUpdates: hasUpdates,
                                                  downloaded: downloaded,
                                                  bookmark:
                                                      widget.library.record(
                                                        item,
                                                      ) !=
                                                      null,
                                                  onColor:
                                                      focused &&
                                                          widget.library
                                                              .option<bool>(
                                                                'coverColor',
                                                                true,
                                                              )
                                                      ? (color) {
                                                          if (mounted &&
                                                              ambient !=
                                                                  color) {
                                                            setState(
                                                              () => ambient =
                                                                  color,
                                                            );
                                                            widget
                                                                .onAmbientColor
                                                                ?.call(color);
                                                          }
                                                        }
                                                      : null,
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
                          },
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    ),
  );

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    tilt?.cancel();
    position.dispose();
    pointer.dispose();
    entrance.dispose();
    parallax.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final comic = widget.books[selected];
    final record = widget.fullStage
        ? widget.library.shelfRecord(comic)
        : widget.library.record(comic);
    final updated = widget.library.updates[comic.path]?['changed'] == true;
    final latest =
        widget.library.updates[comic.path]?['latest'] as String? ??
        comic.latest;
    final muted = Theme.of(
      context,
    ).colorScheme.onSurface.withValues(alpha: .63);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (widget.fullStage && OfflineLibrary.instance != null)
          ListenableBuilder(
            listenable: OfflineLibrary.instance!,
            builder: (context, _) => orbit(context),
          )
        else
          orbit(context),
        LayoutBuilder(
          builder: (context, box) {
            final title = AnimatedSwitcher(
              duration: animate ? RoomMotion.feedback : Duration.zero,
              transitionBuilder: (child, a) => FadeTransition(
                opacity: a.drive(CurveTween(curve: const Interval(.5, 1))),
                child: SlideTransition(
                  position: Tween(
                    begin: const Offset(0, .16),
                    end: Offset.zero,
                  ).animate(CurvedAnimation(parent: a, curve: RoomMotion.ease)),
                  child: child,
                ),
              ),
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.center,
                children: [...previous, ?current],
              ),
              child: Column(
                key: ValueKey(comic.path),
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  LocalizedText(
                    comic.title,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      fontFamily: widget.fullStage ? 'ArchiveSerif' : null,
                    ),
                  ),
                  const SizedBox(height: 8),
                  LocalizedText(
                    widget.library.updates[comic.path]?['changed'] == true
                        ? '有更新 · {chapter}'
                        : record == null
                        ? (comic.latest.isNotEmpty ? comic.latest : '拖动书架，挑选故事')
                        : record.total > 0
                        ? '{chapter} · 第 {page} / {total} 页'
                        : record.chapterTitle,
                    arguments: {
                      'chapter': updated
                          ? latest
                          : (record?.chapterTitle ?? ''),
                      'page': (record?.page ?? 0) + 1,
                      'total': record?.total ?? 0,
                    },
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                ],
              ),
            );
            final navigation = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: '上一本',
                  onPressed: () => step(-1),
                  icon: const Icon(Icons.chevron_left, size: 21),
                ),
                LocalizedText(
                  '${(selected + 1).toString().padLeft(2, '0')} / ${widget.books.length.toString().padLeft(2, '0')}',
                  style: TextStyle(fontSize: 11, color: muted),
                ),
                IconButton(
                  tooltip: '下一本',
                  onPressed: () => step(1),
                  icon: const Icon(Icons.chevron_right, size: 21),
                ),
              ],
            );
            return Column(
              children: [
                if (widget.fullStage)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 380),
                    child: MilkGlass(
                      high: false,
                      radius: 18,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 14,
                      ),
                      child: SizedBox(width: double.infinity, child: title),
                    ),
                  )
                else
                  title,
                const SizedBox(height: 6),
                if (widget.fullStage)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 380),
                    child: ContentHandoff(child: _stageControls(context)),
                  )
                else if (!widget.fullStage)
                  navigation,
              ],
            );
          },
        ),
        if (widget.showOpenAction || widget.showCollectionAction) ...[
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (widget.showOpenAction)
                Flexible(
                  child: FilledButton.icon(
                    key: const ValueKey('shelf-read'),
                    onPressed: () {
                      if (record != null && widget.onContinue != null) {
                        openBook(comic, action: widget.onContinue);
                      } else {
                        openBook(comic);
                      }
                    },
                    icon: const Icon(Icons.menu_book_outlined, size: 17),
                    label: LocalizedText(
                      record != null && widget.onContinue != null
                          ? '继续阅读'
                          : '翻开这本漫画',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ),
              if (widget.showOpenAction && widget.showCollectionAction)
                const SizedBox(width: 12),
              if (widget.showCollectionAction)
                MilkGlass(
                  radius: 8,
                  high:
                      widget.library.option<String>('quality', 'high') ==
                      'high',
                  child: IconButton(
                    tooltip: widget.library.contains(comic) ? '移出收藏' : '加入收藏',
                    onPressed: () => collectWithMotion(
                      context,
                      comic,
                      widget.library,
                      widget.web,
                      origin: bookBounds(),
                    ),
                    icon: AnimatedSwitcher(
                      duration: RoomMotion.duration(
                        context,
                        RoomMotion.feedback,
                      ),
                      transitionBuilder: (child, a) => ScaleTransition(
                        scale: CurvedAnimation(
                          parent: a,
                          curve: Curves.easeOutBack,
                        ),
                        child: child,
                      ),
                      child: Icon(
                        widget.library.contains(comic)
                            ? Icons.bookmark
                            : Icons.bookmark_border,
                        key: ValueKey(widget.library.contains(comic)),
                        size: 20,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _stageControls(BuildContext context) {
    final comic = actionBook;
    if (comic != null) {
      final locale = Localizations.localeOf(context);
      void run(VoidCallback action) {
        setState(() => actionBook = null);
        action();
      }

      final resume = widget.onContinue;
      final manage = widget.onManage;
      return MilkGlass(
        key: const ValueKey('cover-actions'),
        radius: 24,
        role: GlassRole.floating,
        high: widget.library.option<String>('quality', 'high') == 'high',
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                setState(() => actionBook = null),
          },
          child: Focus(
            autofocus: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (resume != null && widget.library.shelfRecord(comic) != null)
                  IconButton(
                    tooltip: translate('继续阅读', locale),
                    icon: const Icon(Icons.play_arrow),
                    onPressed: () => run(() => openBook(comic, action: resume)),
                  ),
                IconButton(
                  tooltip: translate('漫画详情', locale),
                  icon: const Icon(Icons.info_outline),
                  onPressed: () =>
                      run(() => openBook(comic, action: widget.onDetails)),
                ),
                if (manage != null)
                  IconButton(
                    tooltip: translate('分组、标签与系列', locale),
                    icon: const Icon(Icons.folder_outlined),
                    onPressed: () => run(() => manage(comic)),
                  ),
                IconButton(
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => actionBook = null),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (widget.books.length < 2) return const SizedBox(height: 48);
    return Slider(
      key: const ValueKey('library-slider'),
      value: selected.toDouble(),
      max: widget.books.length - 1,
      divisions: widget.books.length - 1,
      label: '${selected + 1} / ${widget.books.length}',
      onChanged: (value) {
        position.stop();
        position.value = value.roundToDouble();
      },
    );
  }
}

/// The cover travels in the Hero layer; this layer reveals the reading room.
/// A single reversible progress value also supports an early back action.
class OpenBookTransition extends StatefulWidget {
  const OpenBookTransition({
    super.key,
    required this.animation,
    required this.comic,
    required this.web,
    required this.child,
    this.origin,
    this.library,
    this.secondaryAnimation,
  });
  final Animation<double> animation;
  final Comic comic;
  final bool web;
  final Widget child;
  final Rect? origin;
  final Library? library;
  final Animation<double>? secondaryAnimation;

  @override
  State<OpenBookTransition> createState() => _OpenBookTransitionState();
}

class _OpenBookTransitionState extends State<OpenBookTransition> {
  Widget? backdrop;
  Object? appearance;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    backdrop = null;
  }

  @override
  void didUpdateWidget(OpenBookTransition old) {
    super.didUpdateWidget(old);
    if (old.library != widget.library) backdrop = null;
  }

  @override
  Widget build(BuildContext context) {
    final options = widget.library?.options['appearance'];
    if (backdrop == null || !identical(appearance, options)) {
      appearance = options;
      backdrop = RepaintBoundary(
        child: widget.library == null
            ? ColoredBox(color: Theme.of(context).colorScheme.surface)
            : RoomBackdrop(
                library: widget.library!,
                child: const SizedBox.expand(),
              ),
      );
    }
    return AnimatedBuilder(
      animation: Listenable.merge([
        widget.animation,
        ?widget.secondaryAnimation,
      ]),
      child: widget.child,
      builder: (context, child) {
        final t = const Interval(
          .24,
          .84,
          curve: RoomMotion.ease,
        ).transform(widget.animation.value);
        final background = const Interval(
          0,
          .24,
          curve: RoomMotion.ease,
        ).transform(widget.animation.value);
        final secondary = widget.secondaryAnimation;
        final coverage = secondary == null
            ? 1.0
            : MediaQuery.disableAnimationsOf(context)
            ? (secondary.status == AnimationStatus.forward ||
                      secondary.status == AnimationStatus.completed
                  ? 0.0
                  : 1.0)
            : RoomMotion.routeCovered(secondary.value);
        return IgnorePointer(
          ignoring: widget.animation.value < .12,
          child: ExcludeSemantics(
            excluding: widget.animation.value < .12 || coverage < .001,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Opacity(opacity: background, child: backdrop),
                Transform.scale(
                  scale: (.965 + .035 * t) * (.96 + .04 * coverage),
                  alignment: Alignment.center,
                  child: Opacity(opacity: t * coverage, child: child),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
