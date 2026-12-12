import 'dart:ui' as ui;
import 'package:flutter/material.dart';

/// Real-time 120Hz GPU AI Super-Resolution & Manga Clarity Enhancement modes.
enum SuperResMode {
  off('off', '原画', '保持漫画原始像素'),
  anime4k('anime4k', 'AI 动漫超清', 'Anime4K 边缘重建 + 去模糊降噪'),
  ink('ink', '日漫墨线精修', '收细糊边墨线 + 提纯泛灰纸底'),
  vivid('vivid', '彩漫鲜活超清', '条漫/美漫边缘超分 + 色彩通透增强');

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

  /// Paints [image] into [dest] from [source] with real-time GPU super-res
  /// when [mode] is active and the FragmentProgram is ready; falls back cleanly
  /// to high-quality bilinear + subtle contrast filter on unsupported hosts.
  static void paintImage(
    Canvas canvas, {
    required ui.Image image,
    required Rect source,
    required Rect dest,
    required SuperResMode mode,
    double strength = 0.85,
    ui.FragmentShader? shader,
  }) {
    if (mode != SuperResMode.off && shader != null) {
      shader
        ..setFloat(0, dest.left)
        ..setFloat(1, dest.top)
        ..setFloat(2, dest.width)
        ..setFloat(3, dest.height)
        ..setFloat(4, source.left)
        ..setFloat(5, source.top)
        ..setFloat(6, source.width)
        ..setFloat(7, source.height)
        ..setFloat(8, image.width.toDouble())
        ..setFloat(9, image.height.toDouble())
        ..setFloat(10, mode.shaderIndex)
        ..setFloat(11, strength.clamp(0.0, 1.0))
        ..setImageSampler(0, image);
      canvas.drawRect(dest, Paint()..shader = shader);
      return;
    }

    final paint = Paint()
      ..filterQuality = mode == SuperResMode.off
          ? FilterQuality.medium
          : FilterQuality.high;
    if (mode == SuperResMode.ink) {
      paint.colorFilter = const ColorFilter.matrix(<double>[
        1.14, 0, 0, 0, -14,
        0, 1.14, 0, 0, -14,
        0, 0, 1.14, 0, -14,
        0, 0, 0, 1, 0,
      ]);
    } else if (mode == SuperResMode.vivid) {
      paint.colorFilter = const ColorFilter.matrix(<double>[
        1.10, -0.04, -0.04, 0, 2,
        -0.04, 1.10, -0.04, 0, 2,
        -0.04, -0.04, 1.10, 0, 2,
        0, 0, 0, 1, 0,
      ]);
    }
    canvas.drawImageRect(image, source, dest, paint);
  }
}

/// Scopes the active reader super-resolution mode & strength to all PagePictures
/// without forcing invasive prop-drilling through every surface widget.
class SuperResScope extends InheritedWidget {
  const SuperResScope({
    super.key,
    required this.mode,
    this.strength = 0.85,
    required super.child,
  });

  final SuperResMode mode;
  final double strength;

  static ({SuperResMode mode, double strength}) of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<SuperResScope>();
    return (
      mode: scope?.mode ?? SuperResMode.off,
      strength: scope?.strength ?? 0.85,
    );
  }

  @override
  bool updateShouldNotify(SuperResScope old) =>
      old.mode != mode || old.strength != strength;
}
