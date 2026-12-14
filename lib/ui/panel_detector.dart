import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

/// Fast, 100% offline comic panel gutter detector for Guided Panel View.
/// Detects horizontal & vertical panel gutters in O(W*H) over a compact
/// luminance grid and orders panels in Manga RTL or Western LTR reading order.
class ComicPanelDetector {
  static Future<List<Rect>> detectFromImage(
    ui.Image image, {
    bool rtl = false,
  }) async {
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (bytes == null) return fallbackPanels(rtl: rtl);
      return detectFromRgba(
        bytes.buffer.asUint8List(),
        image.width,
        image.height,
        rtl: rtl,
      );
    } catch (_) {
      return fallbackPanels(rtl: rtl);
    }
  }

  static List<Rect> detectFromRgba(
    Uint8List rgba,
    int width,
    int height, {
    bool rtl = false,
  }) {
    if (width < 32 || height < 32 || rgba.length < width * height * 4) {
      return fallbackPanels(rtl: rtl);
    }
    const gw = 96;
    final gh = ((height / width) * gw).round().clamp(64, 180);
    final grid = Uint8List(gw * gh);
    for (var y = 0; y < gh; y++) {
      final sy = (y * height ~/ gh).clamp(0, height - 1);
      for (var x = 0; x < gw; x++) {
        final sx = (x * width ~/ gw).clamp(0, width - 1);
        final idx = (sy * width + sx) * 4;
        grid[y * gw + x] =
            (rgba[idx] * 299 + rgba[idx + 1] * 587 + rgba[idx + 2] * 114) ~/
            1000;
      }
    }

    // Determine dominant gutter luminance (typically paper white > 235 or black < 25)
    var borderLight = 0, borderDark = 0, borderTotal = 0;
    for (var x = 0; x < gw; x++) {
      for (final y in [0, 1, gh - 2, gh - 1]) {
        final v = grid[y * gw + x];
        if (v >= 228) borderLight++;
        if (v <= 28) borderDark++;
        borderTotal++;
      }
    }
    final darkGutter = borderDark > borderLight && borderDark > borderTotal * .5;
    bool isGutter(int lum) => darkGutter ? lum <= 32 : lum >= 226;

    // Step 1: Trim outer page margins
    var top = 0, bottom = gh - 1, left = 0, right = gw - 1;
    bool rowEmpty(int y, int x0, int x1) {
      var hits = 0;
      final span = math.max(1, x1 - x0 + 1);
      for (var x = x0; x <= x1; x++) {
        if (isGutter(grid[y * gw + x])) hits++;
      }
      return hits / span >= 0.90;
    }

    bool colEmpty(int x, int y0, int y1) {
      var hits = 0;
      final span = math.max(1, y1 - y0 + 1);
      for (var y = y0; y <= y1; y++) {
        if (isGutter(grid[y * gw + x])) hits++;
      }
      return hits / span >= 0.88;
    }

    while (top < bottom && rowEmpty(top, left, right)) {
      top++;
    }
    while (bottom > top && rowEmpty(bottom, left, right)) {
      bottom--;
    }
    while (left < right && colEmpty(left, top, bottom)) {
      left++;
    }
    while (right > left && colEmpty(right, top, bottom)) {
      right--;
    }
    if ((bottom - top) < gh * 0.25 || (right - left) < gw * 0.25) {
      return fallbackPanels(rtl: rtl);
    }

    // Step 2: Split into horizontal panel rows
    final rows = <(int, int)>[];
    var y = top;
    while (y <= bottom) {
      while (y <= bottom && rowEmpty(y, left, right)) {
        y++;
      }
      if (y > bottom) break;
      final rStart = y;
      while (y <= bottom && !rowEmpty(y, left, right)) {
        y++;
      }
      final rEnd = y - 1;
      if (rEnd - rStart + 1 >= (gh * 0.08).round()) {
        rows.add((rStart, rEnd));
      }
    }

    // Step 3: Split each row into columns (ordered RTL for manga or LTR for comics)
    final panels = <Rect>[];
    for (final (r0, r1) in rows) {
      final cols = <(int, int)>[];
      var x = left;
      while (x <= right) {
        while (x <= right && colEmpty(x, r0, r1)) {
          x++;
        }
        if (x > right) break;
        final cStart = x;
        while (x <= right && !colEmpty(x, r0, r1)) {
          x++;
        }
        final cEnd = x - 1;
        if (cEnd - cStart + 1 >= (gw * 0.12).round()) {
          cols.add((cStart, cEnd));
        }
      }
      final orderedCols = rtl ? cols.reversed : cols;
      for (final (c0, c1) in orderedCols) {
        // Add subtle 2% breathing margin so dialogue bubbles are never clipped
        final rect = Rect.fromLTRB(
          (c0 / gw - 0.02).clamp(0.0, 1.0),
          (r0 / gh - 0.015).clamp(0.0, 1.0),
          ((c1 + 1) / gw + 0.02).clamp(0.0, 1.0),
          ((r1 + 1) / gh + 0.015).clamp(0.0, 1.0),
        );
        if (rect.width >= 0.14 && rect.height >= 0.10) {
          panels.add(rect);
        }
      }
    }

    // If page is a full-bleed artwork or didn't split cleanly into >= 2 panels,
    // use ergonomic reading zones so Guided View always steps smoothly.
    if (panels.length < 2 || panels.length > 14) {
      return fallbackPanels(rtl: rtl);
    }
    return panels;
  }

  /// Ergonomic 4-quadrant reading fallback when a page has borderless art.
  static List<Rect> fallbackPanels({bool rtl = false}) {
    const topLeft = Rect.fromLTRB(0.0, 0.0, 0.56, 0.54);
    const topRight = Rect.fromLTRB(0.44, 0.0, 1.0, 0.54);
    const bottomLeft = Rect.fromLTRB(0.0, 0.46, 0.56, 1.0);
    const bottomRight = Rect.fromLTRB(0.44, 0.46, 1.0, 1.0);
    return rtl
        ? const [topRight, topLeft, bottomRight, bottomLeft]
        : const [topLeft, topRight, bottomLeft, bottomRight];
  }

  /// Computes the InteractiveViewer Matrix4 that cleanly zooms & centers
  /// [normalizedPanel] inside [viewportSize] given the page's [imageRect].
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
    final sx = (viewportSize.width * 0.94) / math.max(1.0, panel.width);
    final sy = (viewportSize.height * 0.88) / math.max(1.0, panel.height);
    final scale = math.min(sx, sy).clamp(1.25, 3.6);
    final tx = (viewportSize.width / 2 - panel.center.dx * scale).clamp(
      -viewportSize.width * (scale - 1),
      0.0,
    );
    final ty = (viewportSize.height / 2 - panel.center.dy * scale).clamp(
      -viewportSize.height * (scale - 1),
      0.0,
    );
    return Matrix4.identity()
      ..translateByDouble(tx, ty, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }
}
