import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manxia/ui/room_motion.dart';

void main() {
  testWidgets(
    'ordinary routes use zero-saveLayer GPU slide, reverse smoothly and honor reduced motion',
    (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      var reduced = false;
      late StateSetter update;
      Widget page(String id) => Scaffold(
        key: ValueKey(id),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Text(id == 'home' ? '我的漫匣' : '阅读设置'),
          ),
        ),
      );
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (_, setState) {
            update = setState;
            return MaterialApp(
              navigatorKey: navigator,
              debugShowCheckedModeBanner: false,
              theme: ThemeData(
                pageTransitionsTheme: const PageTransitionsTheme(
                  builders: {TargetPlatform.android: RoomPageTransitions()},
                ),
              ),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(disableAnimations: reduced),
                child: child!,
              ),
              home: page('home'),
            );
          },
        ),
      );
      await tester.pumpAndSettle();

      void push() => navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => page('settings')),
      );
      push();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final home = find.byKey(const ValueKey('home'));
      final settings = find.byKey(const ValueKey('settings'));
      // Underlying route slides slightly left while entering route slides in from right.
      expect(tester.getTopLeft(home).dx, lessThan(0));
      expect(tester.getTopLeft(settings).dx, greaterThan(0));
      // Zero full-screen Opacity saveLayer over entering route!
      expect(
        find.ancestor(of: settings, matching: find.byType(Opacity)),
        findsNothing,
      );
      final dxBeforePop = tester.getTopLeft(settings).dx;
      navigator.currentState!.pop();
      await tester.pump();
      expect(tester.getTopLeft(settings).dx, closeTo(dxBeforePop, .5));
      await tester.pumpAndSettle();
      expect(settings, findsNothing);
      expect(tester.getTopLeft(home), Offset.zero);

      update(() => reduced = true);
      await tester.pump();
      push();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      expect(settings, findsOneWidget);
      expect(home, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
