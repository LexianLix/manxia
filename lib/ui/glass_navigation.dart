import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'localized_text.dart';
import 'materials.dart';
import 'room_motion.dart';
import 'content_handoff.dart';
import 'destination_icon.dart';

class RoomDestination {
  const RoomDestination(this.id, this.label, this.icon, this.activeIcon);
  final int id;
  final String label;
  final IconData icon, activeIcon;
}

const roomDestinations = [
  RoomDestination(0, '书房', Icons.auto_stories_outlined, Icons.auto_stories),
  RoomDestination(1, '发现', CupertinoIcons.compass, CupertinoIcons.compass_fill),
  RoomDestination(2, '足迹', CupertinoIcons.clock, CupertinoIcons.clock_fill),
  RoomDestination(
    3,
    '我的',
    CupertinoIcons.person_crop_circle,
    CupertinoIcons.person_crop_circle_fill,
  ),
  RoomDestination(
    4,
    '下载',
    CupertinoIcons.arrow_down_circle,
    CupertinoIcons.arrow_down_circle_fill,
  ),
  RoomDestination(
    5,
    '插件',
    CupertinoIcons.square_grid_2x2,
    CupertinoIcons.square_grid_2x2_fill,
  ),
  RoomDestination(6, '书房', CupertinoIcons.house, CupertinoIcons.house_fill),
  RoomDestination(
    7,
    '统计',
    CupertinoIcons.chart_bar,
    CupertinoIcons.chart_bar_fill,
  ),
];

class FrostedNavigation extends StatefulWidget {
  const FrostedNavigation({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    this.highQuality = true,
    this.haptics = true,
    this.liquid = true,
    this.embedded = false,
    this.motion = true,
    this.anchors = const {},
    this.destinations = const [
      RoomDestination(0, '书架', Icons.auto_stories_outlined, Icons.auto_stories),
      RoomDestination(1, '发现', Icons.explore_outlined, Icons.explore),
      RoomDestination(2, '足迹', Icons.history_outlined, Icons.history),
      RoomDestination(3, '设置', Icons.tune_outlined, Icons.tune),
    ],
  });
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final bool highQuality, haptics, liquid, embedded, motion;
  static const double slotWidth = 57;
  static double heightOf(BuildContext context) =>
      math.max(48, 31 + MediaQuery.textScalerOf(context).scale(10.5) * 1.5);
  final List<RoomDestination> destinations;
  final Map<int, GlobalKey> anchors;
  @override
  State<FrostedNavigation> createState() => _FrostedNavigationState();
}

typedef _Slot = ({double center, double width, double alpha});

