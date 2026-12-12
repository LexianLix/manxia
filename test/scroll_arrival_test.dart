import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manxia/ui/scroll_arrival.dart';

void main() {
  for (final reduced in [false, true]) {
    testWidgets(
      '120Hz scroll arrival renders directly inside RepaintBoundary without per-card Opacity saveLayer, reduced=$reduced',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(800, 600),
                disableAnimations: reduced,
              ),
              child: Scaffold(
                body: SingleChildScrollView(
                  controller: controller,
                  child: Column(
                    children: [
                      const SizedBox(height: 900),
                      ScrollArrival(
                        identity: 'scroll-$reduced',
                        child: const SizedBox(
                          width: 180,
                          height: 200,
                          child: Text('new comic'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(ScrollArrival),
            matching: find.byType(Opacity),
          ),
          findsNothing,
        );
        controller.jumpTo(700);
        await tester.pump();
        expect(find.text('new comic'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
