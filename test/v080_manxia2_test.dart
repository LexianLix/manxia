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
import 'package:manxia/data/library.dart';
import 'package:manxia/data/manga_translator.dart';
import 'package:manxia/data/offline_library.dart';
import 'package:manxia/main.dart';
import 'package:manxia/platform/blob_store.dart';
import 'package:manxia/ui/ai_super_resolution.dart';
import 'package:manxia/ui/detail_page.dart';
import 'package:manxia/ui/manga_translate_overlay.dart';

class _DemoSource extends Dm5Source {
  @override
  Future<ComicDetail> detail(Comic comic) async => ComicDetail(
    Comic(
      path: comic.path,
      title: comic.title,
      author: comic.author.isEmpty ? '山田钟人 / 阿部司' : comic.author,
      cover: comic.cover,
      tags: const ['奇幻', '治愈', '冒险', '日漫'],
      description: '打倒魔王后的勇者小队各自告别，拥有千年寿命的精灵魔法使芙莉莲踏上重新认识人类心意的旅程。',
    ),
    [
      for (var i = 24; i >= 1; i--)
        Chapter('/ch-$i/', '第 $i 话 · 旅途的回响'),
    ],
  );
}

Future<Uint8List> _posterPng(
  Color a,
  Color b,
  Color accent,
) async {
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec, const Rect.fromLTWH(0, 0, 260, 364));
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, 260, 364),
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, 0),
        const Offset(260, 364),
        [a, b],
      ),
  );
  canvas.drawCircle(
    const Offset(185, 115),
    82,
    Paint()..color = accent.withValues(alpha: .42),
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(22, 240, 216, 86),
      const Radius.circular(14),
    ),
    Paint()..color = Colors.black.withValues(alpha: .26),
  );
  canvas.drawRect(
    const Rect.fromLTWH(22, 30, 64, 6),
    Paint()..color = accent,
  );
  final img = await rec.endRecording().toImage(260, 364);
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  return bytes!.buffer.asUint8List();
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
  test('SuperResMode & MangaTranslatorService JSON parsing', () {
    expect(SuperResMode.fromId('anime4k'), SuperResMode.anime4k);
    expect(SuperResMode.fromId('ink'), SuperResMode.ink);
    expect(SuperResMode.fromId('vivid'), SuperResMode.vivid);
    expect(SuperResMode.fromId('unknown'), SuperResMode.off);

    final raw = '''```json
    {"bubbles":[
      {"box":[120,620,260,920],"src":"おはよう！","zh":"早安！今天也要出发了。"},
      {"box":[0.45,0.10,0.60,0.42],"src":"Let's go!","zh":"我们走吧！"}
    ]}
    ```''';
    final bubbles = MangaTranslatorService.parseBubbles(raw);
    expect(bubbles, hasLength(2));
    expect(bubbles.first.ymin, closeTo(0.12, 0.001));
    expect(bubbles.first.xmax, closeTo(0.92, 0.001));
    expect(bubbles.first.translated, '早安！今天也要出发了。');
    expect(bubbles[1].translated, '我们走吧！');

    const cfg = MangaTranslatorConfig(
      provider: 'gemini',
      apiKey: 'test-key',
      autoTranslate: true,
    );
    final roundtrip = MangaTranslatorConfig.fromOptions({
      'translator': cfg.toJson(),
    });
    expect(roundtrip.configured, isTrue);
    expect(roundtrip.autoTranslate, isTrue);
    expect(roundtrip.effectiveModel, 'gemini-2.5-flash');
  });

  testWidgets(
    'v0.8.0 crisp light bookroom, fresh releases strip, detail list, me AI hub & translate overlay',
    (tester) async {
      tester.view.physicalSize = const Size(390 * 2, 844 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = MemoryBlobStore();
      late Library library;
      final books = <Comic>[];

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

        final palettes = [
          (
            '葬送的芙莉莲',
            '山田钟人',
            const Color(0xff3E5C84),
            const Color(0xff1A2840),
            const Color(0xffF0C87A),
          ),
          (
            '海街日记',
            '吉田秋生',
            const Color(0xff2B6B7F),
            const Color(0xff153442),
            const Color(0xffF2A663),
          ),
          (
            '迷宫饭',
            '九井谅子',
            const Color(0xff8E4A2E),
            const Color(0xff3D1E13),
            const Color(0xffF6C55B),
          ),
          (
            '坂本日常',
            '铃木祐斗',
            const Color(0xffD4483B),
            const Color(0xff521614),
            const Color(0xffFFD166),
          ),
          (
            '虫师',
            '漆原友纪',
            const Color(0xff2F6B54),
            const Color(0xff143025),
            const Color(0xffB9E2A8),
          ),
          (
            '跃动青春',
            '高松美咲',
            const Color(0xffE68263),
            const Color(0xff6B2D26),
            const Color(0xffFFE29A),
          ),
        ];
        for (var i = 0; i < palettes.length; i++) {
          final p = palettes[i];
          final png = await _posterPng(p.$3, p.$4, p.$5);
          await store.write('v080-cover-$i', png);
          final c = Comic(
            path: '/v080-$i/',
            title: p.$1,
            author: p.$2,
            cover: 'offline:v080-cover-$i',
            tags: const ['日漫', '人气'],
          );
          books.add(c);
          await library.toggle(c);
        }
        await library.save(
          ReadingRecord(
            comic: books.first,
            chapterPath: '/ch-3/',
            chapterTitle: '第 3 话 · 旅途的回响',
            page: 17,
            total: 32,
            updatedAt: DateTime.now().millisecondsSinceEpoch,
          ),
        );
        library.updates[books[1].path] = {'changed': true, 'latest': '第 138 话'};
        library.updates[books[3].path] = {'changed': true, 'latest': '第 192 话'};
      });

      final detailSource = _DemoSource();
      addTearDown(detailSource.close);
      final prevOffline = OfflineLibrary.instance;
      OfflineLibrary(library, detailSource, store: store);
      addTearDown(() => OfflineLibrary.instance = prevOffline);

      final boundaryKey = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: ManxiaApp(library: library),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Crisp Light Bookroom + Stories Fresh Releases Strip + Compact White Resume Card + 3-Col SliverGrid
      expect(find.byKey(const ValueKey('fresh-releases-strip')), findsOneWidget);
      expect(find.text('追更速递'), findsOneWidget);
      expect(find.text('正在阅读'), findsOneWidget);
      expect(find.text('我的藏书'), findsOneWidget);
      await _snap(tester, boundaryKey, 'v081_bookroom_light');

      // 2. Redesigned Crisp Light Discovery Page
      await tester.tap(find.byTooltip('发现'));
      await tester.pumpAndSettle();
      await _snap(tester, boundaryKey, 'v081_discovery_light');

      // 3. Me Hub with AI Super-Resolution & Real-Time Translation cards
      await tester.tap(find.byTooltip('我的'));
      await tester.pumpAndSettle();
      expect(find.text('AI 超分超清画质'), findsOneWidget);
      expect(find.text('外国漫画一键实时翻译'), findsOneWidget);
      await _snap(tester, boundaryKey, 'v081_me_ai_hub');

      // 3. Crisp Detail Page with Horizontal Header & Hardcover Horizontal Chapter List
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: MaterialApp(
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
                surfaceContainerLowest: const Color(0xffFFFFFF),
              ),
            ),
            home: DetailPage(
              comic: books.first,
              library: library,
              source: detailSource,
              web: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('上次看到'), findsOneWidget);
      await _snap(tester, boundaryKey, 'v081_detail_chapters');

      // 4. Manga Translation Bubble Overlay verification
      var mode = 'bubble';
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: MaterialApp(
            locale: const Locale('zh', 'CN'),
            supportedLocales: const [Locale('zh', 'CN')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: Scaffold(
              backgroundColor: const Color(0xff111512),
              body: Stack(
                fit: StackFit.expand,
                children: [
                  Container(color: const Color(0xff23262E)),
                  MangaTranslationOverlay(
                    result: const MangaTranslationResult(
                      url: 'demo',
                      targetLang: '简体中文',
                      bubbles: [
                        TranslatedBubble(
                          ymin: 0.14,
                          xmin: 0.56,
                          ymax: 0.28,
                          xmax: 0.90,
                          original: 'おはよう、フェルン！',
                          translated: '早安，菲伦！今天天气真好。',
                        ),
                        TranslatedBubble(
                          ymin: 0.42,
                          xmin: 0.10,
                          ymax: 0.56,
                          xmax: 0.48,
                          original: 'もう出発しますよ。',
                          translated: '芙莉莲大人，我们要出发了。',
                        ),
                      ],
                    ),
                    displayMode: mode,
                    onToggleDisplayMode: () => mode = 'panel',
                    onClose: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('早安，菲伦！今天天气真好。'), findsOneWidget);
      await _snap(tester, boundaryKey, 'v080_translate_overlay');

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      library.dispose();
    },
  );
}
