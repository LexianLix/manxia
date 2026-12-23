import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:manxia/main.dart';
import 'package:manxia/data/appearance.dart';
import 'package:manxia/data/library.dart';
import 'package:manxia/ui/browse_chrome.dart';
import 'package:manxia/ui/plugins_page.dart';
import 'package:manxia/ui/personalization_settings.dart';
import 'package:manxia/ui/room_home.dart';

Future<Library> prepare(Map<String, dynamic> options) async {
  SharedPreferences.setMockInitialValues({});
  final library = Library(await SharedPreferences.getInstance());
  await library.load();
  library.options.addAll(options);
  return library;
}

void main() {
  test('wallpaper accents never tint the neutral reading surface', () {
    for (final dark in [false, true]) {
      expect(
        RoomAppearance.surface(Colors.green, dark),
        RoomAppearance.surface(Colors.deepPurple, dark),
      );
    }
  });
  testWidgets('default 3-tab bookroom uses gallery paper palette and opens Me hub', (
    tester,
  ) async {
    final library = (await tester.runAsync(() => prepare({})))!;
    await tester.pumpWidget(ManxiaApp(library: library));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<BrowseNavigation>(find.byType(BrowseNavigation))
          .destinations
          .map((d) => d.id),
      [0, 1, 3],
    );
    final scheme = Theme.of(
      tester.element(find.byType(Scaffold).first),
    ).colorScheme;
    expect(scheme.surface, const Color(0xffF8F8F6));
    expect(scheme.primary, const Color(0xffE5483F));
    expect(find.byType(RoomHome), findsOneWidget);
    expect(find.text('书库暂无漫画'), findsOneWidget);
    await tester.tap(find.byTooltip('我的'));
    await tester.pumpAndSettle();
    expect(find.text('阅读足迹与书签'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('夜间阅读室'),
      220,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('夜间阅读室'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    library.dispose();
  });
  testWidgets('a legacy plugin start tab and manual navigation remain valid', (
    tester,
  ) async {
    final library = (await tester.runAsync(() => prepare({'startTab': 5})))!;
    await tester.pumpWidget(ManxiaApp(library: library));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(PluginsPage), findsOneWidget);
    await tester.runAsync(
      () => library.setOption('navigation', [0, 1, 4, 5, 3]),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(navigationIds(library), [0, 1, 4, 5, 3]);
    await tester.pumpWidget(const SizedBox());
    library.dispose();
  });

  testWidgets('bookroom toggles cleanly between large covers and 3D spines', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final library = (await tester.runAsync(() async {
      final model = await prepare({});
      for (final comic in model.samples.take(3)) {
        await model.toggle(comic);
      }
      return model;
    }))!;
    await tester.pumpWidget(ManxiaApp(library: library));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('grid-shelf')), findsOneWidget);
    await tester.tap(find.text('3D 书脊'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cabinet-shelf')), findsOneWidget);
    await tester.tap(find.text('大封面'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('grid-shelf')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    library.dispose();
  });
}
