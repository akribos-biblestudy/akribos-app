import 'package:akribos_app/features/reader/verse_text.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'pen hover outlines the actual Strong word or raised note without opening it',
    (tester) async {
      final opened = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 350,
                child: VerseText(
                  selectable: false,
                  segments: const [
                    {'kind': 'w', 'text': 'Wort', 'strong': 'G3056'},
                    {'kind': 'note', 'marker': '*', 'text': 'Eine Anmerkung'},
                    ' und ',
                    {'kind': 'w', 'text': 'Ziel', 'strong': 'G5056'},
                  ],
                  onWord: (word, _) => opened.add(word['text'] as String),
                ),
              ),
            ),
          ),
        ),
      );
      final state = tester.state<VerseTextState>(find.byType(VerseText));
      final render = state.paragraph!;
      final originalText = render.text;
      final painter = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => paint.foregroundPainter)
          .whereType<VerseNotePainter>()
          .single;
      final plain = originalText.toPlainText(includeSemanticsLabels: false);
      Offset point(String text) {
        final start = plain.indexOf(text);
        final box = render
            .getBoxesForSelection(
              TextSelection(
                baseOffset: start,
                extentOffset: start + text.length,
              ),
            )
            .first;
        return render.localToGlobal(box.toRect().center);
      }

      String? hovered() {
        final target = painter.hovered!.value;
        return target == null
            ? null
            : plain.substring(target.start, target.end);
      }

      final pen = await tester.createGesture(kind: PointerDeviceKind.stylus);
      await pen.addPointer(location: Offset.zero);
      await pen.moveTo(point('Wort'));
      await tester.pump();
      expect(hovered(), 'Wort');

      final star = painter.rectangles(painter.notes.single).single;
      await pen.moveTo(
        render.localToGlobal(Offset(star.center.dx, star.top + .5)),
      );
      await tester.pump();
      expect(hovered(), '*');
      expect(find.text('Anmerkung'), findsNothing);
      expect(opened, isEmpty);

      await pen.moveTo(point('und'));
      await tester.pump();
      expect(hovered(), isNull);
      await pen.moveTo(point('Ziel'));
      await tester.pump();
      expect(hovered(), 'Ziel');
      expect(render.text, same(originalText));

      await pen.down(point('Ziel'));
      await tester.pump();
      expect(hovered(), isNull);
      await pen.up();
      await tester.pump();
      expect(opened, ['Ziel']);
      await pen.moveTo(point('Wort'));
      await pen.removePointer();
      await tester.pump();
      expect(hovered(), isNull);
    },
  );
}
