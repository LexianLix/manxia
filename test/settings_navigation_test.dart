import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:manxia/main.dart';
import 'package:manxia/data/library.dart';
import 'package:manxia/ui/settings_page.dart';
import 'package:manxia/ui/localized_text.dart';

void main() {
  for (final language in ['zh_CN', 'zh_TW', 'en']) {
    testWidgets(
      'minimalist Me hub and preferences survive rapid scroll and enlarged text: $language',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        late Library state;
        await tester.runAsync(() async {
          SharedPreferences.setMockInitialValues({});
          state = Library(await SharedPreferences.getInstance());
          await state.load();
          await state.setOption('startTab', 3);
          await state.setOption('language', language);
          await state.setOption('textScale', language == 'zh_CN' ? 1.0 : 1.5);
        });
        final locale = language == 'en'
            ? const Locale('en')
            : Locale('zh', language == 'zh_TW' ? 'TW' : 'CN');
        await tester.pumpWidget(ManxiaApp(library: state));
        await tester.pumpAndSettle();
        expect(find.byType(SettingsPage), findsOneWidget);
        expect(find.text(translate('AI 超分超清画质', locale)), findsOneWidget);
        final historyItem = find.text(translate('阅读足迹与书签', locale));
        await tester.scrollUntilVisible(historyItem, 180);
        expect(historyItem, findsOneWidget);
        final darkItem = find.text(translate('夜间阅读室', locale));
        await tester.scrollUntilVisible(darkItem, 180);
        expect(darkItem, findsOneWidget);
        await tester.drag(find.byType(ListView), const Offset(0, -240));
        await tester.pumpAndSettle();
        final appearanceItem = find.text(translate('外观与阅读偏好', locale));
        expect(appearanceItem, findsOneWidget);
        await tester.tap(appearanceItem);
        await tester.pumpAndSettle();
        expect(find.byType(SettingsSection), findsOneWidget);
        expect(find.text(translate('默认显示切章提示', locale)), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