class _FrostedNavigationState extends State<FrostedNavigation>
    with TickerProviderStateMixin {
  double get target => (widget.selectedIndex + .5) / widget.destinations.length;
  late final lens = AnimationController.unbounded(vsync: this, value: target);
  late final tail = AnimationController.unbounded(vsync: this, value: target);
  late final contact = AnimationController(
    vsync: this,
    duration: RoomMotion.press,
    reverseDuration: RoomMotion.feedback,
  );
  late final members = AnimationController(
    vsync: this,
    duration: RoomMotion.page,
    value: 1,
  );
  final starts = <int, _Slot>{}, ends = <int, _Slot>{};
  final items = <int, RoomDestination>{};
  double widthFrom = 0, widthTo = 0, innerWidth = 1;
  double barHeight = 48;
  static const iconY = 17.0;
  int? preview;
  bool cancelled = false, reduced = false;
  double get lensWidth =>
      widthFrom +
      (widthTo - widthFrom) * RoomMotion.ease.transform(members.value);
  _Slot slot(int id) {
    final end = ends[id]!, start = starts[id] ?? end;
    final t = RoomMotion.ease.transform(members.value);
    return (
      center: start.center + (end.center - start.center) * t,
      width: start.width + (end.width - start.width) * t,
      alpha: start.alpha + (end.alpha - start.alpha) * t,
    );
  }

  @override
  void initState() {
    super.initState();
    widthFrom = widthTo = 1 / widget.destinations.length;
    for (var i = 0; i < widget.destinations.length; i++) {
      final item = widget.destinations[i];
      items[item.id] = item;
      ends[item.id] = (
        center: (i + .5) / widget.destinations.length,
        width: widthTo,
        alpha: 1,
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    reduced = !widget.motion || MediaQuery.disableAnimationsOf(context);
    if (reduced) {
      members.value = 1;
      contact.value = 0;
      settle(target);
    }
  }

  void spring(
    AnimationController controller,
    double value,
    SpringDescription physics,
  ) {
    final velocity = controller.velocity.clamp(-14.0, 14.0);
    controller.stop();
    if (reduced) {
      controller.value = value;
      return;
    }
    controller.animateWith(
      SpringSimulation(physics, controller.value, value, velocity),
    );
  }

  void settle(double value) {
    spring(lens, value, RoomMotion.settle);
    spring(
      tail,
      value,
      const SpringDescription(mass: 1, stiffness: 160, damping: 23),
    );
  }

  void select(int index) {
    setState(() => preview = null);
    contact.reverse();
    settle((index + .5) / widget.destinations.length);
    if (widget.selectedIndex != index) {
      if (widget.haptics) HapticFeedback.selectionClick();
      widget.onSelected(index);
    }
  }

  void scrub(double x) {
    if (cancelled) return;
    final count = widget.destinations.length;
    final value = ((x - 7) / innerWidth).clamp(.5 / count, 1 - .5 / count);
    lens.stop();
    lens.value = value;
    spring(
      tail,
      value,
      const SpringDescription(mass: 1, stiffness: 160, damping: 23),
    );
    var index = 0;
    for (var i = 1; i < count; i++) {
      if ((slot(widget.destinations[i].id).center - value).abs() <
          (slot(widget.destinations[index].id).center - value).abs()) {
        index = i;
      }
    }
    if (preview != index) {
      setState(() => preview = index);
      if (widget.haptics) HapticFeedback.selectionClick();
    }
  }

  void cancel() {
    cancelled = true;
    setState(() => preview = null);
    contact.reverse();
    settle(target);
  }

  @override
  void didUpdateWidget(FrostedNavigation old) {
    super.didUpdateWidget(old);
    reduced = !widget.motion || MediaQuery.disableAnimationsOf(context);
    if (reduced) {
      members.value = 1;
      contact.value = 0;
      settle(target);
    }
    final changed = !listEquals(
      old.destinations.map((d) => d.id).toList(),
      widget.destinations.map((d) => d.id).toList(),
    );
    if (changed) {
      final snapshot = {for (final id in ends.keys) id: slot(id)};
      widthFrom = lensWidth;
      widthTo = 1 / widget.destinations.length;
      starts.clear();
      ends.clear();
      final currentIds = widget.destinations.map((d) => d.id).toSet();
      for (final id in items.keys.toList()) {
        if (!currentIds.contains(id)) {
          final pose = snapshot[id]!;
          if (pose.alpha < .001) {
            items.remove(id);
            continue;
          }
          starts[id] = pose;
          ends[id] = (center: pose.center, width: pose.width, alpha: 0);
        }
      }
      for (var i = 0; i < widget.destinations.length; i++) {
        final item = widget.destinations[i];
        items[item.id] = item;
        final end = (center: (i + .5) * widthTo, width: widthTo, alpha: 1.0);
        starts[item.id] =
            snapshot[item.id] ??
            (center: end.center, width: widthFrom, alpha: 0);
        ends[item.id] = end;
      }
      // A drag started against the old order cannot commit an unrelated item.
      cancelled = true;
      preview = null;
      contact.reverse();
      if (reduced) {
        members.value = 1;
      } else {
        members.forward(from: 0);
      }
      settle(target);
    } else if (old.selectedIndex != widget.selectedIndex && preview == null) {
      settle(target);
    }
  }

  @override
  void dispose() {
    lens.dispose();
    tail.dispose();
    contact.dispose();
    members.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    return SafeArea(
      top: false,
      bottom: !widget.embedded,
      child: Padding(
        padding: widget.embedded
            ? EdgeInsets.zero
            : const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth:
                  widget.destinations.length * FrostedNavigation.slotWidth + 14,
            ),
            child: LayoutBuilder(
              builder: (context, box) {
                innerWidth = box.maxWidth - 14;
                barHeight = FrostedNavigation.heightOf(context);
                final labels = widget.destinations
                    .map(
                      (item) => translate(
                        item.label,
                        Localizations.localeOf(context),
                      ),
                    )
                    .toList();
                final style = DefaultTextStyle.of(
                  context,
                ).style.copyWith(fontSize: 10.5);
                double measure(String text) {
                  final painter = TextPainter(
                    text: TextSpan(text: text, style: style),
                    textScaler: MediaQuery.textScalerOf(context),
                    textDirection: Directionality.of(context),
                  )..layout();
                  final width = painter.width;
                  painter.dispose();
                  return width;
                }

                final compactLabels = labels.any(
                  (text) => measure(text) > innerWidth / labels.length - 8,
                );
                final labelIndex = preview ?? widget.selectedIndex;
                final activeLabel = labels[labelIndex];
                final labelWidth = (measure(activeLabel) + 16).clamp(
                  64.0,
                  innerWidth,
                );
                return Listener(
                  onPointerDown: (_) => cancelled = false,
                  onPointerCancel: (_) => cancel(),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragStart: (d) {
                      if (!reduced) contact.forward();
                      scrub(d.localPosition.dx);
                    },
                    onHorizontalDragUpdate: (d) => scrub(d.localPosition.dx),
                    onHorizontalDragEnd: (_) {
                      if (!cancelled) select(preview ?? widget.selectedIndex);
                    },
                    onHorizontalDragCancel: cancel,
                    child: SizedBox(
                      height: barHeight,
                      child: Stack(
                        children: [
                          if (!widget.embedded)
                            Positioned.fill(
                              child: RepaintBoundary(
                                child: MilkGlass(
                                  radius: 28,
                                  high: widget.highQuality,
                                  blurSigma: 16,
                                  tintOpacity: dark ? .30 : .18,
                                  shadow: true,
                                  child: const SizedBox.expand(),
                                ),
                              ),
                            ),
                          Positioned.fill(
                            child: AnimatedBuilder(
                              animation: Listenable.merge([
                                lens,
                                tail,
                                contact,
                                members,
                              ]),
                              builder: (_, _) => Stack(
                                children: [
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: CustomPaint(
                                        painter: WaterDropPainter(
                                          head: 7 + lens.value * innerWidth,
                                          tail:
                                              7 +
                                              (widget.liquid && !reduced
                                                      ? tail.value
                                                      : lens.value) *
                                                  innerWidth,
                                          width: math.min(
                                            34,
                                            lensWidth * innerWidth - 8,
                                          ),
                                          centerY: iconY,
                                          press: reduced ? 0 : contact.value,
                                          color: scheme.primary,
                                          dark: dark,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    left: 7 + lens.value * innerWidth - 17,
                                    top: iconY - 17,
                                    height: 34,
                                    width: 34,
                                    child: const IgnorePointer(
                                      child: SizedBox(
                                        key: ValueKey('navigation-lens'),
                                      ),
                                    ),
                                  ),
                                  _refraction(scheme, dark),
                                  // Keep glyphs above the optical layer. Sampling
                                  // them through a moving lens displaced their
                                  // visible pixels despite stable layout anchors.
                                  for (final entry in items.entries)
                                    _member(entry.value, scheme, compactLabels),
                                  if (compactLabels)
                                    Positioned(
                                      left:
                                          7 +
                                          (lens.value * innerWidth -
                                                  labelWidth / 2)
                                              .clamp(
                                                0.0,
                                                innerWidth - labelWidth,
                                              ),
                                      width: labelWidth,
                                      top: 29,
                                      bottom: 0,
                                      child: IgnorePointer(
                                        child: ExcludeSemantics(
                                          child: ContentHandoff(
                                            child: Text(
                                              activeLabel,
                                              key: ValueKey(
                                                widget
                                                    .destinations[labelIndex]
                                                    .id,
                                              ),
                                              maxLines: 1,
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                height: 1.25,
                                                color: scheme.primary,
                                              ),
                                            ),
                                          ),
                                        ),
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
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _refraction(ColorScheme scheme, bool dark) {
    final head = 7 + lens.value * innerWidth;
    final painter = WaterDropPainter(
      head: head,
      tail:
          7 +
          (widget.liquid && !reduced ? tail.value : lens.value) * innerWidth,
      width: math.min(34, lensWidth * innerWidth - 8),
      press: contact.value,
      color: scheme.primary,
      dark: dark,
      centerY: iconY,
    );
    final bounds = painter.contour().getBounds();
    return Positioned.fromRect(
      rect: bounds,
      child: IgnorePointer(
        child: GlassLens(
          enabled: !widget.embedded && widget.highQuality && widget.liquid,
          center: Offset(head, iconY) - bounds.topLeft,
          strength: .14 + contact.value * .22,
          clipper: _DropClipper(painter, bounds.topLeft),
        ),
      ),
    );
  }

  Widget _member(RoomDestination item, ColorScheme scheme, bool compactLabels) {
    final pose = slot(item.id);
    final index = widget.destinations.indexWhere((d) => d.id == item.id);
    final active = index >= 0;
    final focus = (1 - (lens.value - pose.center).abs() / pose.width).clamp(
      0.0,
      1.0,
    );
    final label = translate(item.label, Localizations.localeOf(context));
    return Positioned(
      key: ValueKey(item.id),
      left: 7 + (pose.center - pose.width / 2) * innerWidth,
      width: pose.width * innerWidth,
      top: 0,
      bottom: 0,
      child: IgnorePointer(
        ignoring: !active,
        child: ExcludeSemantics(
          excluding: !active,
          child: Opacity(
            opacity: pose.alpha.clamp(0, 1),
            child: Semantics(
              button: true,
              selected: widget.selectedIndex == index,
              label: label,
              excludeSemantics: true,
              onTap: active
                  ? () {
                      cancelled = false;
                      select(index);
                    }
                  : null,
              child: Tooltip(
                message: label,
                child: InkWell(
                  borderRadius: BorderRadius.circular(30),
                  onTap: active ? () => select(index) : null,
                  onTapDown: (_) {
                    if (!reduced) contact.forward();
                  },
                  onTapUp: (_) => contact.reverse(),
                  onTapCancel: () => contact.reverse(),
                  child: SizedBox(
                    key: active ? widget.anchors[item.id] : null,
                    height: barHeight,
                    child: Stack(
                      alignment: Alignment.topCenter,
                      children: [
                        Positioned(
                          top: iconY - 11,
                          child: DestinationMotionIcon(
                            key: ValueKey('navigation-icon-${item.id}'),
                            destination: item,
                            selected: widget.selectedIndex == index,
                            reduced: reduced,
                            color: Color.lerp(
                              scheme.onSurface.withValues(alpha: .58),
                              scheme.primary,
                              focus,
                            )!,
                          ),
                        ),
                        if (!compactLabels)
                          Positioned(
                            top: 30,
                            left: 0,
                            right: 0,
                            child: Text(
                              label,
                              maxLines: 1,
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.fade,
                              style: TextStyle(
                                fontSize: 10.5,
                                height: 1.25,
                                color: Color.lerp(
                                  scheme.onSurface.withValues(alpha: .60),
                                  scheme.primary,
                                  focus,
                                ),
                              ),
                            ),
                          ),
                      ],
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

/// Two linked volumes form one closed contour. Only this small path repaints;
/// the expensive backdrop remains stationary throughout a drag or spring.
class _DropClipper extends CustomClipper<Path> {
  _DropClipper(this.painter, this.origin);
  final Offset origin;
  final WaterDropPainter painter;
  @override
  Path getClip(Size size) => painter.contour().shift(-origin);
  @override
  bool shouldReclip(_DropClipper old) => painter.shouldRepaint(old.painter);
}

class WaterDropPainter extends CustomPainter {
  WaterDropPainter({
    required this.head,
    required this.tail,
    required this.width,
    required this.press,
    required this.color,
    required this.dark,
    this.centerY = 20,
  });
  final double head, tail, width, press, centerY;
  final Color color;
  final bool dark;
  Path contour() {
    final distance = (head - tail).abs();
    final half = 17 - press * 2;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(head, centerY),
            width: width + press * 5,
            height: half * 2,
          ),
          const Radius.circular(17),
        ),
      );
    if (distance < .6) return path;
    final radius = math.min(12.0, distance * .40);
    final droplet = Path()
      ..addOval(Rect.fromCircle(center: Offset(tail, centerY), radius: radius));
    final mid = (head + tail) / 2;
    final neck = (12 - distance * .10).clamp(3.0, 11.0);
    final bridge = Path()
      ..moveTo(tail, centerY - radius * .85)
      ..cubicTo(
        mid,
        centerY - neck,
        mid,
        centerY - neck,
        head,
        centerY - half * .8,
      )
      ..lineTo(head, centerY + half * .8)
      ..cubicTo(
        mid,
        centerY + neck,
        mid,
        centerY + neck,
        tail,
        centerY + radius * .85,
      )
      ..close();
    return Path.combine(
      PathOperation.union,
      Path.combine(PathOperation.union, path, droplet),
      bridge,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final path = contour();
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: (dark ? .18 : .40) + press * .10),
            color.withValues(alpha: dark ? .21 : .16),
            Colors.white.withValues(alpha: dark ? .07 : .12),
          ],
        ).createShader(path.getBounds()),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .65
        ..color = Colors.white.withValues(alpha: dark ? .24 : .38),
    );
  }

  @override
  bool shouldRepaint(WaterDropPainter old) =>
      head != old.head ||
      tail != old.tail ||
      width != old.width ||
      centerY != old.centerY ||
      press != old.press ||
      color != old.color ||
      dark != old.dark;
}

class ReadingAtmosphere extends StatelessWidget {
  const ReadingAtmosphere({
    super.key,
    required this.color,
    this.highQuality = true,
  });
  final Color color;
  final bool highQuality;
  @override
  Widget build(BuildContext context) {
    if (!highQuality || MediaQuery.highContrastOf(context)) {
      return const SizedBox.expand();
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedContainer(
          duration: Duration(
            milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 360,
          ),
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(-.6, .95),
              radius: .85,
              colors: [
                color.withValues(alpha: dark ? .28 : .20),
                color.withValues(alpha: dark ? .07 : .04),
                Colors.transparent,
              ],
              stops: const [0, .6, 1],
            ),
          ),
        ),
      ),
    );
  }
}
