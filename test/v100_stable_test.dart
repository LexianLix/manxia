import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manxia/data/library.dart';
import 'package:manxia/data/manga_translator.dart';
import 'package:manxia/data/reading_profile.dart';
import 'package:manxia/ui/manga_translate_overlay.dart';
import 'package:manxia/ui/reader_surfaces.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<String> _solidDataUri(int w, int h, Color color) async {
  final rec = ui.PictureRecorder();
  final canvas = Canvas(
    rec,
    Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
  );
  canvas.drawRect(
    Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    Paint()..color = color,
  );
  final img = await rec.endRecording().toImage(w, h);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  return 'data:image/png;base64,${base64Encode(data!.buffer.asUint8List())}';
}

void main() {
  const seriesKey = '/test-frieren/';
  const targetLang = '简体中文';

  tearDown(() async {
    final svc = MangaTranslatorService.instance;
    svc.clearCache();
    await svc.clearGlossary(seriesKey);
  });

  test('Per-series glossary CRUD persists to SharedPreferences and injects into prompt', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final svc = MangaTranslatorService.instance;
    svc.attachPrefs(prefs);

    await svc.putGlossaryTerm(seriesKey, 'フリーレン', '芙莉莲');
    await svc.putGlossaryTerm(seriesKey, 'ヒンメル', '辛美尔');

    final terms = svc.glossaryForSeries(seriesKey);
    expect(terms, {'フリーレン': '芙莉莲', 'ヒンメル': '辛美尔'});

    // Verify JSON persisted to SharedPreferences
    final raw = prefs.getString('manxia.translation.glossary.v1');
    expect(raw, isNotNull);
    final decoded = jsonDecode(raw!) as Map<String, dynamic>;
    expect((decoded[seriesKey] as Map)['フリーレン'], '芙莉莲');

    // Verify rule #5 injected into vision prompt
    final promptWithGlossary = MangaTranslatorService.buildPrompt(
      targetLang,
      glossary: terms,
    );
    expect(promptWithGlossary, contains('5. Mandatory series glossary'));
    expect(promptWithGlossary, contains('フリーレン => 芙莉莲'));
    expect(promptWithGlossary, contains('ヒンメル => 辛美尔'));

    final promptWithoutGlossary = MangaTranslatorService.buildPrompt(targetLang);
    expect(promptWithoutGlossary, isNot(contains('Mandatory series glossary')));

    await svc.removeGlossaryTerm(seriesKey, 'ヒンメル');
    expect(svc.glossaryForSeries(seriesKey), {'フリーレン': '芙莉莲'});
  });

  test('updateBubbleTranslation overrides a single bubble and persists to disk cache', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final svc = MangaTranslatorService.instance;
    svc.attachPrefs(prefs);

    const url = 'https://example.com/ch1/p01.jpg';
    const b1 = TranslatedBubble(
      ymin: 0.10,
      xmin: 0.70,
      ymax: 0.35,
      xmax: 0.90,
      original: 'フリーレン、行くよ',
      translated: '弗里伦，出发吧',
    );
    const b2 = TranslatedBubble(
      ymin: 0.55,
      xmin: 0.15,
      ymax: 0.75,
      xmax: 0.40,
      original: 'うん',
      translated: '嗯',
    );

    await svc.putCachedResult(
      const MangaTranslationResult(
        url: url,
        targetLang: targetLang,
        bubbles: [b1, b2],
      ),
    );

    final updated = await svc.updateBubbleTranslation(
      url: url,
      targetLang: targetLang,
      target: b1,
      newTranslated: '芙莉莲，出发吧',
    );
    expect(updated, isNotNull);
    expect(updated!.bubbles, hasLength(2));
    expect(updated.bubbles[0].translated, '芙莉莲，出发吧');
    expect(updated.bubbles[1].translated, '嗯');

    final fromCache = svc.cached(url, targetLang);
    expect(fromCache?.bubbles[0].translated, '芙莉莲，出发吧');

    final diskRaw = prefs.getString('manxia.translation.cache.v1');
    expect(diskRaw, contains('芙莉莲，出发吧'));
  });

  test('translateChapterBatch skips cached pages, bounds concurrency, and supports cancel', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final svc = MangaTranslatorService.instance;
    svc.attachPrefs(prefs);

    final urls = [
      'https://example.com/ch2/p1.jpg',
      'https://example.com/ch2/p2.jpg',
      'https://example.com/ch2/p3.jpg',
      'https://example.com/ch2/p4.jpg',
      'https://example.com/ch2/p5.jpg',
    ];
    // Pre-cache p1
    await svc.putCachedResult(
      MangaTranslationResult(
        url: urls[0],
        targetLang: targetLang,
        bubbles: const [],
      ),
    );

    var active = 0;
    var maxActive = 0;
    final executed = <String>[];
    final updates = <ChapterBatchProgress>[];

    final doneProgress = await svc.translateChapterBatch(
      urls: urls,
      web: false,
      config: const MangaTranslatorConfig(apiKey: 'test-key'),
      concurrency: 2,
      onProgress: updates.add,
      pageRunner: (url) async {
        active++;
        if (active > maxActive) maxActive = active;
        executed.add(url);
        await Future<void>.delayed(const Duration(milliseconds: 12));
        active--;
        return MangaTranslationResult(
          url: url,
          targetLang: targetLang,
          bubbles: const [],
        );
      },
    );

    expect(executed, isNot(contains(urls[0])));
    expect(executed, hasLength(4));
    expect(maxActive, lessThanOrEqualTo(2));
    expect(doneProgress.done, 5);
    expect(doneProgress.total, 5);
    expect(doneProgress.cached, 1);
    expect(doneProgress.failed, 0);
    expect(doneProgress.cancelled, isFalse);
    expect(updates, isNotEmpty);

    // Verify mid-batch cancellation
    svc.clearCache();
    final token = ChapterBatchCancelToken();
    final cancelledRuns = <String>[];
    final cancelProgress = await svc.translateChapterBatch(
      urls: urls,
      web: false,
      config: const MangaTranslatorConfig(apiKey: 'test-key'),
      concurrency: 1,
      cancelToken: token,
      pageRunner: (url) async {
        cancelledRuns.add(url);
        if (cancelledRuns.length == 2) {
          token.cancel();
        }
        await Future<void>.delayed(const Duration(milliseconds: 5));
        return MangaTranslationResult(
          url: url,
          targetLang: targetLang,
          bubbles: const [],
        );
      },
    );
    expect(cancelProgress.cancelled, isTrue);
    expect(cancelledRuns.length, lessThan(urls.length));
  });

  test('PagedSurface.computeSpreadSlots handles coverShift and wide-page solo slots', () {
    // Cover solo + standard tankobon pairing
    expect(
      PagedSurface.computeSpreadSlots(
        count: 6,
        doublePage: true,
        coverShift: true,
      ),
      [
        [0],
        [1, 2],
        [3, 4],
        [5],
      ],
    );

    // No cover shift -> pair from page 0
    expect(
      PagedSurface.computeSpreadSlots(
        count: 5,
        doublePage: true,
        coverShift: false,
      ),
      [
        [0, 1],
        [2, 3],
        [4],
      ],
    );

    // Wide double-page spread on page 2 always gets a solo slot without splitting
    expect(
      PagedSurface.computeSpreadSlots(
        count: 6,
        doublePage: true,
        coverShift: true,
        widePages: const {2},
      ),
      [
        [0],
        [1],
        [2],
        [3, 4],
        [5],
      ],
    );

    // Single-page mode ignores coverShift
    expect(
      PagedSurface.computeSpreadSlots(
        count: 3,
        doublePage: false,
        coverShift: true,
      ),
      [
        [0],
        [1],
        [2],
      ],
    );
  });

  test('ReadingProfile and defaultReaderOptions include doublePageShift and bookGutter', () async {
    SharedPreferences.setMockInitialValues({});
    final library = Library(await SharedPreferences.getInstance());
    await library.load();
    addTearDown(library.dispose);

    final defaults = library.defaultReaderOptions();
    expect(defaults['doublePageShift'], isTrue);
    expect(defaults['bookGutter'], isTrue);

    final cleaned = ReadingProfile.clean({
      'doublePageShift': false,
      'bookGutter': false,
      'invalidToggle': 'ignored',
    });
    expect(cleaned['doublePageShift'], isFalse);
    expect(cleaned['bookGutter'], isFalse);
    expect(cleaned.containsKey('invalidToggle'), isFalse);
  });

  testWidgets('MangaGlossarySheet adds/removes terms and MangaTranslationOverlay exposes edit & glossary actions', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    MangaTranslatorService.instance.attachPrefs(prefs);

    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('zh', 'CN'),
        localizationsDelegates: [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: [Locale('zh', 'CN'), Locale('en')],
        home: Scaffold(
          body: MangaGlossarySheet(
            seriesKey: seriesKey,
            seriesTitle: '葬送的芙莉莲',
            initialSource: 'フリーレン',
            initialTarget: '芙莉莲',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('本书术语与人名词典'), findsOneWidget);
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();

    expect(find.text('フリーレン → 芙莉莲'), findsOneWidget);
    expect(
      MangaTranslatorService.instance.glossaryForSeries(seriesKey),
      {'フリーレン': '芙莉莲'},
    );

    // Now test MangaTranslationOverlay inspect toast actions
    TranslatedBubble? edited;
    TranslatedBubble? glossaried;
    const bubble = TranslatedBubble(
      ymin: 0.1,
      xmin: 0.2,
      ymax: 0.3,
      xmax: 0.5,
      original: 'ヒンメル',
      translated: '欣梅尔',
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
        home: Scaffold(
          body: MangaTranslationOverlay(
            result: const MangaTranslationResult(
              url: 'https://example.com/p1.jpg',
              targetLang: targetLang,
              bubbles: [bubble],
            ),
            displayMode: 'bubble',
            inspectedBubble: bubble,
            onToggleDisplayMode: () {},
            onClose: () {},
            onEditBubble: (b) => edited = b,
            onAddToGlossary: (b) => glossaried = b,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pump();
    expect(edited, same(bubble));

    await tester.tap(find.byIcon(Icons.menu_book_outlined));
    await tester.pump();
    expect(glossaried, same(bubble));
  });

  testWidgets('PagedSurface renders physical book spine gutter shadow on paired double-page spread', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late List<String> urls;
    await tester.runAsync(() async {
      final p0 = await _solidDataUri(120, 180, const Color(0xFFEAE4D8));
      final p1 = await _solidDataUri(120, 180, const Color(0xFFDCD5C7));
      urls = [p0, p1];
    });

    final control = ReaderControl();
    addTearDown(control.dispose);

    Widget buildSurface({required bool bookGutter}) => MaterialApp(
      home: Scaffold(
        body: PagedSurface(
          urls: urls,
          web: false,
          startPage: 0,
          control: control,
          onPosition: (_, _) {},
          doublePage: true,
          coverShift: false,
          bookGutter: bookGutter,
        ),
      ),
    );

    await tester.pumpWidget(buildSurface(bookGutter: true));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('book-spine-gutter')), findsOneWidget);

    await tester.pumpWidget(buildSurface(bookGutter: false));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('book-spine-gutter')), findsNothing);
  });
}
