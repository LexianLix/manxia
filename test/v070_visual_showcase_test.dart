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
import 'package:manxia/data/offline_library.dart';
import 'package:manxia/main.dart';
import 'package:manxia/platform/blob_store.dart';
import 'package:manxia/ui/detail_page.dart';

class _DemoSource extends Dm5Source {
  @override
  Future<ComicDetail> detail(Comic comic) async => ComicDetail(
    Comic(
      path: comic.path,
      title: comic.title,
      author: comic.author.isEmpty ? '山下和美' : comic.author,
      cover: comic.cover,
      tags: const ['治愈', '日常', '都市'],
      description: '在安静的旧书店与海风小巷之间，一本本单行本串联起几代人的日常与光阴。翻开书页，故事总在手边等你。',
    ),
    [for (var i = 36; i >= 1; i--) Chapter('/ch-$i/', '第 $i 话')],
  );
}

Future<Uint8List> _posterPng(
  Color a,
  Color b,
  Color accent,
  String stripeText,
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
    const Offset(190, 110),
    78,
    Paint()..color = accent.withValues(alpha: .35),
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(24, 230, 212, 92),
      const Radius.circular(14),
    ),
    Paint()..color = Colors.black.withValues(alpha: .28),
  );
  canvas.drawRect(
    const Rect.fromLTWH(24, 34, 68, 6),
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
  testWidgets('v0.7.0 minimalist 3-tab bookroom, 3D spine, detail & me hub', (
    tester,
  ) async {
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
      await (FontLoader('RoomSans')
            ..addFont(rootBundle.load('assets/fonts/ManxiaSansSC-Regular.ttf')))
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
          '海街日记',
          '吉田秋生',
          const Color(0xff2B4C65),
          const Color(0xff132230),
          const Color(0xffE49B5F),
        ),
        (
          '葬送的芙莉莲',
          '山田钟人',
          const Color(0xff4E5D78),
          const Color(0xff1E2638),
          const Color(0xffD4AF7A),
        ),
        (
          '异兽魔都',
          '林田球',
          const Color(0xff5C2C26),
          const Color(0xff1F1214),
          const Color(0xffE56B4E),
        ),
        (
          '虫师',
          '漆原友纪',
          const Color(0xff2E5245),
          const Color(0xff14241E),
          const Color(0xffB9D4A7),
        ),
      ];
      for (var i = 0; i < palettes.length; i++) {
        final p = palettes[i];
        final png = await _posterPng(p.$3, p.$4, p.$5, p.$1);
        await store.write('demo-cover-$i', png);
        final c = Comic(
          path: '/demo-$i/',
          title: p.$1,
          author: p.$2,
          cover: 'offline:demo-cover-$i',
          tags: const ['日漫', '治愈'],
        );
        books.add(c);
        await library.toggle(c);
      }
      await library.save(
        ReadingRecord(
          comic: books.first,
          chapterPath: '/ch-12/',
          chapterTitle: '第 12 话 · 夏日蝉鸣',
          page: 17,
          total: 32,
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      library.updates[books[1].path] = {'changed': true, 'latest': '第 136 话'};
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

    // 1. Unified Bookroom (Hero + Large Cover Grid)
    expect(find.text('正在阅读'), findsOneWidget);
    expect(find.text('继续阅读'), findsOneWidget);
    expect(find.text('我的藏书'), findsOneWidget);
    await _snap(tester, boundaryKey, 'v070_bookroom_covers');

    // 2. Switch to 3D Spine view in 1 tap
    await tester.tap(find.text('3D 书脊'));
    await tester.pumpAndSettle();
    await _snap(tester, boundaryKey, 'v070_bookroom_spines');

    // 3. Switch to Me ("我的") minimal hub
    await tester.tap(find.byTooltip('我的'));
    await tester.pumpAndSettle();
    expect(find.text('阅读足迹与书签'), findsOneWidget);
    expect(find.text('夜间阅读室'), findsOneWidget);
    await _snap(tester, boundaryKey, 'v070_me_hub');

    // 4. Immersive Full-Bleed Detail Page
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
              seedColor: const Color(0xff9E4735),
              primary: const Color(0xff9E4735),
              surface: const Color(0xffF7F4EE),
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
    await _snap(tester, boundaryKey, 'v070_detail_immersive');
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    library.dispose();
  });
}
