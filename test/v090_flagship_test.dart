import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:manxia/data/comic.dart';
import 'package:manxia/data/dm5_source.dart';
import 'package:manxia/data/highlight_clips.dart';
import 'package:manxia/data/library.dart';
import 'package:manxia/data/manga_translator.dart';
import 'package:manxia/data/opds_client.dart';
import 'package:manxia/main.dart';
import 'package:manxia/platform/blob_store.dart';
import 'package:manxia/ui/highlight_gallery_page.dart';
import 'package:manxia/ui/manga_translate_overlay.dart';
import 'package:manxia/ui/panel_detector.dart';
import 'package:manxia/ui/wifi_drop_page.dart';

Future<Uint8List> _sampleFramePng(Color a, Color b) async {
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec, const Rect.fromLTWH(0, 0, 320, 448));
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, 320, 448),
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, 0),
        const Offset(320, 448),
        [a, b],
      ),
  );
  canvas.drawCircle(
    const Offset(210, 140),
    88,
    Paint()..color = Colors.white.withValues(alpha: .22),
  );
  final img = await rec.endRecording().toImage(320, 448);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  return data!.buffer.asUint8List();
}

Future<void> _snap(WidgetTester tester, GlobalKey key, String name) async {
  final dir = Platform.environment['MANXIA_CAPTURE_DIR'];
  if (dir == null || dir.isEmpty) return;
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory(dir).create(recursive: true);
    await File('$dir/$name.png').writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  test('ComicPanelDetector splits 2x2 manga gutters in RTL and LTR order', () {
    const w = 200, h = 300;
    final rgba = Uint8List(w * h * 4);
    // Fill page with crisp white paper (250)
    rgba.fillRange(0, rgba.length, 250);
    void drawPanel(int x0, int y0, int x1, int y1) {
      for (var y = y0; y < y1; y++) {
        for (var x = x0; x < x1; x++) {
          final i = (y * w + x) * 4;
          rgba[i] = 40;
          rgba[i + 1] = 45;
          rgba[i + 2] = 55;
          rgba[i + 3] = 255;
        }
      }
    }

    drawPanel(12, 14, 92, 138); // top-left
    drawPanel(108, 14, 188, 138); // top-right
    drawPanel(12, 158, 92, 286); // bottom-left
    drawPanel(108, 158, 188, 286); // bottom-right

    final rtlPanels = ComicPanelDetector.detectFromRgba(rgba, w, h, rtl: true);
    expect(rtlPanels, hasLength(4));
    // First panel in Manga RTL must be top-right (left > 0.45, top < 0.2)
    expect(rtlPanels[0].left, greaterThan(0.45));
    expect(rtlPanels[1].left, lessThan(0.20));

    final ltrPanels = ComicPanelDetector.detectFromRgba(rgba, w, h, rtl: false);
    expect(ltrPanels, hasLength(4));
    expect(ltrPanels[0].left, lessThan(0.20));
    expect(ltrPanels[1].left, greaterThan(0.45));
  });

  test('OpdsClient parses Komga/OPDS 1.2 feed entries & acquisition links', () {
    const xml = '''<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <title>My Komga Library</title>
  <entry>
    <title>Frieren Vol. 1</title>
    <author><name>Kanehito Yamada</name></author>
    <link rel="http://opds-spec.org/acquisition" type="application/vnd.comicbook+zip" href="/api/v1/books/1/file"/>
  </entry>
  <entry>
    <title>Ongoing Series</title>
    <link rel="subsection" type="application/atom+xml;profile=opds-catalog" href="/opds/v1.2/series"/>
  </entry>
</feed>''';
    final feed = OpdsClient.parseFeed(
      xml,
      Uri.parse('http://192.168.1.10:25600/opds/v1.2/catalog'),
    );
    expect(feed.title, 'My Komga Library');
    expect(feed.entries, hasLength(2));
    expect(feed.entries[0].downloadable, isTrue);
    expect(
      feed.entries[0].acquisitionUrl,
      'http://192.168.1.10:25600/api/v1/books/1/file',
    );
    expect(feed.entries[1].navigable, isTrue);
  });

  test('TranslatedBubble detects vertical CJK balloons & HighlightClipStore persists', () async {
    const tallBubble = TranslatedBubble(
      ymin: 0.1,
      xmin: 0.75,
      ymax: 0.55,
      xmax: 0.90,
      original: 'おはよう',
      translated: '早安今天出发吧',
    );
    expect(tallBubble.preferVertical, isTrue);

    SharedPreferences.setMockInitialValues({});
    final library = Library(await SharedPreferences.getInstance());
    await library.load();
    final store = HighlightClipStore(store: MemoryBlobStore());
    final saved = await store.saveClip(
      library,
      comic: const Comic(path: '/frieren/', title: '葬送的芙莉莲', cover: ''),
      chapter: const Chapter('/ch-1/', '第 1 话'),
      page: 4,
      imageUrl: 'https://example.com/p5.jpg',
      pngBytes: Uint8List.fromList([137, 80, 78, 71, 1, 2, 3]),
      note: '流星雨之夜的名场面',
    );
    expect(HighlightClipStore.all(library), hasLength(1));
    expect((await store.readImage(saved.blobKey))?.length, 7);
    await store.deleteClip(library, saved);
    expect(HighlightClipStore.all(library), isEmpty);
    library.dispose();
  });

  testWidgets('v0.9.0 3D cloth spines, Highlight Gallery, Wi-Fi Drop/OPDS & vertical bubble showcase', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final clipBlob = MemoryBlobStore();
    final clipStore = HighlightClipStore(store: clipBlob);
    late Library library;
    final source = Dm5Source();
    addTearDown(source.close);

    await tester.runAsync(() async {
      await (FontLoader('ArchiveSerif')..addFont(
            rootBundle.load('assets/fonts/SourceHanSerifCN-Regular.otf'),
          ))
          .load();
      await (FontLoader('RoomSans')..addFont(
            rootBundle.load('assets/fonts/ManxiaSansSC-Regular.ttf'),
          ))
          .load();
      await (FontLoader(
        'MaterialIcons',
      )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();

      SharedPreferences.setMockInitialValues({});
      library = Library(await SharedPreferences.getInstance());
      await library.load();
      await library.setOption('tilt', false);
      await library.setOption('shelfPresentation', 'cabinet');

      for (final title in ['葬送的芙莉莲', '海街日记', '迷宫饭', '坂本日常', '虫师', '跃动青春']) {
        await library.toggle(
          Comic(path: '/spine-$title/', title: title, cover: ''),
        );
      }
      final png1 = await _sampleFramePng(
        const Color(0xff233A4D),
        const Color(0xff101C26),
      );
      final png2 = await _sampleFramePng(
        const Color(0xff8C4630),
        const Color(0xff30150E),
      );
      await clipStore.saveClip(
        library,
        comic: const Comic(path: '/spine-葬送的芙莉莲/', title: '葬送的芙莉莲', cover: ''),
        chapter: const Chapter('/ch-1/', '第 1 话 · 冒险的终点'),
        page: 11,
        imageUrl: '',
        pngBytes: png1,
        note: '五十年后的半世纪流星雨',
      );
      await clipStore.saveClip(
        library,
        comic: const Comic(path: '/spine-迷宫饭/', title: '迷宫饭', cover: ''),
        chapter: const Chapter('/ch-7/', '第 7 话 · 炎龙炖菜'),
        page: 6,
        imageUrl: '',
        pngBytes: png2,
        note: '吃饭是活下去的特权',
      );
    });

    final boundary = GlobalKey();
    // 1. Upgraded 3D Cloth & Foil Spines
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: ManxiaApp(library: library),
      ),
    );
    await tester.pumpAndSettle();
    await _snap(tester, boundary, 'v090_3d_cloth_spines');

    // 2. Highlight Clips Gallery
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('zh', 'CN'),
          supportedLocales: const [Locale('zh', 'CN')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: ThemeData(
            useMaterial3: true,
            fontFamily: 'RoomSans',
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xffE5483F),
              primary: const Color(0xffE5483F),
              surface: const Color(0xffF8F8F6),
            ),
          ),
          home: HighlightGalleryPage(
            library: library,
            source: source,
            web: false,
            store: clipStore,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('高光定格画廊'), findsOneWidget);
    expect(find.text('葬送的芙莉莲'), findsOneWidget);
    await _snap(tester, boundary, 'v090_highlight_gallery');

    // 3. Wi-Fi Drop & OPDS Private Library Hub
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('zh', 'CN'),
          supportedLocales: const [Locale('zh', 'CN')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: ThemeData(
            useMaterial3: true,
            fontFamily: 'RoomSans',
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xffE5483F),
              primary: const Color(0xffE5483F),
              surface: const Color(0xffF8F8F6),
            ),
          ),
          home: WifiDropAndOpdsPage(library: library),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Wi-Fi Drop 局域网传书'), findsOneWidget);
    expect(find.text('Komga / Kavita / OPDS 私有漫库'), findsOneWidget);
    await _snap(tester, boundary, 'v090_wifi_opds');

    // 4. Vertical Japanese CJK Bubble Overlay (1:1 image-rect aligned)
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: 'RoomSans'),
          home: Scaffold(
            backgroundColor: const Color(0xff14161A),
            body: Center(
              child: SizedBox(
                width: 340,
                height: 500,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        color: const Color(0xffECEAE2),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    const PageBubbleLayer(
                      imageRect: Rect.fromLTWH(0, 0, 340, 500),
                      bubbleColors: [Color(0xffFCFBF7), Color(0xff1A1A1E)],
                      result: MangaTranslationResult(
                        url: 'demo',
                        targetLang: '简体中文',
                        bubbles: [
                          TranslatedBubble(
                            ymin: 0.12,
                            xmin: 0.70,
                            ymax: 0.52,
                            xmax: 0.90,
                            original: 'おはよう、フェルン！',
                            translated: '早安菲伦今天出发吧',
                          ),
                          TranslatedBubble(
                            ymin: 0.64,
                            xmin: 0.12,
                            ymax: 0.80,
                            xmax: 0.62,
                            original: 'A long journey begins.',
                            translated: '漫长的旅途才刚刚开始。',
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _snap(tester, boundary, 'v090_vertical_bubble');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    library.dispose();
  });
}
