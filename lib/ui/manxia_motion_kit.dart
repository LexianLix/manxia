import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import 'localized_text.dart';
import 'materials.dart';
import 'room_motion.dart';

/// Mechanical rolling odometer digits with tabular-nums stability.
/// Respects reduced motion cleanly and exposes full semantic text.
class ManxiaOdometerText extends StatelessWidget {
  const ManxiaOdometerText(
    this.value, {
    super.key,
    this.style,
    this.duration = const Duration(milliseconds: 280),
  });

  final String value;
  final TextStyle? style;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final baseStyle = (style ?? DefaultTextStyle.of(context).style).copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      return Text(value, style: baseStyle, maxLines: 1);
    }
    final chars = value.split('');
    return Stack(
      alignment: Alignment.center,
      children: [
        IgnorePointer(
          child: Text(
            value,
            style: baseStyle.copyWith(color: Colors.transparent),
            maxLines: 1,
          ),
        ),
        ExcludeSemantics(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              for (var i = 0; i < chars.length; i++)
                _OdometerGlyph(
                  key: ValueKey('odometer-${chars.length - i}'),
                  char: chars[i],
                  style: baseStyle,
                  duration: duration,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _OdometerGlyph extends StatelessWidget {
  const _OdometerGlyph({
    super.key,
    required this.char,
    required this.style,
    required this.duration,
  });

  final String char;
  final TextStyle style;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final isDigit = char.codeUnitAt(0) >= 48 && char.codeUnitAt(0) <= 57;
    if (!isDigit) {
      return Text(char, style: style);
    }
    return ClipRect(
      child: AnimatedSwitcher(
        duration: duration,
        switchInCurve: RoomMotion.ease,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) {
          final incoming = child.key == ValueKey(char);
          final slide = Tween<Offset>(
            begin: Offset(0, incoming ? .85 : -.85),
            end: Offset.zero,
          ).animate(animation);
          return SlideTransition(
            position: slide,
            child: FadeTransition(opacity: animation, child: child),
          );
        },
        layoutBuilder: (currentChild, previousChildren) => Stack(
          alignment: Alignment.center,
          children: [...previousChildren, ?currentChild],
        ),
        child: Text(char, key: ValueKey(char), style: style),
      ),
    );
  }
}

/// Spring-driven, drag-scrubbable Liquid Optics Lens segmented control.
class ManxiaLensTabs<T extends Object> extends StatefulWidget {
  const ManxiaLensTabs({
    super.key,
    required this.value,
    required this.labels,
    required this.onChanged,
    this.expand = false,
    this.direction = Axis.horizontal,
  });

  final T value;
  final Map<T, String> labels;
  final ValueChanged<T> onChanged;
  final bool expand;
  final Axis direction;

  @override
  State<ManxiaLensTabs<T>> createState() => _ManxiaLensTabsState<T>();
}

class _ManxiaLensTabsState<T extends Object> extends State<ManxiaLensTabs<T>>
    with TickerProviderStateMixin {
  late final AnimationController _lens = AnimationController.unbounded(
    vsync: this,
    value: _selectedIndex.toDouble(),
  );
  late final AnimationController _tail = AnimationController.unbounded(
    vsync: this,
    value: _selectedIndex.toDouble(),
  );
  late final AnimationController _press = AnimationController(
    vsync: this,
    duration: RoomMotion.press,
    reverseDuration: RoomMotion.feedback,
  );

  int? _previewIndex;
  double _trackExtent = 1;

  List<MapEntry<T, String>> get _entries => widget.labels.entries.toList();

  int get _selectedIndex {
    final idx = _entries.indexWhere((e) => e.key == widget.value);
    return idx < 0 ? 0 : idx;
  }

  bool get _reduced => MediaQuery.disableAnimationsOf(context);

  void _springTo(double target) {
    if (_reduced) {
      _lens.value = target;
      _tail.value = target;
      return;
    }
    final v1 = _lens.velocity.clamp(-14.0, 14.0);
    final v2 = _tail.velocity.clamp(-14.0, 14.0);
    _lens.animateWith(
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 420, damping: 32),
        _lens.value,
        target,
        v1,
      ),
    );
    _tail.animateWith(
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 190, damping: 24),
        _tail.value,
        target,
        v2,
      ),
    );
  }

  @override
  void didUpdateWidget(ManxiaLensTabs<T> old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value || old.labels.length != widget.labels.length) {
      _previewIndex = null;
      _springTo(_selectedIndex.toDouble());
    }
  }

  @override
  void dispose() {
    _lens.dispose();
    _tail.dispose();
    _press.dispose();
    super.dispose();
  }

  void _scrub(double localPos) {
    final count = _entries.length;
    if (count <= 1) return;
    final slotExtent = (_trackExtent - 8) / count;
    if (slotExtent <= 0) return;
    final raw =
        ((localPos - 4) / slotExtent - .5).clamp(0.0, (count - 1).toDouble());
    _lens.stop();
    _lens.value = raw;
    if (!_reduced) {
      _tail.animateWith(
        SpringSimulation(
          const SpringDescription(mass: 1, stiffness: 180, damping: 24),
          _tail.value,
          raw,
          _tail.velocity.clamp(-12.0, 12.0),
        ),
      );
    } else {
      _tail.value = raw;
    }
    final nearest = raw.round().clamp(0, count - 1);
    if (_previewIndex != nearest) {
      setState(() => _previewIndex = nearest);
      HapticFeedback.selectionClick();
    }
  }

  void _commit(int index) {
    _press.reverse();
    setState(() => _previewIndex = null);
    _springTo(index.toDouble());
    final next = _entries[index].key;
    if (next != widget.value) {
      HapticFeedback.selectionClick();
      widget.onChanged(next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    if (entries.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final activeIdx = _previewIndex ?? _selectedIndex;
    final textScale = MediaQuery.textScalerOf(context).scale(13);
    final rowHeight = math.max(44.0, textScale * 2.2 + 16);
    final vertical = widget.direction == Axis.vertical;

    Widget pillDecoration(double pressValue) => Transform.scale(
      scale: 1.0 + pressValue * .035,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: dark
                ? [
                    scheme.surfaceContainerHighest.withValues(alpha: .94),
                    scheme.surfaceContainerHigh.withValues(alpha: .88),
                  ]
                : [
                    Colors.white.withValues(alpha: .96),
                    scheme.surfaceContainerLowest.withValues(alpha: .92),
                  ],
          ),
          border: Border.all(
            color: Colors.white.withValues(alpha: dark ? .20 : .78),
            width: .8,
          ),
          boxShadow: [
            BoxShadow(
              color: scheme.shadow.withValues(alpha: dark ? .28 : .10),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
            BoxShadow(
              color: scheme.primary.withValues(alpha: .08 + pressValue * .10),
              blurRadius: 14,
            ),
          ],
        ),
      ),
    );

    if (vertical) {
      final count = entries.length;
      final slotH = math.max(38.0, textScale * 2.1 + 12);
      final innerH = slotH * count;
      final totalH = innerH + 10;
      _trackExtent = totalH;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragStart: (d) {
          _press.forward();
          _scrub(d.localPosition.dy);
        },
        onVerticalDragUpdate: (d) => _scrub(d.localPosition.dy),
        onVerticalDragEnd: (_) => _commit(_previewIndex ?? _selectedIndex),
        onVerticalDragCancel: () {
          _press.reverse();
          setState(() => _previewIndex = null);
          _springTo(_selectedIndex.toDouble());
        },
        child: Container(
          height: totalH,
          width: double.infinity,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: dark
                ? Colors.white.withValues(alpha: .07)
                : const Color(0xffECEBE7),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: scheme.onSurface.withValues(alpha: dark ? .10 : .06),
              width: .6,
            ),
          ),
          child: AnimatedBuilder(
            animation: Listenable.merge([_lens, _tail, _press]),
            builder: (context, _) {
              final head = _lens.value.clamp(0.0, (count - 1).toDouble());
              final tail = _tail.value.clamp(0.0, (count - 1).toDouble());
              final stretch = (head - tail).abs().clamp(0.0, 1.2);
              final top = math.min(head, tail) * slotH;
              final pillH = slotH + stretch * slotH * .38;
              final clampedTop =
                  top.clamp(0.0, math.max(0.0, innerH - pillH)).toDouble();
              return Stack(
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: clampedTop,
                    height: pillH,
                    child: pillDecoration(_press.value),
                  ),
                  Column(
                    children: [
                      for (var i = 0; i < count; i++)
                        SizedBox(
                          height: slotH,
                          child: Semantics(
                            button: true,
                            selected: i == activeIdx,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(18),
                              splashColor: Colors.transparent,
                              highlightColor: Colors.transparent,
                              onTap: () => _commit(i),
                              child: Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  child: LocalizedText(
                                    entries[i].value,
                                    maxLines: 1,
                                    softWrap: false,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: i == activeIdx
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: i == activeIdx
                                          ? scheme.primary
                                          : scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      );
    }

    Widget buildTrack(double width) {
      _trackExtent = width;
      final count = entries.length;
      final innerWidth = math.max(1.0, width - 8);
      final slotW = innerWidth / count;

      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (d) {
          _press.forward();
          _scrub(d.localPosition.dx);
        },
        onHorizontalDragUpdate: (d) => _scrub(d.localPosition.dx),
        onHorizontalDragEnd: (_) => _commit(_previewIndex ?? _selectedIndex),
        onHorizontalDragCancel: () {
          _press.reverse();
          setState(() => _previewIndex = null);
          _springTo(_selectedIndex.toDouble());
        },
        child: Container(
          height: rowHeight,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: dark
                ? Colors.white.withValues(alpha: .07)
                : const Color(0xffECEBE7),
            borderRadius: BorderRadius.circular(rowHeight / 2),
            border: Border.all(
              color: scheme.onSurface.withValues(alpha: dark ? .10 : .06),
              width: .6,
            ),
          ),
          child: AnimatedBuilder(
            animation: Listenable.merge([_lens, _tail, _press]),
            builder: (context, _) {
              final head = _lens.value.clamp(0.0, (count - 1).toDouble());
              final tail = _tail.value.clamp(0.0, (count - 1).toDouble());
              final stretch = (head - tail).abs().clamp(0.0, 1.2);
              final left = math.min(head, tail) * slotW;
              final pillW = slotW + stretch * slotW * .42;
              final clampedLeft = left
                  .clamp(0.0, math.max(0.0, innerWidth - pillW))
                  .toDouble();

              return Stack(
                children: [
                  Positioned(
                    left: clampedLeft,
                    top: 0,
                    bottom: 0,
                    width: pillW,
                    child: pillDecoration(_press.value),
                  ),
                  Row(
                    children: [
                      for (var i = 0; i < count; i++)
                        Expanded(
                          child: Semantics(
                            button: true,
                            selected: i == activeIdx,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(18),
                              splashColor: Colors.transparent,
                              highlightColor: Colors.transparent,
                              onTap: () => _commit(i),
                              child: Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                  ),
                                  child: LocalizedText(
                                    entries[i].value,
                                    maxLines: 1,
                                    softWrap: false,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: i == activeIdx
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: i == activeIdx
                                          ? scheme.primary
                                          : scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final minSlot = math.max(96.0, textScale * 7.8);
        final desired = entries.length * minSlot + 12;
        final maxW = constraints.maxWidth.isFinite ? constraints.maxWidth : desired;
        final naturalW = widget.expand ? maxW : math.min(maxW, desired);
        return SizedBox(width: naturalW, child: buildTrack(naturalW));
      },
    );
  }
}

/// Refractive Liquid Optics Toggle Switch with squash-stretch thumb.
class ManxiaOpticsToggle extends StatefulWidget {
  const ManxiaOpticsToggle({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  State<ManxiaOpticsToggle> createState() => _ManxiaOpticsToggleState();
}

class _ManxiaOpticsToggleState extends State<ManxiaOpticsToggle> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final duration = reduced ? Duration.zero : const Duration(milliseconds: 240);
    final enabled = widget.onChanged != null;

    return Semantics(
      toggled: widget.value,
      enabled: enabled,
      child: Opacity(
        opacity: enabled ? 1 : .45,
        child: SizedBox(
          width: 52,
          height: 30,
          child: Stack(
            alignment: Alignment.center,
            children: [
              IgnorePointer(
                child: AnimatedContainer(
                  duration: duration,
                  curve: RoomMotion.ease,
                  width: 52,
                  height: 30,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(15),
                    gradient: widget.value
                        ? LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              scheme.primary,
                              Color.lerp(scheme.primary, scheme.tertiary, .35)!,
                            ],
                          )
                        : null,
                    color: widget.value
                        ? null
                        : scheme.onSurface.withValues(alpha: dark ? .16 : .11),
                    border: Border.all(
                      color: widget.value
                          ? Colors.white.withValues(alpha: .32)
                          : scheme.onSurface.withValues(
                              alpha: dark ? .18 : .10,
                            ),
                      width: .8,
                    ),
                    boxShadow: [
                      if (widget.value)
                        BoxShadow(
                          color: scheme.primary.withValues(alpha: .28),
                          blurRadius: 10,
                          offset: const Offset(0, 2),
                        ),
                    ],
                  ),
                  child: AnimatedAlign(
                    duration: duration,
                    curve: RoomMotion.ease,
                    alignment: widget.value
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: AnimatedContainer(
                      duration: reduced
                          ? Duration.zero
                          : const Duration(milliseconds: 140),
                      curve: RoomMotion.ease,
                      width: _pressed ? 29 : 24,
                      height: 24,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Colors.white,
                            Colors.white.withValues(alpha: .88),
                          ],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: .18),
                            blurRadius: 5,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: Listener(
                  onPointerDown: enabled
                      ? (_) => setState(() => _pressed = true)
                      : null,
                  onPointerUp: enabled
                      ? (_) => setState(() => _pressed = false)
                      : null,
                  onPointerCancel: enabled
                      ? (_) => setState(() => _pressed = false)
                      : null,
                  child: Opacity(
                    opacity: 0,
                    child: Switch(
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      value: widget.value,
                      onChanged: enabled
                          ? (next) {
                              HapticFeedback.selectionClick();
                              widget.onChanged!(next);
                            }
                          : null,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Drop-in accessible optics switch row replacing stock SwitchListTile.
class ManxiaOpticsSwitchTile extends StatelessWidget {
  const ManxiaOpticsSwitchTile({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
    this.contentPadding = EdgeInsets.zero,
  });

  final Widget title;
  final Widget? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final EdgeInsetsGeometry contentPadding;

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: contentPadding,
        title: title,
        subtitle: subtitle,
        trailing: ManxiaOpticsToggle(value: value, onChanged: onChanged),
        onTap: onChanged == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onChanged!(!value);
              },
      );
}

/// Tactile Haptic Rotary Dial / Elastic Precision Ruler for numeric parameters.
class ManxiaRotaryDial extends StatefulWidget {
  const ManxiaRotaryDial({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.ticks = 24,
    this.formatValue,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  final int ticks;
  final String Function(double value)? formatValue;

  @override
  State<ManxiaRotaryDial> createState() => _ManxiaRotaryDialState();
}

class _ManxiaRotaryDialState extends State<ManxiaRotaryDial> {
  int _lastTick = -1;
  bool _active = false;

  double get _norm =>
      ((widget.value - widget.min) / math.max(0.0001, widget.max - widget.min))
          .clamp(0.0, 1.0);

  void _applyNorm(double nextNorm) {
    final clamped = nextNorm.clamp(0.0, 1.0);
    final tick = (clamped * widget.ticks).round();
    if (tick != _lastTick) {
      _lastTick = tick;
      HapticFeedback.selectionClick();
    }
    widget.onChanged(widget.min + (widget.max - widget.min) * clamped);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final formatted = widget.formatValue?.call(widget.value) ??
        '${(_norm * 100).round()}%';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: LocalizedText(
                  widget.label,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: _active ? .18 : .10),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: ManxiaOdometerText(
                  formatted,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: scheme.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = math.max(120.0, constraints.maxWidth);
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: (d) {
                  setState(() => _active = true);
                  _applyNorm(d.localPosition.dx / width);
                },
                onHorizontalDragUpdate: (d) =>
                    _applyNorm(d.localPosition.dx / width),
                onHorizontalDragEnd: (_) => setState(() => _active = false),
                onHorizontalDragCancel: () => setState(() => _active = false),
                onTapUp: (d) => _applyNorm(d.localPosition.dx / width),
                child: AnimatedContainer(
                  duration: RoomMotion.duration(context, RoomMotion.press),
                  height: 44,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow.withValues(
                      alpha: dark ? .55 : .78,
                    ),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _active
                          ? scheme.primary.withValues(alpha: .55)
                          : scheme.onSurface.withValues(alpha: dark ? .12 : .08),
                      width: _active ? 1.1 : .7,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CustomPaint(
                          size: Size(width, 44),
                          painter: _RotaryDialPainter(
                            norm: _norm,
                            ticks: widget.ticks,
                            active: _active,
                            primary: scheme.primary,
                            muted: scheme.onSurface.withValues(alpha: .22),
                          ),
                        ),
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 44,
                            activeTrackColor: Colors.transparent,
                            inactiveTrackColor: Colors.transparent,
                            thumbColor: Colors.transparent,
                            overlayColor: Colors.transparent,
                            thumbShape: SliderComponentShape.noThumb,
                            overlayShape: SliderComponentShape.noOverlay,
                          ),
                          child: Slider(
                            value: widget.value.clamp(widget.min, widget.max),
                            min: widget.min,
                            max: widget.max,
                            onChangeStart: (_) => setState(() => _active = true),
                            onChanged: (v) {
                              final nextNorm = ((v - widget.min) /
                                      math.max(0.0001, widget.max - widget.min))
                                  .clamp(0.0, 1.0);
                              final tick = (nextNorm * widget.ticks).round();
                              if (tick != _lastTick) {
                                _lastTick = tick;
                                HapticFeedback.selectionClick();
                              }
                              widget.onChanged(v);
                            },
                            onChangeEnd: (_) => setState(() => _active = false),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _RotaryDialPainter extends CustomPainter {
  const _RotaryDialPainter({
    required this.norm,
    required this.ticks,
    required this.active,
    required this.primary,
    required this.muted,
  });

  final double norm;
  final int ticks;
  final bool active;
  final Color primary;
  final Color muted;

  @override
  void paint(Canvas canvas, Size size) {
    final fillWidth = size.width * norm;
    canvas.drawRect(
      Rect.fromLTWH(0, 0, fillWidth, size.height),
      Paint()
        ..shader = LinearGradient(
          colors: [
            primary.withValues(alpha: active ? .18 : .11),
            primary.withValues(alpha: active ? .28 : .18),
          ],
        ).createShader(Rect.fromLTWH(0, 0, math.max(1, fillWidth), size.height)),
    );

    final pad = 12.0;
    final usable = math.max(1.0, size.width - pad * 2);
    final pointerX = pad + usable * norm;

    for (var i = 0; i <= ticks; i++) {
      final t = i / ticks;
      final x = pad + usable * t;
      final major = i % 4 == 0;
      final dist = (x - pointerX).abs();
      final proximity = (1 - dist / 46).clamp(0.0, 1.0);
      final h = (major ? 16.0 : 9.0) + proximity * (active ? 9.0 : 5.0);
      final top = (size.height - h) / 2;
      final passed = t <= norm + .001;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x - (major ? 1.0 : .75), top, major ? 2.0 : 1.5, h),
          const Radius.circular(1),
        ),
        Paint()
          ..color = passed
              ? primary.withValues(alpha: .55 + proximity * .45)
              : muted.withValues(alpha: .45 + proximity * .35),
      );
    }

    // Center refractive needle indicator
    final needleH = active ? 28.0 : 22.0;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(pointerX, size.height / 2),
          width: active ? 4.5 : 3.2,
          height: needleH,
        ),
        const Radius.circular(3),
      ),
      Paint()..color = primary,
    );
  }

  @override
  bool shouldRepaint(_RotaryDialPainter old) =>
      old.norm != norm ||
      old.active != active ||
      old.primary != primary ||
      old.ticks != ticks;
}

/// Liquid-fill Hold-to-Confirm pill button for destructive actions.
class ManxiaHoldToConfirm extends StatefulWidget {
  const ManxiaHoldToConfirm({
    super.key,
    required this.label,
    required this.onConfirmed,
    this.icon = Icons.delete_sweep_outlined,
    this.holdDuration = const Duration(milliseconds: 780),
  });

  final String label;
  final VoidCallback onConfirmed;
  final IconData icon;
  final Duration holdDuration;

  @override
  State<ManxiaHoldToConfirm> createState() => _ManxiaHoldToConfirmState();
}

class _ManxiaHoldToConfirmState extends State<ManxiaHoldToConfirm>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fill = AnimationController(
    vsync: this,
    duration: widget.holdDuration,
    reverseDuration: const Duration(milliseconds: 220),
  )..addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        HapticFeedback.heavyImpact();
        widget.onConfirmed();
        if (mounted) _fill.reset();
      }
    });

  @override
  void dispose() {
    _fill.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final danger = scheme.error;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) {
        HapticFeedback.lightImpact();
        _fill.forward();
      },
      onPointerUp: (_) {
        if (_fill.status != AnimationStatus.completed) _fill.reverse();
      },
      onPointerCancel: (_) {
        if (_fill.status != AnimationStatus.completed) _fill.reverse();
      },
      child: AnimatedBuilder(
        animation: _fill,
        builder: (context, _) {
          final p = _fill.value;
          return Transform.scale(
            scale: 1 - p * .025,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Container(
                height: 46,
                decoration: BoxDecoration(
                  color: danger.withValues(alpha: .08),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: danger.withValues(alpha: .28 + p * .45),
                    width: .9,
                  ),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: p,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              danger.withValues(alpha: .25),
                              danger.withValues(alpha: .72),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          widget.icon,
                          size: 18,
                          color: p > .52 ? Colors.white : danger,
                        ),
                        const SizedBox(width: 8),
                        LocalizedText(
                          widget.label,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: p > .52 ? Colors.white : danger,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Morphing Dynamic Status Island for transient feedback inside Reader / Room.
class ManxiaIslandNotice {
  const ManxiaIslandNotice({
    required this.icon,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
    this.accent,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Color? accent;
}

class ManxiaDynamicIsland extends StatelessWidget {
  const ManxiaDynamicIsland({
    super.key,
    required this.notice,
    this.highQuality = true,
  });

  final ManxiaIslandNotice? notice;
  final bool highQuality;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final item = notice;

    return IgnorePointer(
      ignoring: item == null,
      child: Center(
        child: AnimatedSwitcher(
          duration: reduced ? Duration.zero : const Duration(milliseconds: 280),
          switchInCurve: RoomMotion.ease,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(
              scale: Tween<double>(begin: .88, end: 1.0).animate(animation),
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, -.35),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
          ),
          child: item == null
              ? const SizedBox.shrink(key: ValueKey('island-empty'))
              : MilkGlass(
                  key: ValueKey('${item.title}-${item.subtitle ?? ''}'),
                  radius: 999,
                  role: GlassRole.floating,
                  shadow: true,
                  high: highQuality,
                  padding: const EdgeInsets.fromLTRB(12, 8, 14, 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: (item.accent ?? scheme.primary).withValues(
                            alpha: .16,
                          ),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          item.icon,
                          size: 15,
                          color: item.accent ?? scheme.primary,
                        ),
                      ),
                      const SizedBox(width: 9),
                      Flexible(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            LocalizedText(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (item.subtitle != null &&
                                item.subtitle!.isNotEmpty)
                              LocalizedText(
                                item.subtitle!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (item.actionLabel != null && item.onAction != null) ...[
                        const SizedBox(width: 8),
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: item.onAction,
                          child: LocalizedText(
                            item.actionLabel!,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: scheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

/// Spring-physics horizontal swipe action tile (right = quick action, left = remove).
class ManxiaSwipeActionTile extends StatefulWidget {
  const ManxiaSwipeActionTile({
    super.key,
    required this.child,
    this.onSwipeLeft,
    this.onSwipeRight,
    this.leftIcon = Icons.delete_outline_rounded,
    this.rightIcon = Icons.menu_book_rounded,
    this.leftLabel = '删除',
    this.rightLabel = '继续阅读',
  });

  final Widget child;
  final VoidCallback? onSwipeLeft;
  final VoidCallback? onSwipeRight;
  final IconData leftIcon;
  final IconData rightIcon;
  final String leftLabel;
  final String rightLabel;

  @override
  State<ManxiaSwipeActionTile> createState() => _ManxiaSwipeActionTileState();
}

class _ManxiaSwipeActionTileState extends State<ManxiaSwipeActionTile>
    with SingleTickerProviderStateMixin {
  late final AnimationController _offset = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  bool _crossed = false;
  static const double _trigger = 78;

  void _snapBack() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _offset.value = 0;
      return;
    }
    _offset.animateWith(
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 360, damping: 28),
        _offset.value,
        0,
        _offset.velocity.clamp(-600, 600),
      ),
    );
  }

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onHorizontalDragUpdate: (d) {
        final next = _offset.value + d.delta.dx * .82;
        final minX = widget.onSwipeLeft != null ? -112.0 : 0.0;
        final maxX = widget.onSwipeRight != null ? 112.0 : 0.0;
        _offset.value = next.clamp(minX, maxX);
        final past = _offset.value.abs() >= _trigger;
        if (past != _crossed) {
          _crossed = past;
          if (past) HapticFeedback.mediumImpact();
        }
      },
      onHorizontalDragEnd: (_) {
        final val = _offset.value;
        _crossed = false;
        if (val <= -_trigger && widget.onSwipeLeft != null) {
          widget.onSwipeLeft!();
        } else if (val >= _trigger && widget.onSwipeRight != null) {
          widget.onSwipeRight!();
        }
        _snapBack();
      },
      onHorizontalDragCancel: () {
        _crossed = false;
        _snapBack();
      },
      child: AnimatedBuilder(
        animation: _offset,
        builder: (context, child) {
          final dx = _offset.value;
          final progress = (dx.abs() / _trigger).clamp(0.0, 1.0);
          return Stack(
            children: [
              if (dx != 0)
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      color: dx < 0
                          ? scheme.error.withValues(alpha: .12 + progress * .18)
                          : scheme.primary.withValues(
                              alpha: .10 + progress * .16,
                            ),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    alignment:
                        dx < 0 ? Alignment.centerRight : Alignment.centerLeft,
                    child: Transform.scale(
                      scale: .84 + progress * .22,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            dx < 0 ? widget.leftIcon : widget.rightIcon,
                            size: 18,
                            color: dx < 0 ? scheme.error : scheme.primary,
                          ),
                          const SizedBox(width: 6),
                          LocalizedText(
                            dx < 0 ? widget.leftLabel : widget.rightLabel,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: dx < 0 ? scheme.error : scheme.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              Transform.translate(offset: Offset(dx, 0), child: child),
            ],
          );
        },
        child: widget.child,
      ),
    );
  }
}

/// Interactive 3D tankobon book cover with touch tilt, foil sheen & paper edges.
class ManxiaInteractiveBook3D extends StatefulWidget {
  const ManxiaInteractiveBook3D({
    super.key,
    required this.child,
    this.width = 132,
    this.height = 184,
    this.radius = 14,
    this.enabled = true,
  });

  final Widget child;
  final double width;
  final double height;
  final double radius;
  final bool enabled;

  @override
  State<ManxiaInteractiveBook3D> createState() =>
      _ManxiaInteractiveBook3DState();
}

class _ManxiaInteractiveBook3DState extends State<ManxiaInteractiveBook3D>
    with SingleTickerProviderStateMixin {
  Offset _tilt = Offset.zero;
  late final AnimationController _return = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 340),
  )..addListener(() {
      setState(() {
        _tilt = Offset.lerp(_returnStart, Offset.zero, Curves.easeOutBack.transform(_return.value))!;
      });
    });
  Offset _returnStart = Offset.zero;

  @override
  void dispose() {
    _return.dispose();
    super.dispose();
  }

  void _updateFromLocal(Offset local) {
    if (!widget.enabled || MediaQuery.disableAnimationsOf(context)) return;
    _return.stop();
    final nx = ((local.dx / widget.width) * 2 - 1).clamp(-1.0, 1.0);
    final ny = ((local.dy / widget.height) * 2 - 1).clamp(-1.0, 1.0);
    setState(() => _tilt = Offset(nx, ny));
  }

  void _release() {
    if (_tilt == Offset.zero) return;
    _returnStart = _tilt;
    _return.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context) || !widget.enabled;
    final rx = reduced ? 0.0 : -_tilt.dy * .16;
    final ry = reduced ? 0.0 : _tilt.dx * .22;
    final sheenX = -.6 + _tilt.dx * 1.1;
    final sheenY = -.8 + _tilt.dy * .9;
    final dark = Theme.of(context).brightness == Brightness.dark;

    return GestureDetector(
      onPanStart: (d) => _updateFromLocal(d.localPosition),
      onPanUpdate: (d) => _updateFromLocal(d.localPosition),
      onPanEnd: (_) => _release(),
      onPanCancel: _release,
      child: Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, .0016)
          ..rotateX(rx)
          ..rotateY(ry),
        child: SizedBox(
          width: widget.width,
          height: widget.height,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // Subtle paper block depth right edge
              Positioned(
                top: 4,
                bottom: 4,
                right: -4,
                width: 8,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.only(
                      topRight: Radius.circular(widget.radius * .45),
                      bottomRight: Radius.circular(widget.radius * .45),
                    ),
                    gradient: LinearGradient(
                      colors: dark
                          ? const [Color(0xff3a3842), Color(0xff25232b)]
                          : const [Color(0xfff1ede3), Color(0xffdad3c3)],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: dark ? .45 : .18),
                        blurRadius: 10,
                        offset: Offset(3 + _tilt.dx * 4, 6 + _tilt.dy * 4),
                      ),
                    ],
                  ),
                ),
              ),
              // Main cover with ambient shadow & spine crease
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(widget.radius),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: dark ? .42 : .20),
                        blurRadius: 18,
                        offset: Offset(-_tilt.dx * 8, 10 - _tilt.dy * 4),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(widget.radius),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        widget.child,
                        // Subtle left binding hinge shadow
                        Positioned(
                          left: 0,
                          top: 0,
                          bottom: 0,
                          width: 10,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    Colors.black.withValues(alpha: .26),
                                    Colors.white.withValues(alpha: .10),
                                    Colors.transparent,
                                  ],
                                  stops: const [0, .35, 1],
                                ),
                              ),
                            ),
                          ),
                        ),
                        // Dynamic foil specular sweep
                        Positioned.fill(
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment(sheenX, sheenY),
                                  end: Alignment(sheenX + 1.2, sheenY + 1.2),
                                  colors: [
                                    Colors.white.withValues(alpha: 0),
                                    Colors.white.withValues(
                                      alpha: _tilt == Offset.zero ? .08 : .22,
                                    ),
                                    Colors.white.withValues(alpha: 0),
                                  ],
                                  stops: const [.28, .50, .72],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
