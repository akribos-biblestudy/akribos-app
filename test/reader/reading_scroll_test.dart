import 'package:akribos_app/features/reader/reading_scroll.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'E-Ink reader bars slide to their edges and fade during a scroll',
    (tester) async {
      final focused = ValueNotifier(false);
      addTearDown(focused.dispose);
      const topKey = ValueKey('top-reader-bar');
      const bottomKey = ValueKey('bottom-reader-bar');
      const textKey = ValueKey('text-viewport');
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: ValueListenableBuilder(
            valueListenable: focused,
            builder: (_, focus, _) => Scaffold(
              body: Column(
                children: [
                  ReadingChrome(
                    visible: !focus,
                    child: const SizedBox(key: topKey, height: 54),
                  ),
                  Expanded(
                    child: ReadingScroll(
                      onFocusChanged: (value) => focused.value = value,
                      child: ListView(
                        key: textKey,
                        children: const [SizedBox(height: 1800)],
                      ),
                    ),
                  ),
                ],
              ),
              bottomNavigationBar: ReadingChrome(
                visible: !focus,
                alignment: Alignment.bottomCenter,
                child: const SizedBox(key: bottomKey, height: 62),
              ),
            ),
          ),
        ),
      );
      final top = find.byKey(topKey);
      final bottom = find.byKey(bottomKey);
      final scrollable = find.descendant(
        of: find.byKey(textKey),
        matching: find.byType(Scrollable),
      );
      final position = tester.state<ScrollableState>(scrollable).position;
      final initialTop = tester.getTopLeft(top).dy;
      final initialBottom = tester.getTopLeft(bottom).dy;
      await tester.drag(find.byKey(textKey), const Offset(0, -80));
      await tester.pump();
      expect(focused.value, isTrue);
      await tester.pump(const Duration(milliseconds: 90));
      expect(tester.getTopLeft(top).dy, lessThan(initialTop));
      expect(tester.getTopLeft(bottom).dy, greaterThan(initialBottom));
      for (final bar in [top, bottom]) {
        final fade = tester.widget<FadeTransition>(
          find.ancestor(of: bar, matching: find.byType(FadeTransition)).first,
        );
        expect(fade.opacity.value, inExclusiveRange(0, 1));
      }
      await tester.pumpAndSettle();
      expect(top, findsNothing);
      expect(bottom, findsNothing);
      expect(
        tester.state<ScrollableState>(scrollable).position,
        same(position),
      );
    },
  );
}
