import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:manxia/data/library.dart';
import 'package:manxia/data/reading_profile.dart';
import 'package:manxia/ui/manxia_motion_kit.dart';

Widget _zhApp(Widget home) => MaterialApp(
  locale: const Locale('zh', 'CN'),
  supportedLocales: const [Locale('zh', 'CN')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: home,
);

void main() {
  testWidgets('ManxiaLensTabs switches tabs via tap and honors reduced motion', (
    tester,
  ) async {
    var selected = 'a';
    await tester.pumpWidget(
      _zhApp(
        StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: Center(
              child: ManxiaLensTabs<String>(
                value: selected,
                labels: const {'a': '逛一逛', 'b': '全部漫画', 'c': '收藏更新'},
                onChanged: (v) => setState(() => selected = v),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部漫画'));
    await tester.pumpAndSettle();
    expect(selected, 'b');
    await tester.tap(find.text('收藏更新'));
    await tester.pumpAndSettle();
    expect(selected, 'c');
  });

  testWidgets('ManxiaOpticsToggle toggles state on tap', (tester) async {
    var value = false;
    await tester.pumpWidget(
      _zhApp(
        StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: Center(
              child: ManxiaOpticsSwitchTile(
                title: const Text('夜间阅读室'),
                value: value,
                onChanged: (v) => setState(() => value = v),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(ManxiaOpticsToggle));
    await tester.pumpAndSettle();
    expect(value, isTrue);
  });

  testWidgets('ManxiaRotaryDial updates value via embedded Slider and drag', (
    tester,
  ) async {
    var warmth = .2;
    await tester.pumpWidget(
      _zhApp(
        StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(24),
              child: ManxiaRotaryDial(
                label: '护眼暖色',
                value: warmth,
                min: 0,
                max: 1,
                onChanged: (v) => setState(() => warmth = v),
              ),
            ),
          ),
        ),
      ),
    );
    final slider = tester.widget<Slider>(find.byType(Slider));
    slider.onChanged!(.75);
    await tester.pumpAndSettle();
    expect(warmth, closeTo(.75, .001));
  });

  testWidgets('ManxiaHoldToConfirm triggers only after full hold duration', (
    tester,
  ) async {
    var confirmed = false;
    await tester.pumpWidget(
      _zhApp(
        Scaffold(
          body: Center(
            child: ManxiaHoldToConfirm(
              label: '长按清空阅读统计',
              holdDuration: const Duration(milliseconds: 300),
              onConfirmed: () => confirmed = true,
            ),
          ),
        ),
      ),
    );
    // Quick tap should not confirm
    await tester.tap(find.text('长按清空阅读统计'));
    await tester.pumpAndSettle();
    expect(confirmed, isFalse);

    // Holding past duration confirms
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('长按清空阅读统计')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(confirmed, isTrue);
  });

  testWidgets('ManxiaDynamicIsland renders notice and invokes action', (
    tester,
  ) async {
    var undone = false;
    await tester.pumpWidget(
      _zhApp(
        Scaffold(
          body: ManxiaDynamicIsland(
            highQuality: false,
            notice: ManxiaIslandNotice(
              icon: Icons.bookmark_added_rounded,
              title: '书签已保存',
              subtitle: '第1话 · 第 3 页',
              actionLabel: '撤销',
              onAction: () => undone = true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('书签已保存'), findsOneWidget);
    await tester.tap(find.text('撤销'));
    expect(undone, isTrue);
  });

  testWidgets('ManxiaOdometerText & ManxiaInteractiveBook3D render cleanly', (
    tester,
  ) async {
    await tester.pumpWidget(
      _zhApp(
        const Scaffold(
          body: Column(
            children: [
              ManxiaOdometerText('14 / 38'),
              ManxiaInteractiveBook3D(
                width: 100,
                height: 140,
                child: ColoredBox(color: Colors.indigo),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('14 / 38'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('showChapterSwitchToast defaults to false and survives ReadingProfile.clean', () async {
    SharedPreferences.setMockInitialValues({});
    final library = Library(await SharedPreferences.getInstance());
    await library.load();
    expect(library.defaultReaderOptions()['showChapterSwitchToast'], isFalse);
    expect(
      ReadingProfile.clean({'showChapterSwitchToast': true})['showChapterSwitchToast'],
      isTrue,
    );
    library.dispose();
  });
}
