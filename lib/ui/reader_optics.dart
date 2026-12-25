import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'room_motion.dart';

/// Real-time optical paper & contrast visual filters for manga reading.
enum ReaderVisualFilter {
  original('original', '原图', '保持漫画原始色彩', Icons.image_outlined),
  tankobon('tankobon', '单行本纸', '柔和暖白实体书纸色温，久看护眼', Icons.menu_book_outlined),
  eink('eink', '墨水屏锐黑', '黑白漫高对比锐化，纸白墨黑极清', Icons.contrast_rounded),
  midnight('midnight', '深夜反色', '暗房柔灰底反相，关灯看黑白漫零刺眼', Icons.dark_mode_outlined);

  const ReaderVisualFilter(this.id, this.label, this.description, this.icon);
  final String id;
  final String label;
  final String description;
  final IconData icon;

  static ReaderVisualFilter fromId(Object? raw) {
    if (raw is String) {
      for (final mode in values) {
        if (mode.id == raw) return mode;
      }
    }
    return ReaderVisualFilter.original;
  }

  /// 5x4 color matrix applied in a single GPU pass (null when original).
  List<double>? get matrix => switch (this) {
    ReaderVisualFilter.original => null,
    ReaderVisualFilter.tankobon => const <double>[
      0.99, 0.02, 0.00, 0, 4,
      0.01, 0.96, 0.00, 0, 1,
      0.00, 0.01, 0.87, 0, -4,
      0, 0, 0, 1, 0,
    ],
    ReaderVisualFilter.eink => const <double>[
      0.42, 0.82, 0.16, 0, -48,
      0.42, 0.82, 0.16, 0, -48,
      0.42, 0.82, 0.16, 0, -48,
      0, 0, 0, 1, 0,
    ],
    ReaderVisualFilter.midnight => const <double>[
      -0.88, 0, 0, 0, 238,
      0, -0.88, 0, 0, 236,
      0, 0, -0.86, 0, 230,
      0, 0, 0, 1, 0,
    ],
  };
}

/// Applies the active [ReaderVisualFilter] with zero overhead when [original].
class ReaderVisualFilterBox extends StatelessWidget {
  const ReaderVisualFilterBox({
    super.key,
    required this.filter,
    required this.child,
  });

  final ReaderVisualFilter filter;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final m = filter.matrix;
    if (m == null) return child;
    return ColorFiltered(colorFilter: ColorFilter.matrix(m), child: child);
  }
}

/// Interactive 2.4x circular HD optical loupe magnifier for reading tiny
/// Japanese furigana, footnotes, and intricate spread artwork.
class ReaderLoupeOverlay extends StatefulWidget {
  const ReaderLoupeOverlay({
    super.key,
    required this.enabled,
    required this.child,
    this.magnification = 2.4,
    this.diameter = 152,
  });

  final bool enabled;
  final Widget child;
  final double magnification;
  final double diameter;

  @override
  State<ReaderLoupeOverlay> createState() => _ReaderLoupeOverlayState();
}

class _ReaderLoupeOverlayState extends State<ReaderLoupeOverlay> {
  Offset? _focal;

  void _update(Offset pos, Size size) {
    setState(() {
      _focal = Offset(
        pos.dx.clamp(0.0, size.width),
        pos.dy.clamp(0.0, size.height),
      );
    });
  }

  void _clear() {
    if (_focal != null) setState(() => _focal = null);
  }

