import 'package:akribos_app/core/api_client.dart';
import 'package:akribos_app/features/reader/reader_controller.dart';
import 'package:akribos_app/features/reader/reader_highlight_palette.dart';
import 'package:akribos_app/features/reader/reader_screen.dart';
import 'package:akribos_app/features/reader/reader_word_selection.dart';
import 'package:akribos_app/features/reader/verse_text.dart';
import 'package:akribos_app/features/search/search_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'native_reader_test.dart' show app, readerFixture;
import 'reader_selection_test.dart'
    show
        SelectionApi,
        expectDeselected,
        expectSelection,
        glyph,
        glyphRect,
        range,
        selectVerse;

Json mark(
  int verse, {
  int? endVerse,
  (int, int)? words,
  String resource = 'BIBLE0',
}) => {
  'verse': verse,
  'endVerse': endVerse ?? verse,
  if (words != null) ...{
    'resourceId': resource,
    'startWord': words.$1,
    'endWord': words.$2,
  },
  'styleId': 'yellow',
  'name': 'Verheißung',
  'color': '#facc15',
};

const blue = {'id': 'blue', 'name': 'Trost', 'color': '#1554fa'};

Json blueMark(int start, int end) => {
  ...mark(1, words: (start, end)),
  ...blue,
  'styleId': blue['id'],
};

void expectBands(WidgetTester tester, List<(int, int, String)> expected) {
  final passage = tester.widget<VerseText>(find.byType(VerseText).first);
  expect(
    passage.highlights.map((m) => (m['start'], m['end'], m['color'])),
    expected,
  );
  final painter = tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((w) => w.painter)
      .whereType<VerseMarkerPainter>()
      .first;
  expect(
    painter.ranges.map((m) => m.color),
    expected.map((r) => verseColor(r.$3)),
  );
  for (var i = 1; i < painter.ranges.length; i++) {
    expect(
      painter.ranges[i].start,
      greaterThanOrEqualTo(painter.ranges[i - 1].end),
    );
  }
}

Future<SelectionApi> openReader(
  WidgetTester tester, {
  bool flow = true,
  List<Json>? highlights,
  int? failAt,
  bool tablet = false,
  bool twoColors = false,
}) async {
  tester.view.physicalSize = tablet
      ? const Size(1024, 1150)
      : const Size(412, 915);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final data = readerFixture()..['versePerLine'] = !flow;
  if (twoColors) {
    data['highlightStyles'] = [...asMaps(data['highlightStyles']), blue];
  }
  final chapter = asMap(asMaps(data['columns']).first['initialChapter']);
  if (tablet) {
    final row = asMaps(asMap(chapter['chapter'])['rows']).first;
    final cell = asMaps(row['cells']).first;
    cell['heading'] = 'Überschrift';
    cell['segments'] = [
      'Am Anfang',
      {'kind': 'br'},
      'war das Wort.',
    ];
  }
  if (highlights != null) chapter['highlights'] = highlights;
  final api = SelectionApi(data, failAt: failAt);
  addTearDown(api.dispose);
  await tester.pumpWidget(app(api, const ReaderScreen(path: '/Joh1')));
  await tester.pumpAndSettle();
  return api;
}

Future<void> tapStrong(
  WidgetTester tester,
  Offset point, {
  int verse = 1,
}) async {
  await tester.tapAt(point);
  await tester.pumpAndSettle();
  expect(find.text('Lexikon · G26'), findsOneWidget);
  final study = tester.widget<LexiconStudy>(find.byType(LexiconStudy));
  final context = asMap(study.tab['studyContext']);
  expect(context['wordPosition'], 0);
  expect(asMap(context['reference'])['verse'], verse);
  await tester.tap(find.byTooltip('Lexikon schließen'));
  await tester.pumpAndSettle();
}

Future<void> dragWords(WidgetTester tester, Offset start, Offset end) async {
  final drag = await tester.startGesture(start);
  await tester.pump(const Duration(milliseconds: 600));
  await drag.moveTo(end);
  await tester.pump();
  await drag.up();
  await tester.pumpAndSettle();
}

