import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studienwerkstatt/main.dart' as app;
import 'package:studienwerkstatt/marking.dart';
import 'package:studienwerkstatt/plan_model.dart';

void main() {
  test(
    'plans preserve all chapters in order with each duration and weighting',
    () {
      for (var i = 0; i < 3; i++) {
        final p = Plan.preset(i);
        for (final weighted in [false, true]) {
          p.weighted = weighted;
          for (final unit in ['Tage', 'Wochen', 'Monate', 'Jahre']) {
            p.unit = unit;
            final all = p.sessions();
            expect(all.first.first, p.from);
            expect(all.last.last, p.to);
            for (var j = 1; j < all.length; j++) {
              expect(all[j].first, all[j - 1].last + 1);
              expect(all[j].day, greaterThan(all[j - 1].day));
            }
            final clone = Plan.imported(
              p.share(Uri.parse('https://example.test/')),
            )!;
            expect(clone.sessions(), all);
            expect(clone.done, isEmpty);
          }
        }
      }
    },
  );
  testWidgets(
    'word taps use the hit word instead of a merged paragraph button',
    (tester) async {
      app.main();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Wortmarkierung'));
      await tester.tap(find.byTooltip('Nächster Entwurf'));
      await tester.pumpAndSettle();
      // A semantic tap on the whole reader loses the pointer's actual position in Chromium.
      // The accessible endpoint controls provide the equivalent screen-reader interaction.
      final detector = tester.widget<GestureDetector>(
        find.descendant(
          of: find.byType(Marking),
          matching: find.byWidgetPredicate(
            (w) => w is GestureDetector && w.onLongPressStart != null,
          ),
        ),
      );
      expect(detector.excludeFromSemantics, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  for (final kind in [
    PointerDeviceKind.mouse,
    PointerDeviceKind.touch,
    PointerDeviceKind.stylus,
  ]) {
    testWidgets('whole-word selection across verses with ${kind.name}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(950, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      app.main();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Wortmarkierung'));
      await tester.pumpAndSettle();
      Offset at(int verse, int index) {
        final rich = find.byWidgetPredicate(
          (w) => w is RichText && w.text.toPlainText() == verses[verse],
        );
        final para = tester.renderObject<RenderParagraph>(rich);
        final char = words[verse]
            .take(index)
            .fold(0, (n, w) => n + w.length + 1);
        final box = para
            .getBoxesForSelection(
              TextSelection(
                baseOffset: char,
                extentOffset: char + words[verse][index].length,
              ),
            )
            .first;
        return para.localToGlobal(box.toRect().center);
      }

      final first = at(0, 3), last = at(1, 2);
      final stroke = await tester.startGesture(first, kind: kind);
      if (kind == PointerDeviceKind.touch) {
        await tester.pump(const Duration(milliseconds: 600));
      }
      await stroke.moveTo(last);
      await tester.pump();
      await stroke.up();
      await tester.pumpAndSettle();
      if (kind != PointerDeviceKind.stylus) {
        expect(
          find.text('1 Mo 1,1 · Wort 4 bis 1 Mo 1,2 · Wort 3 · 7 Wörter'),
          findsOneWidget,
        );
        await tester.tap(find.text('Übernehmen'));
        await tester.pumpAndSettle();
      }
      expect(find.text('1 Markierung'), findsOneWidget);
      await tester.tap(find.byTooltip('Rückgängig'));
      await tester.pumpAndSettle();
      expect(find.text('0 Markierungen'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