  @override
  void didUpdateWidget(ReaderLoupeOverlay old) {
    super.didUpdateWidget(old);
    if (!widget.enabled && _focal != null) _focal = null;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final focal = _focal;
        final r = widget.diameter / 2;
        // Offset above the finger so the user sees the magnified art unobstructed;
        // flip below automatically if near the top edge.
        final showBelow = focal != null && focal.dy < r + 96;
        final offsetY = showBelow ? r + 34 : -(r + 34);
        final lensCenter = focal == null
            ? Offset.zero
            : Offset(
                focal.dx.clamp(r + 10, math.max(r + 10, size.width - r - 10)),
                (focal.dy + offsetY).clamp(
                  r + 12,
                  math.max(r + 12, size.height - r - 12),
                ),
              );

        return Stack(
          fit: StackFit.expand,
          children: [
            widget.child,
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onPanStart: (d) {
                  HapticFeedback.selectionClick();
                  _update(d.localPosition, size);
                },
                onPanUpdate: (d) => _update(d.localPosition, size),
                onPanEnd: (_) => _clear(),
                onPanCancel: _clear,
                onLongPressStart: (d) {
                  HapticFeedback.selectionClick();
                  _update(d.localPosition, size);
                },
                onLongPressMoveUpdate: (d) => _update(d.localPosition, size),
                onLongPressEnd: (_) => _clear(),
              ),
            ),
            if (focal != null) ...[
              // Subtle focus point ring under the finger
              Positioned(
                left: focal.dx - 10,
                top: focal.dy - 10,
                width: 20,
                height: 20,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: scheme.primary.withValues(alpha: .85),
                        width: 1.4,
                      ),
                      color: scheme.primary.withValues(alpha: .16),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: lensCenter.dx - r,
                top: lensCenter.dy - r,
                child: IgnorePointer(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: .82, end: 1.0),
                    duration: RoomMotion.duration(
                      context,
                      const Duration(milliseconds: 160),
                    ),
                    curve: RoomMotion.ease,
                    builder: (_, scale, child) =>
                        Transform.scale(scale: scale, child: child),
                    child: RawMagnifier(
                      size: Size.square(widget.diameter),
                      magnificationScale: widget.magnification,
                      focalPointOffset: Offset(
                        focal.dx - lensCenter.dx,
                        focal.dy - lensCenter.dy,
                      ),
                      decoration: MagnifierDecoration(
                        shape: CircleBorder(
                          side: BorderSide(
                            color: dark
                                ? Colors.white.withValues(alpha: .86)
                                : const Color(0xff18191C).withValues(alpha: .72),
                            width: 2.0,
                          ),
                        ),
                        shadows: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: .36),
                            blurRadius: 24,
                            spreadRadius: 2,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: Center(
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: scheme.primary.withValues(alpha: .65),
                              width: 1,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Subtle theater spotlight overlay that gently dims neighboring panels outside
/// the currently focused Guided View panel so the eye locks instantly onto it.
class PanelSpotlightOverlay extends StatelessWidget {
  const PanelSpotlightOverlay({
    super.key,
    required this.viewportRect,
    required this.accentColor,
  });

  final Rect? viewportRect;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final active = viewportRect != null && !viewportRect!.isEmpty;
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: active ? 1.0 : 0.0,
        duration: RoomMotion.duration(
          context,
          const Duration(milliseconds: 240),
        ),
        curve: RoomMotion.ease,
        child: active
            ? TweenAnimationBuilder<Rect?>(
                tween: RectTween(end: viewportRect),
                duration: RoomMotion.duration(
                  context,
                  const Duration(milliseconds: 320),
                ),
                curve: RoomMotion.ease,
                builder: (_, rect, _) => CustomPaint(
                  size: Size.infinite,
                  painter: _PanelSpotlightPainter(
                    rect: rect ?? viewportRect!,
                    accent: accentColor,
                  ),
                ),
              )
            : const SizedBox.shrink(),
      ),
    );
  }
}

class _PanelSpotlightPainter extends CustomPainter {
  const _PanelSpotlightPainter({required this.rect, required this.accent});

  final Rect rect;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final safe = rect.intersect(Offset.zero & size);
    if (safe.isEmpty) return;
    final rrect = RRect.fromRectAndRadius(safe.inflate(2), const Radius.circular(8));
    final dimPath = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(rrect);
    canvas.drawPath(
      dimPath,
      Paint()..color = Colors.black.withValues(alpha: .46),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..color = accent.withValues(alpha: .55),
    );
  }

  @override
  bool shouldRepaint(_PanelSpotlightPainter old) =>
      old.rect != rect || old.accent != accent;
}