// While the finger is down only the overlay knows about the prospective range.
// Check the actual grip positions before the action bar takes over on release.
Future<void> holdAndCheckPreview(
  WidgetTester tester,
  Offset point, {
  required Rect first,
  required Rect last,
}) async {
  final hold = await tester.startGesture(point);
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pumpAndSettle();
  final start = tester.getCenter(find.byKey(const ValueKey('word-leading')));
  final end = tester.getCenter(find.byKey(const ValueKey('word-trailing')));
  expect(start.dx, closeTo(first.left, 1));
  expect(start.dy, lessThan(first.center.dy));
  expect(end.dx, closeTo(last.right, 1));
  expect(end.dy, greaterThan(last.center.dy));
  expect(find.byType(ReaderHighlightPalette), findsNothing);
  await hold.up();
  await tester.pumpAndSettle();
}

Future<void> moveGrip(
  WidgetTester tester,
  Offset target, {
  required bool leading,
}) async {
  final grip = find.byKey(ValueKey(leading ? 'word-leading' : 'word-trailing'));
  final drag = await tester.startGesture(tester.getCenter(grip));
  // Drag the dot; its stem, rather than the centre of the finger, meets the word.
  await drag.moveTo(target + Offset(0, leading ? -21 : 21));
  await tester.pump();
  await drag.up();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'the leading grip stays clear of the floating toolbar and drags along the first line',
    (tester) async {
      final api = SelectionApi(readerFixture()..['versePerLine'] = true);
      addTearDown(api.dispose);
      final controller = ReaderController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        app(api, ReaderScreen(path: '/Joh1', controller: controller)),
      );
      await tester.pumpAndSettle();
      final finder = find.byType(ReaderWordSelector);
      final selector = tester.widget<ReaderWordSelector>(finder);
      expect(selector.topInset, greaterThan(0));
      final toolbarBottom = tester.getTopLeft(finder).dy + selector.topInset;
      selector.scroll.jumpTo(
        selector.scroll.offset +
            glyph(tester, 'Ein', 2).dy -
            toolbarBottom -
            14,
      );
      await tester.pumpAndSettle();
      final first = glyph(tester, 'Ein', 2);
      await tester.longPressAt(first);
      await tester.pumpAndSettle();
      final grip = tester.getRect(find.byKey(const ValueKey('word-leading')));
      expect(grip.top, greaterThanOrEqualTo(toolbarBottom));
      final drag = await tester.startGesture(grip.center);
      await drag.moveTo(
        glyph(tester, 'mit', 2) + Offset(0, grip.center.dy - first.dy),
      );
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      expect(range(tester)?.first, (verse: 2, index: 3));
      expect(range(tester)?.last, (verse: 2, index: 10));
      expect(api.actions, isEmpty);
    },
  );

  for (final partial in [true, false]) {
    testWidgets(
      'short lines, margins and headings dismiss the selection without deleting marks, partial=$partial',
      (tester) async {
        final api = await openReader(tester, tablet: true);
        for (final target in ['line', 'margin', 'heading', 'chapter']) {
          final at = glyph(tester, 'Am', 1);
          if (partial) {
            await dragWords(tester, at, glyph(tester, 'Anfang', 1));
            expect(find.text('Johannes 1,1 (Auszug)'), findsOneWidget);
          } else {
            await tester.longPressAt(at);
            await tester.pumpAndSettle();
            expect(find.text('Johannes 1,1'), findsOneWidget);
          }
          final point = switch (target) {
            'line' => Offset(700, at.dy),
            'margin' => Offset(6, at.dy),
            'heading' => tester.getCenter(find.text('Überschrift')),
            _ => tester.getCenter(find.text('Johannes 1')),
          };
          await tester.tapAt(point);
          await tester.pumpAndSettle();
          expect(
            find.byTooltip('Auswahl aufheben'),
            findsNothing,
            reason: target,
          );
          expect(range(tester), isNull, reason: target);
          expect(api.actions, isEmpty);
        }
      },
    );
  }

  testWidgets(
    'taps outside an excerpt dismiss it without opening Strong until the next tap',
    (tester) async {
      await openReader(tester);
      for (final other in ['mit', 'Liebe']) {
        await dragWords(
          tester,
          glyph(tester, 'Hoffnung', 1),
          glyph(tester, 'neuen', 1),
        );
        expect(find.text('Johannes 1,1 (Auszug)'), findsOneWidget);
        await tester.tapAt(glyph(tester, other, 1));
        await tester.pumpAndSettle();
        expect(find.byType(LexiconStudy), findsNothing);
        expectDeselected(tester);
      }
      await tapStrong(tester, glyph(tester, 'Liebe', 1));
    },
  );

  testWidgets(
    'a tap on another verse dismisses an excerpt and cannot create a gap',
    (tester) async {
      final api = await openReader(tester);
      for (final number in [true, false]) {
        await dragWords(
          tester,
          glyph(tester, 'mit', 1),
          glyph(tester, 'Hoffnung', 1),
        );
        if (number) {
          await selectVerse(tester, 2, flow: true);
        } else {
          await tester.tapAt(glyph(tester, 'Hoffnung', 2));
          await tester.pumpAndSettle();
        }
        expectDeselected(tester);
      }
      await selectVerse(tester, 1, flow: true);
      await selectVerse(tester, 2, flow: true);
      await selectVerse(tester, 3, flow: true);
      expectSelection(
        tester,
        (verse: 1, index: 0),
        (verse: 3, index: 10),
        'Johannes 1,1–3',
      );
      await selectVerse(tester, 2, flow: true);
      expectDeselected(tester);
      expect(api.actions, isEmpty);
    },
  );

  for (final note in [false, true]) {
    Future<void> saveSelection(WidgetTester tester) async {
      await tester.tap(
        find.byTooltip(note ? 'Notiz zur Auswahl' : 'Auswahl zu Sammlungen'),
      );
      await tester.pumpAndSettle();
      if (!note) {
        await tester.tap(find.text('Neue Sammlung mit diesen Versen'));
        await tester.pumpAndSettle();
      }
      await tester.enterText(find.byType(TextField), 'Eine Auswahl');
      await tester.tap(find.text('Übernehmen'));
      await tester.pumpAndSettle();
    }

    testWidgets(
      'both verses of an excerpt are used when creating a ${note ? 'note' : 'collection'}',
      (tester) async {
        final api = await openReader(tester);
        await dragWords(
          tester,
          glyph(tester, 'Hoffnung', 1),
          glyph(tester, 'längerer', 2),
        );
        await saveSelection(tester);
        expect(
          api.actions.map((a) => a['action']),
          note ? ['create', 'addPassage'] : ['addToList', 'addToList'],
        );
        expect(
          api.actions.map(
            (a) => asMap(a['fields'])[note ? 'passage' : 'reference'],
          ),
          ['Joh1,1', 'Joh1,2'],
        );
        expect(find.byType(ReaderHighlightPalette), findsNothing);
        expect(range(tester), isNull);
      },
    );

    testWidgets(
      'a failed second ${note ? 'note' : 'collection'} write leaves only the pending words selected',
      (tester) async {
        final api = await openReader(tester, failAt: 2);
        await dragWords(
          tester,
          glyph(tester, 'Hoffnung', 1),
          glyph(tester, note ? 'Hoffnung' : 'Tag.', 2),
        );
        await saveSelection(tester);
        expect(
          find.textContaining(
            note ? '1 von 2 Stellen bestätigt' : '1 von 2 Versen bestätigt',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Schließen'));
        await tester.pumpAndSettle();
        expect(api.actions, hasLength(2));
        expectSelection(
          tester,
          (verse: 2, index: 0),
          (verse: 2, index: note ? 6 : 10),
          note ? 'Johannes 1,2 (Auszug)' : 'Johannes 1,2',
          excerpt: note,
        );
      },
    );
  }

  test(
    'sharing an excerpt omits verse numbers, footnotes and adjacent words',
    () {
      final words = ReaderWordRange(
        43,
        3,
        (verse: 16, index: 1),
        (verse: 17, index: 1),
      );
      final text = words.shareText(
        [
          {
            'verse': 16,
            'segments': [
              'das ',
              {'kind': 'w', 'text': 'ewige', 'strong': 'G123'},
              ' Leben',
              {'kind': 'note', 'marker': '*', 'text': 'Fußnote'},
              ' habe.',
            ],
          },
          {
            'verse': 17,
            'segments': ['Denn Gott hat'],
          },
        ],
        'Johannes 3,16–17 (Auszug)',
        Uri.parse('https://example.test'),
      );
      expect(
        text,
        'ewige Leben habe. Denn Gott (Johannes 3,16–17 (Auszug))\nhttps://example.test/Joh3,16-17',
      );
    },
  );

  testWidgets('exact full verse boundaries keep the whole verse action', (
    tester,
  ) async {
    final api = await openReader(tester);
    await dragWords(tester, glyph(tester, 'Ein', 1), glyph(tester, 'Tag.', 1));
    expectSelection(
      tester,
      (verse: 1, index: 0),
      (verse: 1, index: 10),
      'Johannes 1,1',
    );
    await tester.tap(find.byTooltip('Verheißung'));
    await tester.pumpAndSettle();
    expect(api.actions.single['action'], 'removeHighlight');
    expect(asMap(api.actions.single['fields']), {'reference': 'Joh1,1'});
  });
  for (final flow in [true, false]) {
    testWidgets(
      'a stationary hold previews the whole verse and both grips can shorten and extend it, flow=$flow',
      (tester) async {
        final api = await openReader(tester, flow: flow);
        await holdAndCheckPreview(
          tester,
          glyph(tester, 'Hoffnung', 2),
          first: glyphRect(tester, 'Ein', 2),
          last: glyphRect(tester, 'Tag.', 2),
        );
        expectSelection(
          tester,
          (verse: 2, index: 0),
          (verse: 2, index: 10),
          'Johannes 1,2',
        );
        await moveGrip(tester, glyph(tester, 'mit', 2), leading: true);
        expectSelection(
          tester,
          (verse: 2, index: 3),
          (verse: 2, index: 10),
          'Johannes 1,2 (Auszug)',
          excerpt: true,
        );
        await moveGrip(tester, glyph(tester, 'Hoffnung', 2), leading: false);
        expectSelection(
          tester,
          (verse: 2, index: 3),
          (verse: 2, index: 6),
          'Johannes 1,2 (Auszug)',
          excerpt: true,
        );
        await moveGrip(tester, glyph(tester, 'Ein', 2), leading: true);
        await moveGrip(tester, glyph(tester, 'Tag.', 3), leading: false);
        expectSelection(
          tester,
          (verse: 2, index: 0),
          (verse: 3, index: 10),
          'Johannes 1,2–3',
        );
        expect(api.actions, isEmpty);
        await tester.tap(find.byTooltip('Verheißung'));
        await tester.pumpAndSettle();
        expect(api.actions.map((a) => a['action']), [
          'setHighlight',
          'setHighlight',
        ]);
        expect(api.actions.map((a) => asMap(a['fields'])), [
          {'reference': 'Joh1,2', 'styleId': 'yellow'},
          {'reference': 'Joh1,3', 'styleId': 'yellow'},
        ]);
      },
    );

    testWidgets(
      'extending the opposite grip preserves the exact excerpt when saving, flow=$flow',
      (tester) async {
        final api = await openReader(tester, flow: flow);
        await selectVerse(tester, 2, longPress: true, flow: flow);
        await moveGrip(tester, glyph(tester, 'Liebe', 2), leading: flow);
        await moveGrip(
          tester,
          flow ? glyph(tester, 'Tag.', 3) : glyph(tester, 'Ein', 1),
          leading: !flow,
        );
        final firstVerse = flow ? 2 : 1;
        final lastVerse = firstVerse + 1;
        expectSelection(
          tester,
          (verse: firstVerse, index: flow ? 4 : 0),
          (verse: lastVerse, index: flow ? 10 : 4),
          'Johannes 1,$firstVerse–$lastVerse (Auszug)',
          excerpt: true,
        );
        await tester.tap(find.byTooltip('Verheißung'));
        await tester.pumpAndSettle();
        expect(api.actions.single['action'], 'setHighlight');
        expect(asMap(api.actions.single['fields']), {
          'reference': 'Joh1,$firstVerse',
          'resourceId': 'BIBLE0',
          'styleId': 'yellow',
          'startWord': flow ? 4 : 0,
          'endWord': flow ? 10 : 4,
          'endVerse': lastVerse,
        });
        expectDeselected(tester);
      },
    );

    testWidgets(
      'Strong taps extend and trim a whole-verse selection without opening the lexicon, flow=$flow',
      (tester) async {
        final api = await openReader(tester, flow: flow);
        await selectVerse(tester, 2, longPress: true, flow: flow);
        for (final (verse, first, last) in [(3, 2, 3), (1, 1, 3), (3, 1, 2)]) {
          await tester.tapAt(glyph(tester, 'Liebe', verse));
          await tester.pumpAndSettle();
          expect(find.byType(LexiconStudy), findsNothing);
          expectSelection(
            tester,
            (verse: first, index: 0),
            (verse: last, index: 10),
            'Johannes 1,$first–$last',
          );
        }
        expect(api.actions, isEmpty);
      },
    );

    testWidgets(
      'short tap opens Strong, long press selects whole words in both directions, flow=$flow',
      (tester) async {
        final api = await openReader(tester, flow: flow);
        await tapStrong(tester, glyph(tester, 'Liebe', 1));
        expect(range(tester), isNull);
        final start = glyph(tester, 'Liebe', 1);
        final end = glyph(tester, 'längerer', 2);
        final drag = await tester.startGesture(flow ? start : end);
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pumpAndSettle();
        expect(find.byType(ReaderHighlightPalette), findsNothing);
        await drag.moveTo(flow ? end : start);
        await drag.up();
        await tester.pumpAndSettle();
        expect(range(tester)?.first, (verse: 1, index: 4));
        expect(range(tester)?.last, (verse: 2, index: 1));
        expect(find.byType(LexiconStudy), findsNothing);
        expect(find.textContaining('Wörter'), findsNothing);
        expect(find.text('Johannes 1,1–2 (Auszug)'), findsOneWidget);
        expect(find.byTooltip('Auswahl teilen'), findsOneWidget);
        expect(find.byTooltip('Auswahl zu Sammlungen'), findsOneWidget);
        expect(find.byTooltip('Notiz zur Auswahl'), findsOneWidget);
        expect(api.actions, isEmpty);
        await tester.tap(find.byTooltip('Verheißung'));
        await tester.pumpAndSettle();
        final action = api.actions.single;
        expect(action['action'], 'setHighlight');
        expect(asMap(action['fields']), {
          'styleId': 'yellow',
          'resourceId': 'BIBLE0',
          'reference': 'Joh1,1',
          'startWord': 4,
          'endWord': 1,
          'endVerse': 2,
        });
        expect(range(tester), isNull);
        await tapStrong(tester, glyph(tester, 'Liebe', 1));
      },
    );
  }

  for (final excerpt in [false, true]) {
    testWidgets(
      'adjacent chapters form one visual range but save independently, excerpt=$excerpt',
      (tester) async {
        tester.view.physicalSize = const Size(500, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final fixture = readerFixture();
        final first = asMap(
          asMaps(fixture['columns']).single['initialChapter'],
        );
        final next = {
          ...first,
          'reference': {'book': 43, 'chapter': 2},
          'fullTitle': 'Johannes 2',
          'highlights': [],
          'chapter': {
            'rows': asMaps(asMap(first['chapter'])['rows']).take(3).toList(),
          },
          'navigation': {
            'previous': {'book': 43, 'chapter': 1},
          },
        };
        first['navigation'] = {'next': next['reference']};
        const nextPath = '/api/reader/43/2?resource=BIBLE0';
        final api = SelectionApi(fixture)..getResponses[nextPath] = next;
        addTearDown(api.dispose);
        await tester.pumpWidget(app(api, const ReaderScreen(path: '/Joh1')));
        await tester.pumpAndSettle();
        final reader = find.byType(CustomScrollView);
        final scroll = tester.widget<CustomScrollView>(reader).controller!;
        await tester.drag(reader, Offset(0, -scroll.position.maxScrollExtent));
        await tester.pumpAndSettle();
        expect(api.reads, contains(nextPath));
        scroll.jumpTo(scroll.position.maxScrollExtent);
        await tester.pumpAndSettle();

        if (excerpt) {
          await dragWords(
            tester,
            glyph(tester, 'Liebe', 30),
            glyph(tester, 'Hoffnung', 1),
          );
        } else {
          await selectVerse(tester, 30, longPress: true);
          await selectVerse(tester, 1);
        }
        final selected = range(tester)!;
        expect(selected.spansChapters, isTrue);
        expect(selected.sameChapter(asMap(first['reference'])), isTrue);
        expect(selected.endsIn(asMap(next['reference'])), isTrue);
        expect(selected.first, (verse: 30, index: excerpt ? 4 : 0));
        expect(selected.last, (verse: 1, index: excerpt ? 6 : 10));
        expect(() => selected.fields('BIBLE0'), throwsStateError);
        await tester.tap(find.byTooltip('Verheißung'));
        await tester.pumpAndSettle();
        expect(api.actions.map((a) => asMap(a['fields'])), [
          {
            'reference': 'Joh1,30',
            'styleId': 'yellow',
            if (excerpt) ...{
              'resourceId': 'BIBLE0',
              'startWord': 4,
              'endWord': 10,
            },
          },
          {
            'reference': 'Joh2,1',
            'styleId': 'yellow',
            if (excerpt) ...{
              'resourceId': 'BIBLE0',
              'startWord': 0,
              'endWord': 6,
            },
          },
        ]);
      },
    );
  }

  testWidgets(
    'a Strong tap inside an excerpt leaves both selection grips usable',
    (tester) async {
      final api = await openReader(tester);
      await tester.longPressAt(glyph(tester, 'Liebe', 1));
      await tester.pumpAndSettle();
      expectSelection(
        tester,
        (verse: 1, index: 0),
        (verse: 1, index: 10),
        'Johannes 1,1',
      );
      await tester.longPressAt(glyph(tester, 'Liebe', 1));
      await tester.pumpAndSettle();
      expect(find.text('Johannes 1,1 (Auszug)'), findsOneWidget);
      expect(range(tester)?.first, (verse: 1, index: 4));
      expect(range(tester)?.last, (verse: 1, index: 4));
      await tester.tapAt(glyph(tester, 'Liebe', 1));
      await tester.pumpAndSettle();
      expect(find.byType(LexiconStudy), findsNothing);
      await moveGrip(tester, glyph(tester, 'Hoffnung', 2), leading: false);
      expect(range(tester)?.last, (verse: 2, index: 6));
      await moveGrip(tester, glyph(tester, 'mit', 1), leading: true);
      expectSelection(
        tester,
        (verse: 1, index: 3),
        (verse: 2, index: 6),
        'Johannes 1,1–2 (Auszug)',
        excerpt: true,
      );
      await tester.tap(find.byTooltip('Auswahl aufheben'));
      await tester.pumpAndSettle();
      expect(range(tester), isNull);
      expect(api.actions, isEmpty);
    },
  );

  testWidgets(
    'overwriting a whole verse splits its color and erasing the middle leaves a gap',
    (tester) async {
      final api = await openReader(tester, twoColors: true);
      final left = mark(1, words: (0, 2));
      final right = mark(1, words: (7, 10));
      api.resolvedHighlights.addAll([
        [left, blueMark(3, 6), right],
        [left, right],
      ]);
      await selectVerse(tester, 1, longPress: true, flow: true);
      await moveGrip(tester, glyph(tester, 'mit', 1), leading: true);
      await moveGrip(tester, glyph(tester, 'Hoffnung', 1), leading: false);
      expectSelection(
        tester,
        (verse: 1, index: 3),
        (verse: 1, index: 6),
        'Johannes 1,1 (Auszug)',
        excerpt: true,
      );
      await tester.tap(find.byTooltip('Trost'));
      await tester.pumpAndSettle();
      const target = {
        'resourceId': 'BIBLE0',
        'reference': 'Joh1,1',
        'startWord': 3,
        'endWord': 6,
      };
      expect(api.actions.single['action'], 'setHighlight');
      expect(asMap(api.actions.single['fields']), {
        ...target,
        'styleId': 'blue',
      });
      expectDeselected(tester);
      expectBands(tester, [
        (0, 2, '#facc15'),
        (3, 6, '#1554fa'),
        (7, 10, '#facc15'),
      ]);
      await holdAndCheckPreview(
        tester,
        glyph(tester, 'Liebe', 1),
        first: glyphRect(tester, 'mit', 1),
        last: glyphRect(tester, 'Hoffnung', 1),
      );
      expectSelection(
        tester,
        (verse: 1, index: 3),
        (verse: 1, index: 6),
        'Johannes 1,1 (Auszug)',
        excerpt: true,
      );
      await tester.tap(find.byTooltip('Markierung entfernen'));
      await tester.pumpAndSettle();
      expect(api.actions.last['action'], 'removeHighlight');
      expect(asMap(api.actions.last['fields']), target);
      expectBands(tester, [(0, 2, '#facc15'), (7, 10, '#facc15')]);
      await tester.longPressAt(glyph(tester, 'Liebe', 1));
      await tester.pumpAndSettle();
      expectSelection(
        tester,
        (verse: 1, index: 0),
        (verse: 1, index: 10),
        'Johannes 1,1',
      );
      expect(
        tester
            .widget<ReaderHighlightPalette>(find.byType(ReaderHighlightPalette))
            .activeStyleId,
        isNull,
      );
    },
  );

  testWidgets(
    'a rejoined translation-local full verse retains its bounds on recolor and erase',
    (tester) async {
      final api = await openReader(
        tester,
        highlights: [mark(1, words: (0, 10))],
        twoColors: true,
      );
      const target = {
        'resourceId': 'BIBLE0',
        'reference': 'Joh1,1',
        'startWord': 0,
        'endWord': 10,
      };
      for (final style in ['yellow', 'blue']) {
        await tester.longPressAt(glyph(tester, 'Liebe', 1));
        await tester.pumpAndSettle();
        expectSelection(
          tester,
          (verse: 1, index: 0),
          (verse: 1, index: 10),
          'Johannes 1,1',
          fullWordMark: true,
        );
        expect(
          tester
              .widget<ReaderHighlightPalette>(
                find.byType(ReaderHighlightPalette),
              )
              .activeStyleId,
          style,
        );
        await tester.tap(
          find.byTooltip(style == 'yellow' ? 'Trost' : 'Markierung entfernen'),
        );
        await tester.pumpAndSettle();
        expectDeselected(tester);
      }
      expect(api.actions.map((a) => a['action']), [
        'setHighlight',
        'removeHighlight',
      ]);
      expect(api.actions.map((a) => a['fields']), [
        {...target, 'styleId': 'blue'},
        target,
      ]);
      expectBands(tester, []);
    },
  );

  testWidgets(
    'legacy stacked colors paint once per word and agree with the hold target',
    (tester) async {
      final api = await openReader(
        tester,
        highlights: [
          mark(1),
          mark(1),
          blueMark(3, 6),
          mark(1, words: (4, 4)),
        ],
        twoColors: true,
      );
      expectBands(tester, [
        (0, 2, '#facc15'),
        (3, 3, '#1554fa'),
        (4, 4, '#facc15'),
        (5, 6, '#1554fa'),
        (7, 10, '#facc15'),
      ]);
      await tester.longPressAt(glyph(tester, 'Liebe', 1));
      await tester.pumpAndSettle();
      expectSelection(
        tester,
        (verse: 1, index: 4),
        (verse: 1, index: 4),
        'Johannes 1,1 (Auszug)',
        excerpt: true,
      );
      expect(api.actions, isEmpty);
    },
  );

  for (final extend in [false, true]) {
    testWidgets(
      'a stored full-width word range remains a whole selection with its original deletion target, extend=$extend',
      (tester) async {
        final api = await openReader(
          tester,
          highlights: [mark(1, endVerse: 2, words: (0, 10))],
        );
        if (extend) await selectVerse(tester, 1, flow: true);
        await tester.longPressAt(glyph(tester, 'Hoffnung', 1));
        await tester.pumpAndSettle();
        expectSelection(
          tester,
          (verse: 1, index: 0),
          (verse: 2, index: 10),
          'Johannes 1,1–2',
          fullWordMark: true,
        );
        expect(
          tester
              .widget<ReaderHighlightPalette>(
                find.byType(ReaderHighlightPalette),
              )
              .activeStyleId,
          'yellow',
        );
        if (extend) {
          await selectVerse(tester, 3, flow: true);
          expectSelection(
            tester,
            (verse: 1, index: 0),
            (verse: 3, index: 10),
            'Johannes 1,1–3',
          );
          expect(api.actions, isEmpty);
          return;
        }
        await tester.tap(find.byTooltip('Verheißung'));
        await tester.pumpAndSettle();
        expect(api.actions.single['action'], 'removeHighlight');
        expect(asMap(api.actions.single['fields']), {
          'resourceId': 'BIBLE0',
          'reference': 'Joh1,1',
          'startWord': 0,
          'endWord': 10,
          'endVerse': 2,
        });
      },
    );
  }

  for (final flow in [true, false]) {
    testWidgets(
      'the first hold on a saved passage previews and reopens its exact range, flow=$flow',
      (tester) async {
        final api = await openReader(
          tester,
          flow: flow,
          highlights: [mark(1, endVerse: 3, words: (4, 1))],
        );
        await tapStrong(tester, glyph(tester, 'Liebe', 2), verse: 2);
        expectDeselected(tester);
        await holdAndCheckPreview(
          tester,
          flow ? glyph(tester, 'Liebe', 2) : glyph(tester, 'längerer', 3),
          first: glyphRect(tester, 'Liebe', 1),
          last: glyphRect(tester, 'längerer', 3),
        );
        expectSelection(
          tester,
          (verse: 1, index: 4),
          (verse: 3, index: 1),
          'Johannes 1,1–3 (Auszug)',
          excerpt: true,
        );
        expect(find.byType(LexiconStudy), findsNothing);
        if (!flow) {
          await moveGrip(tester, glyph(tester, 'mit', 3), leading: false);
          expect(range(tester)?.first, (verse: 1, index: 4));
          expect(range(tester)?.last, (verse: 3, index: 3));
          expect(find.byTooltip('Markierung entfernen'), findsNothing);
          await moveGrip(tester, glyph(tester, 'längerer', 3), leading: false);
        }
        expect(api.actions, isEmpty);
        await tester.tap(find.byTooltip('Markierung entfernen'));
        await tester.pumpAndSettle();
        final action = api.actions.single;
        expect(action['action'], 'removeHighlight');
        expect(asMap(action['fields']), {
          'resourceId': 'BIBLE0',
          'reference': 'Joh1,1',
          'startWord': 4,
          'endWord': 1,
          'endVerse': 3,
        });
        expectDeselected(tester);
      },
    );
  }

  testWidgets(
    'holding overlapping marks chooses the fewest words, holding again isolates one word',
    (tester) async {
      final api = await openReader(
        tester,
        highlights: [
          mark(1),
          mark(1, words: (1, 10)),
          // Four words across two verses, shorter than both single-verse marks.
          mark(1, endVerse: 2, words: (8, 0)),
          mark(1, words: (3, 9)),
          mark(1, words: (9, 9), resource: 'BIBLE1'),
        ],
      );
      await holdAndCheckPreview(
        tester,
        glyph(tester, 'neuen', 1),
        first: glyphRect(tester, 'den', 1),
        last: glyphRect(tester, 'Ein', 2),
      );
      expectSelection(
        tester,
        (verse: 1, index: 8),
        (verse: 2, index: 0),
        'Johannes 1,1–2 (Auszug)',
        excerpt: true,
      );
      expect(find.byTooltip('Markierung entfernen'), findsOneWidget);
      await tester.longPressAt(glyph(tester, 'neuen', 1));
      await tester.pumpAndSettle();
      expectSelection(
        tester,
        (verse: 1, index: 9),
        (verse: 1, index: 9),
        'Johannes 1,1 (Auszug)',
        excerpt: true,
      );
      expect(find.byTooltip('Markierung entfernen'), findsNothing);
      await moveGrip(tester, glyph(tester, 'Tag.', 1), leading: false);
      expect(range(tester)?.first, (verse: 1, index: 9));
      expect(range(tester)?.last, (verse: 1, index: 10));
      expect(api.actions, isEmpty);
    },
  );

  testWidgets('dragging from a stored mark starts at the pressed word', (
    tester,
  ) async {
    final api = await openReader(
      tester,
      highlights: [mark(1, endVerse: 2, words: (4, 1))],
    );
    await dragWords(
      tester,
      glyph(tester, 'Hoffnung', 1),
      glyph(tester, 'mit', 2),
    );
    expectSelection(
      tester,
      (verse: 1, index: 6),
      (verse: 2, index: 3),
      'Johannes 1,1–2 (Auszug)',
      excerpt: true,
    );
    expect(find.byTooltip('Markierung entfernen'), findsNothing);
    expect(api.actions, isEmpty);
  });

  testWidgets(
    'outside an excerpt the hold selects one verse even among equal adjacent colors',
    (tester) async {
      final api = await openReader(
        tester,
        highlights: [
          mark(1),
          mark(2),
          mark(3),
          mark(2, words: (4, 6)),
        ],
      );
      await tester.longPressAt(glyph(tester, 'mit', 2));
      await tester.pumpAndSettle();
      expectSelection(
        tester,
        (verse: 2, index: 0),
        (verse: 2, index: 10),
        'Johannes 1,2',
      );
      await tester.tap(find.byTooltip('Verheißung'));
      await tester.pumpAndSettle();
      expect(api.actions.single['action'], 'removeHighlight');
      expect(asMap(api.actions.single['fields']), {'reference': 'Joh1,2'});
    },
  );

  testWidgets('a quick swipe scrolls without opening the lexicon or marking', (
    tester,
  ) async {
    final api = await openReader(tester);
    final strong = glyph(tester, 'Liebe', 1);
    await tester.dragFrom(strong, const Offset(0, -95));
    await tester.pumpAndSettle();
    expect(range(tester), isNull);
    expect(find.byType(LexiconStudy), findsNothing);
    expect(api.actions, isEmpty);
  });
}
