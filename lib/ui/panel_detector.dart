import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

/// Result of offline comic panel detection, preserving whether real gutters
/// were found versus ergonomic fallback reading zones.
class PanelDetectionResult {
  const PanelDetectionResult({required this.panels, required this.detected});

  final List<Rect> panels;
  final bool detected;
}

/// Fast, 100% offline comic panel gutter detector for Guided Panel View 2.0.
///
/// Uses area-averaged downsampling, adaptive border luminance estimation (works
/// on white paper, warm vintage scans, and dark-gutter pages), and recursive
/// bidirectional XY-Cut splitting so tall side panels, L-shaped manga grids,
/// and irregular comic layouts are segmented cleanly without cropping dialogue.
class ComicPanelDetector {
  static Future<PanelDetectionResult> detectDetailedFromImage(
    ui.Image image, {
    bool rtl = false,
  }) async {
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (bytes == null) {
        return PanelDetectionResult(
          panels: fallbackPanels(rtl: rtl),
          detected: false,
        );
      }
      return detectDetailedFromRgba(
        bytes.buffer.asUint8List(),
        image.width,
        image.height,
        rtl: rtl,
      );
    } catch (_) {
      return PanelDetectionResult(
        panels: fallbackPanels(rtl: rtl),
        detected: false,
      );
    }
  }

  static Future<List<Rect>> detectFromImage(
    ui.Image image, {
    bool rtl = false,
  }) async => (await detectDetailedFromImage(image, rtl: rtl)).panels;

  static List<Rect> detectFromRgba(
    Uint8List rgba,
    int width,
    int height, {
    bool rtl = false,
  }) => detectDetailedFromRgba(rgba, width, height, rtl: rtl).panels;

  static PanelDetectionResult detectDetailedFromRgba(
    Uint8List rgba,
    int width,
    int height, {
    bool rtl = false,
  }) {
    if (width < 32 || height < 32 || rgba.length < width * height * 4) {
      return PanelDetectionResult(
        panels: fallbackPanels(rtl: rtl),
        detected: false,
      );
    }

    const gw = 144;
    final gh = ((height / width) * gw).round().clamp(96, 260);
    final grid = Uint8List(gw * gh);

    // 2x2 area-averaged luminance downsampling to preserve thin gutters & borders.
    for (var y = 0; y < gh; y++) {
      final sy0 = (y * height ~/ gh).clamp(0, height - 1);
      final sy1 = (((y + 0.5) * height) ~/ gh).clamp(0, height - 1);
      for (var x = 0; x < gw; x++) {
        final sx0 = (x * width ~/ gw).clamp(0, width - 1);
        final sx1 = (((x + 0.5) * width) ~/ gw).clamp(0, width - 1);
        var sum = 0;
        for (final sy in [sy0, sy1]) {
          for (final sx in [sx0, sx1]) {
            final idx = (sy * width + sx) * 4;
            sum +=
                (rgba[idx] * 299 + rgba[idx + 1] * 587 + rgba[idx + 2] * 114) ~/
                1000;
          }
        }
        grid[y * gw + x] = sum >> 2;
      }
    }

    // Estimate background gutter luminance from the page perimeter median.
    final borderSamples = <int>[];
    for (var x = 0; x < gw; x++) {
      borderSamples
        ..add(grid[x])
        ..add(grid[gw + x])
        ..add(grid[(gh - 2) * gw + x])
        ..add(grid[(gh - 1) * gw + x]);
    }
    for (var y = 2; y < gh - 2; y++) {
      borderSamples
        ..add(grid[y * gw])
        ..add(grid[y * gw + 1])
        ..add(grid[y * gw + gw - 2])
        ..add(grid[y * gw + gw - 1]);
    }
    borderSamples.sort();
    final bgLum = borderSamples[borderSamples.length ~/ 2];
    final isDarkBg = bgLum <= 58;
    final isLightBg = bgLum >= 175;
    final tolerance = isDarkBg
        ? 34
        : isLightBg
        ? 28
        : 22;

    bool isGutter(int lum) {
      if (isDarkBg) return lum <= math.min(68, bgLum + tolerance);
      if (isLightBg) return lum >= math.max(168, bgLum - tolerance);
      return (lum - bgLum).abs() <= tolerance;
    }

    double rowPurity(int y, int x0, int x1) {
      var hits = 0;
      final span = math.max(1, x1 - x0 + 1);
      for (var x = x0; x <= x1; x++) {
        if (isGutter(grid[y * gw + x])) hits++;
      }
      return hits / span;
    }

    double colPurity(int x, int y0, int y1) {
      var hits = 0;
      final span = math.max(1, y1 - y0 + 1);
      for (var y = y0; y <= y1; y++) {
        if (isGutter(grid[y * gw + x])) hits++;
      }
      return hits / span;
    }

    // Trim outer empty page margin for any sub-region.
    ({int x0, int y0, int x1, int y1}) trimBox(int x0, int y0, int x1, int y1) {
      while (y0 < y1 && rowPurity(y0, x0, x1) >= 0.88) {
        y0++;
      }
      while (y1 > y0 && rowPurity(y1, x0, x1) >= 0.88) {
        y1--;
      }
      while (x0 < x1 && colPurity(x0, y0, y1) >= 0.88) {
        x0++;
      }
      while (x1 > x0 && colPurity(x1, y0, y1) >= 0.88) {
        x1--;
      }
      return (x0: x0, y0: y0, x1: x1, y1: y1);
    }

    List<({int start, int end, double score})> findBands(
      int start,
      int end,
      double Function(int i) purity,
      double threshold,
      int minBand,
    ) {
      final bands = <({int start, int end, double score})>[];
      var i = start;
      while (i <= end) {
        if (purity(i) < threshold) {
          i++;
          continue;
        }
        final bStart = i;
        var sum = 0.0;
        while (i <= end && purity(i) >= threshold) {
          sum += purity(i);
          i++;
        }
        final bEnd = i - 1;
        final len = bEnd - bStart + 1;
        if (len >= minBand) {
          bands.add((start: bStart, end: bEnd, score: (sum / len) * (1 + len * 0.15)));
        }
      }
      return bands;
    }

    final minW = math.max(14, (gw * 0.14).round());
    final minH = math.max(12, (gh * 0.09).round());
    final leaves = <({int x0, int y0, int x1, int y1})>[];

    void splitRegion(int x0, int y0, int x1, int y1, int depth) {
      final box = trimBox(x0, y0, x1, y1);
      final w = box.x1 - box.x0 + 1;
      final h = box.y1 - box.y0 + 1;
      if (w < minW || h < minH) return;
      if (depth >= 4) {
        leaves.add(box);
        return;
      }

      // Search interior horizontal & vertical gutter bands (skipping outer edges)
      final padY = math.max(4, (h * 0.08).round());
      final padX = math.max(4, (w * 0.08).round());
      final hBands = box.y0 + padY < box.y1 - padY
          ? findBands(
              box.y0 + padY,
              box.y1 - padY,
              (y) => rowPurity(y, box.x0, box.x1),
              0.84,
              1,
            )
          : const <({int start, int end, double score})>[];
      final vBands = box.x0 + padX < box.x1 - padX
          ? findBands(
              box.x0 + padX,
              box.x1 - padX,
              (x) => colPurity(x, box.y0, box.y1),
              0.82,
              1,
            )
          : const <({int start, int end, double score})>[];

      if (hBands.isEmpty && vBands.isEmpty) {
        leaves.add(box);
        return;
      }

      double bestScore(List<({int start, int end, double score})> bands) =>
          bands.isEmpty ? -1 : bands.map((b) => b.score).reduce(math.max);

      final hScore = bestScore(hBands);
      final vScore = bestScore(vBands);

      // Prefer horizontal rows slightly on ties (standard manga reading strips),
      // while allowing clean full-height vertical gutters (tall side panels) to win!
      final splitHorizontal = hBands.isNotEmpty &&
          (vBands.isEmpty || hScore * 1.06 >= vScore);

      if (splitHorizontal) {
        final segments = <(int, int)>[];
        var cur = box.y0;
        for (final b in hBands) {
          if (b.start - cur >= minH) segments.add((cur, b.start - 1));
          cur = b.end + 1;
        }
        if (box.y1 - cur + 1 >= minH) segments.add((cur, box.y1));
        if (segments.length <= 1) {
          leaves.add(box);
          return;
        }
        for (final (sy0, sy1) in segments) {
          splitRegion(box.x0, sy0, box.x1, sy1, depth + 1);
        }
      } else {
        final segments = <(int, int)>[];
        var cur = box.x0;
        for (final b in vBands) {
          if (b.start - cur >= minW) segments.add((cur, b.start - 1));
          cur = b.end + 1;
        }
        if (box.x1 - cur + 1 >= minW) segments.add((cur, box.x1));
        if (segments.length <= 1) {
          leaves.add(box);
          return;
        }
        for (final (sx0, sx1) in segments) {
          splitRegion(sx0, box.y0, sx1, box.y1, depth + 1);
        }
      }
    }

    final outer = trimBox(0, 0, gw - 1, gh - 1);
    if ((outer.y1 - outer.y0) < gh * 0.22 || (outer.x1 - outer.x0) < gw * 0.22) {
      return PanelDetectionResult(
        panels: fallbackPanels(rtl: rtl),
        detected: false,
      );
    }

    splitRegion(outer.x0, outer.y0, outer.x1, outer.y1, 0);

    final rawRects = <Rect>[];
    for (final box in leaves) {
      // Generous 2.4% breathing room so speech bubbles protruding slightly are kept intact.
      final rect = Rect.fromLTRB(
        (box.x0 / gw - 0.024).clamp(0.0, 1.0),
        (box.y0 / gh - 0.018).clamp(0.0, 1.0),
        ((box.x1 + 1) / gw + 0.024).clamp(0.0, 1.0),
        ((box.y1 + 1) / gh + 0.018).clamp(0.0, 1.0),
      );
      if (rect.width >= 0.14 && rect.height >= 0.09) {
        rawRects.add(rect);
      }
    }

    if (rawRects.length < 2 || rawRects.length > 16) {
      return PanelDetectionResult(
        panels: fallbackPanels(rtl: rtl),
        detected: false,
      );
    }

    // Reading-order sort: cluster vertically overlapping bands, then order RTL or LTR.
    final ordered = _sortReadingOrder(rawRects, rtl: rtl);
    return PanelDetectionResult(panels: ordered, detected: true);
  }

  static List<Rect> _sortReadingOrder(List<Rect> rects, {required bool rtl}) {
    final remaining = List<Rect>.from(rects);
    final result = <Rect>[];
    while (remaining.isNotEmpty) {
      // Find topmost remaining panel as band anchor
      remaining.sort((a, b) => a.top.compareTo(b.top));
      final anchor = remaining.first;
      final bandBottom = anchor.bottom;
      final band = <Rect>[];
      remaining.removeWhere((r) {
        final overlap =
            math.min(r.bottom, bandBottom) - math.max(r.top, anchor.top);
        final minH = math.min(r.height, anchor.height);
        final sameBand =
            (r.top - anchor.top).abs() < 0.08 ||
            (minH > 0 && overlap / minH > 0.48);
        if (sameBand) band.add(r);
        return sameBand;
      });
      band.sort((a, b) {
        final cmpX = rtl
            ? b.center.dx.compareTo(a.center.dx)
            : a.center.dx.compareTo(b.center.dx);
        return cmpX != 0 ? cmpX : a.top.compareTo(b.top);
      });
      result.addAll(band);
    }
    return result;
  }

  /// Ergonomic 4-quadrant reading fallback when a page is full-bleed borderless art.
  static List<Rect> fallbackPanels({bool rtl = false}) {
    const topLeft = Rect.fromLTRB(0.0, 0.0, 0.56, 0.54);
    const topRight = Rect.fromLTRB(0.44, 0.0, 1.0, 0.54);
    const bottomLeft = Rect.fromLTRB(0.0, 0.46, 0.56, 1.0);
    const bottomRight = Rect.fromLTRB(0.44, 0.46, 1.0, 1.0);
    return rtl
        ? const [topRight, topLeft, bottomRight, bottomLeft]
        : const [topLeft, topRight, bottomLeft, bottomRight];
  }

  /// Computes the InteractiveViewer Matrix4 that cleanly frames [normalizedPanel]
  /// inside [viewportSize] without ever cropping full-width panels' dialogue.
  static Matrix4 viewportMatrixForPanel({
    required Rect normalizedPanel,
    required Rect imageRect,
    required Size viewportSize,
  }) {
    final panel = Rect.fromLTRB(
      imageRect.left + normalizedPanel.left * imageRect.width,
      imageRect.top + normalizedPanel.top * imageRect.height,
      imageRect.left + normalizedPanel.right * imageRect.width,
      imageRect.top + normalizedPanel.bottom * imageRect.height,
    );
    final sx = (viewportSize.width * 0.96) / math.max(1.0, panel.width);
    final sy = (viewportSize.height * 0.90) / math.max(1.0, panel.height);
    // Allow scale down to 1.0 so wide full-bleed panels NEVER clip side bubbles!
    final scale = math.min(sx, sy).clamp(1.0, 3.6);
    final minTx = math.min(0.0, -viewportSize.width * (scale - 1));
    final minTy = math.min(0.0, -viewportSize.height * (scale - 1));
    final tx = (viewportSize.width / 2 - panel.center.dx * scale).clamp(
      minTx,
      0.0,
    );
    final ty = (viewportSize.height / 2 - panel.center.dy * scale).clamp(
      minTy,
      0.0,
    );
    return Matrix4.identity()
      ..translateByDouble(tx, ty, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }
}
