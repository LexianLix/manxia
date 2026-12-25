import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:manxia/data/comic.dart';
import 'package:manxia/data/dm5_source.dart';
import 'package:manxia/data/library.dart';
import 'package:manxia/ui/panel_detector.dart';
import 'package:manxia/ui/reader_optics.dart';
import 'package:manxia/ui/settings_page.dart';

Uint8List _solidPage(int w, int h, int bg) {
  final data = Uint8List(w * h * 4);
  for (var i = 0; i < w * h; i++) {
    data[i * 4] = bg;
    data[i * 4 + 1] = bg;
    data[i * 4 + 2] = bg;
    data[i * 4 + 3] = 255;
  }
  return data;
}

void _drawPanel(
  Uint8List rgba,
  int w,
  int h,
  int x0,
  int y0,
  int x1,
  int y1, {
  int fill = 70,
}) {
  for (var y = y0; y <= y1 && y < h; y++) {
    for (var x = x0; x <= x1 && x < w; x++) {
      final idx = (y * w + x) * 4;
      rgba[idx] = fill;
      rgba[idx + 1] = fill;
      rgba[idx + 2] = fill;
      rgba[idx + 3] = 255;
    }
  }
}

class _StubSource extends Dm5Source {
  @override
  Future<ComicDetail> detail(Comic comic) async =>
      ComicDetail(comic, const []);
}

void main() {
  group('Manxia v1.1.0 Guided Panel Engine 2.0', () {
    test('detects L-shaped / tall side panel manga layouts via recursive XY-Cut', () {
      const w = 300;
      const h = 420;
      final page = _solidPage(w, h, 246);
      // Tall right panel spanning full height (classic Japanese manga)
      _drawPanel(page, w, h, 165, 20, 282, 400);
      // Two stacked left panels
      _drawPanel(page, w, h, 18, 20, 145, 195);
      _drawPanel(page, w, h, 18, 220, 145, 400);

      final rtlRes = ComicPanelDetector.detectDetailedFromRgba(
        page,
        w,
        h,
        rtl: true,
      );
      expect(rtlRes.detected, isTrue);
      expect(rtlRes.panels.length, 3);
      // First panel in Japanese RTL reading order is the tall right panel!
      expect(rtlRes.panels.first.center.dx, greaterThan(0.55));
      // Second is top-left, third is bottom-left
      expect(rtlRes.panels[1].center.dy, lessThan(rtlRes.panels[2].center.dy));
    });

    test('adapts to warm vintage scans without failing luminance threshold', () {
      const w = 300;
      const h = 400;
      // Warm beige scanned paper background (lum ~212)
      final page = _solidPage(w, h, 212);
      _drawPanel(page, w, h, 18, 20, 282, 185, fill: 40);
      _drawPanel(page, w, h, 18, 215, 282, 380, fill: 40);

      final res = ComicPanelDetector.detectDetailedFromRgba(page, w, h);
      expect(res.detected, isTrue);
      expect(res.panels.length, 2);
    });

    test('viewportMatrixForPanel never over-zooms full-width panels (scale >= 1.0)', () {
      final matrix = ComicPanelDetector.viewportMatrixForPanel(
        normalizedPanel: const Rect.fromLTRB(0.0, 0.0, 1.0, 0.35),
        imageRect: const Rect.fromLTWH(0, 0, 400, 600),
        viewportSize: const Size(400, 800),
      );
      final scale = matrix.getMaxScaleOnAxis();
      expect(scale, closeTo(1.0, 0.05));
    });
  });

  group('Manxia v1.1.0 Reader Optics & Me Hub', () {
    test('ReaderVisualFilter exposes 4 distinct optical modes', () {
      expect(ReaderVisualFilter.values.length, 4);
      expect(ReaderVisualFilter.original.matrix, isNull);
      expect(ReaderVisualFilter.tankobon.matrix, hasLength(20));
      expect(ReaderVisualFilter.eink.matrix, hasLength(20));
      expect(ReaderVisualFilter.midnight.matrix, hasLength(20));
      expect(
        ReaderVisualFilter.fromId('midnight'),
        ReaderVisualFilter.midnight,
      );
      expect(
        ReaderVisualFilter.fromId('unknown'),
        ReaderVisualFilter.original,
      );
    });

    testWidgets('ReaderLoupeOverlay & PanelSpotlightOverlay build cleanly', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                ReaderLoupeOverlay(
                  enabled: true,
                  child: ReaderVisualFilterBox(
                    filter: ReaderVisualFilter.tankobon,
                    child: ColoredBox(color: Colors.white),
                  ),
                ),
                PanelSpotlightOverlay(
                  viewportRect: Rect.fromLTWH(40, 80, 220, 180),
                  accentColor: Color(0xffE5483F),
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.byType(ReaderLoupeOverlay), findsOneWidget);
      expect(find.byType(PanelSpotlightOverlay), findsOneWidget);
    });

    testWidgets('SettingsPage renders 28-day reading rhythm heatmap strip', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final library = Library(prefs);
      await library.load();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SettingsPage(
              library: library,
              source: _StubSource(),
              web: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('me-reading-rhythm')), findsOneWidget);
      expect(find.textContaining('28'), findsWidgets);
    });
  });
}
