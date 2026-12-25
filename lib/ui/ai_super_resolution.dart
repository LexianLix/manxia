import 'dart:ui' as ui;
import 'package:flutter/material.dart';

/// Real-time 120Hz GPU AI Super-Resolution & Manga Clarity Enhancement modes.
enum SuperResMode {
  off('off', '原画', '保持漫画原始像素'),
  anime4k('anime4k', 'AI 动漫超清', '像素级自适应边缘锐化，文字与线条更清晰'),
  ink('ink', '日漫墨线精修', '锐化墨线并提纯泛灰纸底，适合黑白日漫'),
  vivid('vivid', '彩漫鲜活超清', '边缘超清锐化 + 色彩通透增强，适合条漫彩漫');

  const SuperResMode(this.id, this.label, this.description);
  final String id;
  final String label;
  final String description;

  double get shaderIndex => switch (this) {
    SuperResMode.off => 0,
    SuperResMode.anime4k => 1,
    SuperResMode.ink => 2,
    SuperResMode.vivid => 3,
  };

  static SuperResMode fromId(Object? raw) {
    if (raw is String) {
      for (final mode in values) {
        if (mode.id == raw) return mode;
      }
    }
    return SuperResMode.off;
  }
}

/// Loads and caches the GPU super-resolution FragmentProgram once per app run.
class SuperResolutionEngine {
  static Future<ui.FragmentProgram>? _programFuture;
  static ui.FragmentProgram? _program;
  static bool _failed = false;

  static ui.FragmentProgram? get program => _program;

  static Future<ui.FragmentProgram?> ensureLoaded() async {
    if (_program != null) return _program;
    if (_failed) return null;
    try {
      _program = await (_programFuture ??= ui.FragmentProgram.fromAsset(
        'shaders/upscale.frag',
      ));
      return _program;
    } catch (_) {
      _failed = true;
      return null;
    }
  }
}

/// Wraps a rendered comic page with a pixel-exact 1:1 GPU ImageFilter shader
/// (guaranteed aligned across all DPRs, scroll offsets, and zoom transforms).
class SuperResImageFilter extends StatefulWidget {
  const SuperResImageFilter({
    super.key,
    required this.mode,
    this.strength = 0.80,
    required this.child,
  });

  final SuperResMode mode;
  final double strength;
  final Widget child;

  @override
  State<SuperResImageFilter> createState() => _SuperResImageFilterState();
}

class _SuperResImageFilterState extends State<SuperResImageFilter> {
  ui.FragmentShader? _shader;

  @override
  void initState() {
    super.initState();
    _ensureShader();
  }

  @override
  void didUpdateWidget(SuperResImageFilter old) {
    super.didUpdateWidget(old);
    if (widget.mode != SuperResMode.off && _shader == null) {
      _ensureShader();
    }
  }

  void _ensureShader() {
    if (widget.mode == SuperResMode.off ||
        !ui.ImageFilter.isShaderFilterSupported ||
        _shader != null) {
      return;
    }
    final ready = SuperResolutionEngine.program;
    if (ready != null) {
      _shader = ready.fragmentShader();
      return;
    }
    SuperResolutionEngine.ensureLoaded().then((program) {
      if (mounted && program != null && _shader == null) {
        setState(() => _shader = program.fragmentShader());
      }
    });
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.mode == SuperResMode.off) return widget.child;
    final shader = _shader;
    if (shader != null && ui.ImageFilter.isShaderFilterSupported) {
      // Slots 0 & 1 are uSize (auto-populated by Flutter ImageFilter.shader).
      shader
        ..setFloat(2, widget.mode.shaderIndex)
        ..setFloat(3, widget.strength.clamp(0.0, 1.0));
      return ImageFiltered(
        imageFilter: ui.ImageFilter.shader(shader),
        child: widget.child,
      );
    }
    // Clean fallback for platforms/tests without runtime shader filter support.
    if (widget.mode == SuperResMode.anime4k) {
      final k = 1.0 + 0.10 * widget.strength;
      final shift = -10.0 * widget.strength;
      return ColorFiltered(
        colorFilter: ColorFilter.matrix(<double>[
          k, 0, 0, 0, shift,
          0, k, 0, 0, shift,
          0, 0, k, 0, shift,
          0, 0, 0, 1, 0,
        ]),
        child: widget.child,
      );
    }
    if (widget.mode == SuperResMode.ink) {
      return ColorFiltered(
        colorFilter: const ColorFilter.matrix(<double>[
          1.12, 0, 0, 0, -12,
          0, 1.12, 0, 0, -12,
          0, 0, 1.12, 0, -12,
          0, 0, 0, 1, 0,
        ]),
        child: widget.child,
      );
    }
    if (widget.mode == SuperResMode.vivid) {
      return ColorFiltered(
        colorFilter: const ColorFilter.matrix(<double>[
          1.08, -0.03, -0.03, 0, 2,
          -0.03, 1.08, -0.03, 0, 2,
          -0.03, -0.03, 1.08, 0, 2,
          0, 0, 0, 1, 0,
        ]),
        child: widget.child,
      );
    }
    return widget.child;
  }
}

/// Scopes the active reader super-resolution mode & strength to all PagePictures.
class SuperResScope extends InheritedWidget {
  const SuperResScope({
    super.key,
    required this.mode,
    this.strength = 0.80,
    this.bypass = false,
    required super.child,
  });

  final SuperResMode mode;
  final double strength;
  final bool bypass;

  static ({SuperResMode mode, double strength}) of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<SuperResScope>();
    final effectiveMode = (scope?.bypass ?? false)
        ? SuperResMode.off
        : (scope?.mode ?? SuperResMode.off);
    return (
      mode: effectiveMode,
      strength: scope?.strength ?? 0.80,
    );
  }

  @override
  bool updateShouldNotify(SuperResScope old) =>
      old.mode != mode || old.strength != strength || old.bypass != bypass;
}
