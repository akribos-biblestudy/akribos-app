import 'package:akribos_app/core/api_client.dart';
import 'package:akribos_app/features/reader/books.dart';
import 'package:akribos_app/features/reader/reader_highlight_palette.dart';
import 'package:akribos_app/features/reader/reader_screen.dart';
import 'package:akribos_app/features/reader/reader_verse_action_bar.dart';
import 'package:akribos_app/features/reader/reader_word_selection.dart';
import 'package:akribos_app/features/reader/verse_text.dart';
import 'package:akribos_app/main.dart';
import 'package:akribos_app/widgets/floating_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'native_reader_test.dart' show ReaderApi, app, readerFixture;

class SelectionApi extends ReaderApi {
  SelectionApi(super.data, {this.failAt});
  final int? failAt;
  final resolvedHighlights = <List<Json>>[];
  int writes = 0;
  static const documentId = '11111111-1111-4111-8111-111111111111';

  @override
  Future<Json> loadBootstrap() async => bootstrap;

  @override
  Future<Json> page(String path) async {
    if (path == '/notes/$documentId') {
      return {
        'document': {'revision': 1},
      };
    }
    return super.page(path);
  }

  @override
  Future<ApiResult> action(String path, String action, Json fields) async {
    actions.add({'path': path, 'action': action, 'fields': fields});
    writes++;
    if (writes == failAt) {
      return const ApiResult(
        type: 'failure',
        status: 500,
        data: {'message': 'Fehler'},
      );
    }
    if (action == 'setHighlight' || action == 'removeHighlight') {
      final verse = int.parse(
        asString(fields['reference']).split(',').last.split('-').first,
      );
      final chapter = asMap(asMaps(data['columns']).first['initialChapter']);
      // A scripted chapter response models server-side splits and rejoining.
      if (resolvedHighlights.isNotEmpty) {
        chapter['highlights'] = resolvedHighlights.removeAt(0);
        return const ApiResult(type: 'success', status: 200, data: {});
      }
      final target = <String, dynamic>{
        'verse': verse,
        'endVerse': fields['endVerse'] ?? verse,
        if (fields['resourceId'] != null) ...{
          'resourceId': fields['resourceId'],
          'startWord': fields['startWord'],
          'endWord': fields['endWord'],
        },
      };
      final updated = asMaps(chapter['highlights'])
          .where(
            (mark) =>
                mark['resourceId'] != fields['resourceId'] ||
                target.entries.any((item) => mark[item.key] != item.value),
          )
          .toList();
      if (action == 'setHighlight') {
        final style = asMaps(data['highlightStyles'])
            .firstWhere((item) => item['id'] == fields['styleId']);
        updated.add({...style, 'styleId': style['id'], ...target});
      }
      chapter['highlights'] = updated;
    }
    return ApiResult(
      type: 'success',
      status: 200,
      data: {
        if (action == 'addToList')
          'listId': fields['listId'] == '' ? 'new-list' : fields['listId'],
        if (action == 'create') 'documentId': documentId,
        if (action == 'addPassage') 'revision': asInt(fields['revision']) + 1,
      },
    );
  }
}

Offset glyph(WidgetTester tester, String word, int verse) =>
    glyphRect(tester, word, verse).center;

Rect glyphRect(WidgetTester tester, String word, int verse) {
  for (final state in tester.stateList<VerseTextState>(
    find.byType(VerseText),
  )) {
    final paragraph = state.paragraph!;
    final text = paragraph.text.toPlainText(includeSemanticsLabels: false);
    final number = RegExp('(?<![0-9])$verse\u00a0').firstMatch(text);
    if (number == null) continue;
    final start = text.indexOf(word, number.end);
    if (start < 0) continue;
    final box = paragraph
        .getBoxesForSelection(
          TextSelection(baseOffset: start, extentOffset: start + word.length),
        )
        .first;
    return box.toRect().shift(paragraph.localToGlobal(Offset.zero));
  }
  throw StateError('Missing $word in verse $verse');
}

ReaderWordRange? range(WidgetTester tester) =>
    tester.widget<ReaderWordSelector>(find.byType(ReaderWordSelector)).range;

void expectSelection(
  WidgetTester tester,
  WordPoint first,
  WordPoint last,
  String title, {
  bool excerpt = false,
  bool fullWordMark = false,
}) {
  final bar = find.byType(ReaderVerseActionBar);
  final selection = tester.widget<ReaderVerseActionBar>(bar).selection;
  expect(selection.reference, title);
  expect(find.descendant(of: bar, matching: find.text(title)), findsOneWidget);
  expect(selection.wordRange, excerpt || fullWordMark);
  expect(range(tester)?.first, first);
  expect(range(tester)?.last, last);
  for (final edge in ['word-leading', 'word-trailing']) {
    expect(
      find.byKey(ValueKey(edge)).hitTestable(),
      findsOneWidget,
      reason: edge,
    );
  }
}

void expectDeselected(WidgetTester tester) {
  expect(range(tester), isNull);
  expect(find.byType(ReaderVerseActionBar), findsNothing);
  expect(find.byKey(const ValueKey('word-leading')), findsNothing);
  expect(find.byKey(const ValueKey('word-trailing')), findsNothing);
}

Future<void> selectVerse(
  WidgetTester tester,
  int verse, {
  bool longPress = false,
  bool flow = false,
}) async {
  final finder = flow
      ? find.byType(VerseText).first
      : find.byWidgetPredicate(
          (w) =>
              w is VerseText &&
              (w.verseNumber == '$verse' ||
                  (w.verseNumber?.startsWith('$verse–') ?? false)),
        );
  final paragraph = tester.state<VerseTextState>(finder).paragraph!;
  final text = paragraph.text.toPlainText(includeSemanticsLabels: false);
  final start = flow ? text.indexOf('$verse\u00a0') : 0;
  final number = paragraph
      .getBoxesForSelection(
        TextSelection(baseOffset: start, extentOffset: start + 1),
      )
      .first
      .toRect();
  final point = paragraph.localToGlobal(number.center);
  if (longPress) {
    await tester.longPressAt(point);
  } else {
    await tester.tapAt(point);
  }
  await tester.pumpAndSettle();
}

void main() {
  test(
    'the selection title merges adjacent verse blocks and orders chapters',
    () {
      const references = [
        {'book': 19, 'chapter': 22, 'verse': 1},
        {'book': 19, 'chapter': 21, 'verse': 14},
        {'book': 19, 'chapter': 21, 'verse': 13},
        {'book': 19, 'chapter': 21, 'verse': 11, 'verseEnd': 12},
      ];
      expect(verseSelectionLabel(references), 'Psalm 21,11–14\nPsalm 22,1');
    },
  );

  for (final flow in [false, true]) {
    for (final number in [true, false]) {
      testWidgets(
        '4 plus 5 selects one interval, then 1 dismisses via ${number ? 'number' : 'plain text'} in flow=$flow',
        (tester) async {
          tester.view.physicalSize = const Size(500, 1100);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final api = SelectionApi(readerFixture()..['versePerLine'] = !flow);
          addTearDown(api.dispose);
          await tester.pumpWidget(app(api, const ReaderScreen(path: '/Joh1')));
          await tester.pumpAndSettle();
          Future<void> tapVerse(int verse) async {
            if (number) {
              await selectVerse(tester, verse, flow: flow);
            } else {
              await tester.tapAt(glyph(tester, 'Hoffnung', verse));
              await tester.pumpAndSettle();
            }
          }

          await selectVerse(tester, 4, longPress: true, flow: flow);
          expectSelection(
            tester,
            (verse: 4, index: 0),
            (verse: 4, index: 10),
            'Johannes 1,4',
          );
          await tapVerse(5);
          expectSelection(
            tester,
            (verse: 4, index: 0),
            (verse: 5, index: 10),
            'Johannes 1,4–5',
          );
          expect(find.byType(ReaderHighlightPalette), findsOneWidget);
          expect(find.byTooltip('Auswahl markieren'), findsNothing);
          await tapVerse(1);
          expectDeselected(tester);
          expect(api.actions, isEmpty);
          expect(tester.takeException(), isNull);
        },
      );
    }
    testWidgets(
      'a preceding verse grows the selection, edge taps shrink it in flow=$flow',
      (tester) async {
        tester.view.physicalSize = const Size(500, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final api = SelectionApi(readerFixture()..['versePerLine'] = !flow);
        addTearDown(api.dispose);
        await tester.pumpWidget(app(api, const ReaderScreen(path: '/Joh1')));
        await tester.pumpAndSettle();
        await tester.longPressAt(glyph(tester, 'Hoffnung', 3));
        await tester.pumpAndSettle();
        await selectVerse(tester, 2, flow: flow);
        await tester.tapAt(glyph(tester, 'Hoffnung', 1));
        await tester.pumpAndSettle();
        expectSelection(
          tester,
          (verse: 1, index: 0),
          (verse: 3, index: 10),
          'Johannes 1,1–3',
        );
        await selectVerse(tester, 3, flow: flow);
        expectSelection(
          tester,
          (verse: 1, index: 0),
          (verse: 2, index: 10),
          'Johannes 1,1–2',
        );
        await selectVerse(tester, 1, flow: flow);
        expectSelection(
          tester,
          (verse: 2, index: 0),
          (verse: 2, index: 10),
          'Johannes 1,2',
        );
        await selectVerse(tester, 2, flow: flow);
        expectDeselected(tester);
        expect(api.actions, isEmpty);
      },
    );
  }

  testWidgets('E-Ink labels preserve selection of later flow verses', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(500, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final data = readerFixture()..['versePerLine'] = false;
    final api = SelectionApi(data);
    addTearDown(api.dispose);
    await tester.pumpWidget(
      app(api, const ReaderScreen(path: '/Joh1'), eInk: true),
    );
    await tester.pumpAndSettle();
    await selectVerse(tester, 1, longPress: true, flow: true);
    await selectVerse(tester, 2, flow: true);
    final verseText = tester.widget<VerseText>(find.byType(VerseText).first);
    expect(verseText.showHighlightLabels, isTrue);
    expect(verseText.passages!.take(3).map((p) => p.selected), [
      true,
      true,
      false,
    ]);
    final text = tester
        .state<VerseTextState>(find.byType(VerseText).first)
        .paragraph!
        .text
        .toPlainText(includeSemanticsLabels: false);
    expect(text, contains('1\u00a0'));
    expect(text, isNot(contains('Verheißung\n1\u00a0')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('color E-Ink names a marked verse only while it is selected', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(500, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = SelectionApi(readerFixture()..['versePerLine'] = false);
    final style = asMaps(api.data['highlightStyles']).single;
    style['color'] = '#FFF1C6';
    final initial = asMap(asMaps(api.data['columns']).first['initialChapter']);
    asMaps(initial['highlights']).single['color'] = style['color'];
    addTearDown(api.dispose);
    await tester.pumpWidget(
      app(api, const ReaderScreen(path: '/Joh1'), eInk: true, eInkColor: true),
    );
    await tester.pumpAndSettle();
    String displayedText() => tester
        .state<VerseTextState>(find.byType(VerseText).first)
        .paragraph!
        .text
        .toPlainText(includeSemanticsLabels: false);
    expect(displayedText(), isNot(contains('Verheißung')));
    await selectVerse(tester, 1, longPress: true, flow: true);
    expect(displayedText(), isNot(contains('Verheißung')));
    final palette = find.byType(ReaderHighlightPalette);
    expect(
      find.descendant(of: palette, matching: find.text('Verheißung')),
      findsOneWidget,
    );
    expect(
      tester.widget<ReaderHighlightPalette>(palette).activeStyleId,
      'yellow',
    );
    final swatch = find.descendant(
      of: palette,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).shape == BoxShape.circle,
      ),
    );
    final color =
        (tester.widget<DecoratedBox>(swatch).decoration as BoxDecoration)
            .color!;
    final source = verseColor(asString(style['color']))!;
    double yellowHue(Color color) => (color.g - color.b) / (color.r - color.b);
    double hsiSaturation(Color color) =>
        1 - color.b / ((color.r + color.g + color.b) / 3);
    expect(yellowHue(color), closeTo(yellowHue(source), .01));
    expect(hsiSaturation(color), greaterThan(hsiSaturation(source)));
    final painter = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<VerseMarkerPainter>()
        .first;
    expect(
      (Canvas canvas) => painter.paint(canvas, painter.paragraph()!.size),
      paints..path(color: color),
    );
    expect(displayedText(), isNot(contains('(Markiert:')));
    await selectVerse(tester, 1, flow: true);
    expect(palette, findsNothing);
    expect(displayedText(), isNot(contains('Verheißung')));
  });

  testWidgets('the fixed palette sets, changes and clears a verse mark', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final data = readerFixture();
    (data['highlightStyles'] as List).add({
      'id': 'pink',
      'name': 'Gebet',
      'color': '#e57a8b',
    });
    final api = SelectionApi(data);
    addTearDown(api.dispose);
    await tester.pumpWidget(app(api, const ReaderScreen(path: '/Joh1')));
    await tester.pumpAndSettle();
    final verse = find.byWidgetPredicate(
      (w) => w is VerseText && w.verseNumber == '2',
    );
    final before = tester.getRect(verse);
    await selectVerse(tester, 2, longPress: true);
    final palette = find.byType(ReaderHighlightPalette);
    final bar = find.byType(ReaderVerseActionBar);
    final location = tester.getRect(bar);
    expect(location.top, greaterThan(tester.getRect(verse).bottom));
    expect(tester.getRect(verse), before);
    expect(find.byTooltip('Versmarkierung entfernen'), findsNothing);
    expect(api.actions, isEmpty);
    final scroll = tester.widget<CustomScrollView>(
      find.byType(CustomScrollView).first,
    );
    scroll.controller!.jumpTo(350);
    await tester.pumpAndSettle();
    expect(palette, findsOneWidget);
    expect(tester.getRect(bar), location);

    await tester.tap(find.byTooltip('Gebet'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<ReaderHighlightPalette>(palette).activeStyleId,
      'pink',
    );
    expect(find.text('Gebet'), findsOneWidget);
    await tester.tap(find.byTooltip('Verheißung'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<ReaderHighlightPalette>(palette).activeStyleId,
      'yellow',
    );
    expect(find.text('Verheißung'), findsOneWidget);
    await tester.tap(find.byTooltip('Verheißung'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Versmarkierung entfernen'), findsNothing);
    expect(api.actions.map((action) => action['action']), [
      'setHighlight',
      'setHighlight',
      'removeHighlight',
    ]);
    expect(api.actions.map((action) => asMap(action['fields'])['reference']), [
      'Joh1,2',
      'Joh1,2',
      'Joh1,2',
    ]);
  });

  testWidgets(
    'the verse bar replaces tabs and stays usable after scrolling offscreen',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final api = SelectionApi(readerFixture());
      addTearDown(api.dispose);
      await tester.pumpWidget(AkribosApp(api: api, enableLinks: false));
      await tester.pumpAndSettle();
      final navigation = find.byType(FloatingNavigationBar);
      expect(navigation, findsOneWidget);

      await selectVerse(tester, 2, longPress: true);
      final bar = find.byType(ReaderVerseActionBar);
      final viewport = find.byType(CustomScrollView).hitTestable().first;
      expect(navigation, findsNothing);
      expect(bar, findsOneWidget);
      expect(
        find.descendant(of: bar, matching: find.text('Johannes 1,2')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: bar, matching: find.text('Sammlungen')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: bar, matching: find.text('Notiz')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: bar, matching: find.text('Teilen')),
        findsOneWidget,
      );
      await selectVerse(tester, 3);
      final heading = find.descendant(
        of: bar,
        matching: find.text('Johannes 1,2–3'),
      );
      expect(heading, findsOneWidget);
      final close = find.byTooltip('Auswahl aufheben');
      final colors = find.byType(ReaderHighlightPalette);
      expect(
        tester.getTopLeft(close).dy,
        lessThan(tester.getTopLeft(colors).dy),
      );
      expect(
        tester.getTopLeft(heading).dy,
        lessThan(tester.getTopLeft(colors).dy),
      );
      final surface = find
          .descendant(of: bar, matching: find.byType(Material))
          .first;
      final card = tester.getRect(surface);
      expect(844 - card.bottom, greaterThanOrEqualTo(24));
      expect(card.left, greaterThanOrEqualTo(22));
      expect(390 - card.right, greaterThanOrEqualTo(22));
      await selectVerse(tester, 3);
      final bounds = tester.getRect(bar);
      expect(tester.getRect(viewport).bottom, lessThanOrEqualTo(bounds.top));
      await tester.dragFrom(
        tester.getBottomLeft(viewport) + const Offset(150, -30),
        const Offset(0, -690),
      );
      await tester.pumpAndSettle();
      expect(
        find
            .byWidgetPredicate((w) => w is VerseText && w.verseNumber == '2')
            .hitTestable(),
        findsNothing,
      );
      expect(tester.getRect(bar), bounds);
      expect(navigation, findsNothing);
      await tester.tap(find.byTooltip('Verheißung'));
      await tester.pumpAndSettle();
      expect(api.actions.single['action'], 'setHighlight');
      expect(asMap(api.actions.single['fields'])['reference'], 'Joh1,2');
      expect(
        tester
            .widget<ReaderHighlightPalette>(find.byType(ReaderHighlightPalette))
            .activeStyleId,
        'yellow',
      );

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(bar, findsNothing);
      expect(navigation, findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('closing the verse bar restores the previous reading focus', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final api = SelectionApi(readerFixture());
    addTearDown(api.dispose);
    await tester.pumpWidget(AkribosApp(api: api, enableLinks: false));
    await tester.pumpAndSettle();

    final viewport = find.byType(CustomScrollView).hitTestable().first;
    final navigation = find.byType(FloatingNavigationBar);
    final location = find.byTooltip('Lesemenüs einblenden');
    await tester.drag(viewport, const Offset(0, -80));
    await tester.pumpAndSettle();
    expect(location, findsOneWidget);
    await selectVerse(tester, 5, longPress: true);
    expect(find.byType(ReaderVerseActionBar), findsOneWidget);
    await tester.tap(find.byTooltip('Auswahl aufheben'));
    await tester.pumpAndSettle();
    expect(find.byType(ReaderVerseActionBar), findsNothing);
    expect(location, findsOneWidget);
    expect(navigation.hitTestable(), findsNothing);
    await tester.tap(location);
    await tester.pumpAndSettle();
    expect(navigation, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the wider strip preserves its order and position when marking', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(350, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final data = readerFixture();
    final styles = data['highlightStyles'] as List;
    for (var index = 2; index <= 9; index++) {
      styles.add({
        'id': 'style-$index',
        'name': 'Farbe $index',
        'color': '#e57a8b',
      });
    }
    final api = SelectionApi(data);
    addTearDown(api.dispose);
    await tester.pumpWidget(app(api, const ReaderScreen(path: '/Joh1')));
    await tester.pumpAndSettle();
    await selectVerse(tester, 1, longPress: true);

    final palette = find.byType(ReaderHighlightPalette);
    final strip = find.descendant(
      of: palette,
      matching: find.byType(SingleChildScrollView),
    );
    final last = find.byTooltip('Farbe 9');
    final previous = find.byTooltip('Farbe 8');
    final first = find.byTooltip('Verheißung');
    expect(
      tester.widget<SingleChildScrollView>(strip).scrollDirection,
      Axis.horizontal,
    );
    expect(tester.getSize(palette).height, lessThan(60));
    expect(
      tester.getSize(find.byType(ReaderVerseActionBar)).width,
      greaterThan(290),
    );
    final initialCaption = find.text('Verheißung');
    expect(
      tester.getCenter(first).dx,
      lessThan(tester.getCenter(initialCaption).dx),
    );
    expect(
      tester.getCenter(initialCaption).dx,
      lessThan(tester.getCenter(find.byTooltip('Farbe 2')).dx),
    );
    expect(last.hitTestable(), findsNothing);
    await tester.drag(strip, const Offset(-480, 0));
    await tester.pumpAndSettle();
    final lastCenter = tester.getCenter(last);
    expect(last.hitTestable(), findsOneWidget);
    expect(tester.getCenter(previous).dy, closeTo(lastCenter.dy, 1));
    expect(tester.getCenter(previous).dx, lessThan(lastCenter.dx));
    expect(first.hitTestable(), findsNothing);
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(
      tester.widget<ReaderHighlightPalette>(palette).activeStyleId,
      'style-9',
    );
    expect(last.hitTestable(), findsOneWidget);
    expect(tester.getCenter(previous).dx, lessThan(tester.getCenter(last).dx));
    expect(first.hitTestable(), findsNothing);
    await tester.drag(strip, const Offset(-160, 0));
    await tester.pumpAndSettle();
    expect(find.text('Farbe 9').hitTestable(), findsOneWidget);
    expect(
      tester.getCenter(last).dx,
      lessThan(tester.getCenter(find.text('Farbe 9')).dx),
    );
    expect(find.byTooltip('Versmarkierung entfernen'), findsNothing);
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(
      tester.widget<ReaderHighlightPalette>(palette).activeStyleId,
      isNull,
    );
    expect(last.hitTestable(), findsOneWidget);
    expect(first.hitTestable(), findsNothing);
    expect(find.text('Farbe 9'), findsNothing);
    expect(api.actions.map((action) => action['action']), [
      'setHighlight',
      'removeHighlight',
    ]);
  });

  testWidgets('verse numbers open the unified selection bar directly', (
    tester,
  ) async {
    final api = SelectionApi(readerFixture());
    addTearDown(api.dispose);
    await tester.pumpWidget(app(api, const ReaderScreen(path: '/Joh1')));
    await tester.pumpAndSettle();
    tester.widget<VerseText>(find.byType(VerseText).first).onVerseNumber!();
    await tester.pumpAndSettle();
    expect(find.byTooltip('Vers auswählen'), findsNothing);
    expect(find.byKey(const ValueKey('verse-action-marks')), findsNothing);
    expect(find.byTooltip('Auswahl aufheben'), findsOneWidget);
    expect(
      tester.widget<VerseText>(find.byType(VerseText).first).selected,
      isTrue,
    );
  });

  testWidgets(
    'adjacent whole verses use separate writes and retain the unconfirmed suffix',
    (tester) async {
      tester.view.physicalSize = const Size(500, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = SelectionApi(readerFixture(), failAt: 2);
      addTearDown(api.dispose);
      await tester.pumpWidget(app(api, const ReaderScreen(path: '/Joh1')));
      await tester.pumpAndSettle();
      await selectVerse(tester, 1, longPress: true);
      await selectVerse(tester, 2);
      await tester.tap(find.byTooltip('Verheißung'));
      await tester.pumpAndSettle();
      expect(api.actions.map((a) => asMap(a['fields'])['reference']), [
        'Joh1,1',
        'Joh1,2',
      ]);
      expect(find.textContaining('1 von 2 Versen bestätigt'), findsOneWidget);
      expect(api.actions.map((a) => asMap(a['fields'])), [
        {'reference': 'Joh1,1', 'styleId': 'yellow'},
        {'reference': 'Joh1,2', 'styleId': 'yellow'},
      ]);
      await tester.tap(find.text('Schließen'));
      await tester.pumpAndSettle();
      expectSelection(
        tester,
        (verse: 2, index: 0),
        (verse: 2, index: 10),
        'Johannes 1,2',
      );
      expect(
        tester
            .widget<VerseText>(
              find.byWidgetPredicate(
                (w) => w is VerseText && w.verseNumber == '2',
              ),
            )
            .selected,
        isTrue,
      );
      expect(
        tester
            .widget<VerseText>(
              find.byWidgetPredicate(
                (w) => w is VerseText && w.verseNumber == '1',
              ),
            )
            .selected,
        isFalse,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'note links adjacent verses in reading order with successive revisions',
    (tester) async {
      tester.view.physicalSize = const Size(500, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = SelectionApi(readerFixture());
      addTearDown(api.dispose);
      String? opened;
      await tester.pumpWidget(
        app(
          api,
          const ReaderScreen(path: '/Joh1'),
          open: (path) async {
            opened = path;
          },
        ),
      );
      await tester.pumpAndSettle();
      await selectVerse(tester, 2, longPress: true);
      await selectVerse(tester, 3);
      await selectVerse(tester, 1);
      await tester.tap(find.byTooltip('Notiz zur Auswahl'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Meine Notiz');
      await tester.tap(find.text('Übernehmen'));
      await tester.pumpAndSettle();
      expect(api.actions.map((a) => a['action']), [
        'create',
        'addPassage',
        'addPassage',
      ]);
      expect(
        asMap(api.actions[0]['fields']),
        containsPair('passage', 'Joh1,1'),
      );
      expect(
        asMap(api.actions[1]['fields']),
        containsPair('passage', 'Joh1,2'),
      );
      expect(asMap(api.actions[1]['fields']), containsPair('revision', 1));
      expect(
        asMap(api.actions[2]['fields']),
        containsPair('passage', 'Joh1,3'),
      );
      expect(asMap(api.actions[2]['fields']), containsPair('revision', 2));
      expect(opened, '/notes/${SelectionApi.documentId}?returnTo=%2F');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('note conflict stops later writes and offers the created note', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(500, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = SelectionApi(readerFixture(), failAt: 2);
    addTearDown(api.dispose);
    String? opened;
    await tester.pumpWidget(
      app(
        api,
        const ReaderScreen(path: '/Joh1'),
        open: (path) async {
          opened = path;
        },
      ),
    );
    await tester.pumpAndSettle();
    await selectVerse(tester, 1, longPress: true);
    await selectVerse(tester, 2);
    await selectVerse(tester, 3);
    await tester.tap(find.byTooltip('Notiz zur Auswahl'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Meine Notiz');
    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();
    expect(api.actions.map((a) => a['action']), ['create', 'addPassage']);
    expect(find.textContaining('1 von 3 Stellen bestätigt'), findsOneWidget);
    await tester.tap(find.text('Notiz öffnen'));
    await tester.pumpAndSettle();
    expectSelection(
      tester,
      (verse: 2, index: 0),
      (verse: 3, index: 10),
      'Johannes 1,2–3',
    );
    expect(opened, '/notes/${SelectionApi.documentId}?returnTo=%2F');
    expect(tester.takeException(), isNull);
  });

  testWidgets('new collection reuses returned id for subsequent verses', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(500, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final data = readerFixture();
    final chapter = asMap(asMaps(data['columns']).first['initialChapter']);
    final rows = asMap(chapter['chapter'])['rows'] as List;
    asMap((asMap(rows.first)['cells'] as List).first)['verseEnd'] = 2;
    rows.removeAt(1);
    final api = SelectionApi(data);
    addTearDown(api.dispose);
    await tester.pumpWidget(app(api, const ReaderScreen(path: '/Joh1')));
    await tester.pumpAndSettle();
    await selectVerse(tester, 1, longPress: true);
    await selectVerse(tester, 3);
    await tester.tap(find.byTooltip('Auswahl zu Sammlungen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Neue Sammlung mit diesen Versen'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Meine Sammlung');
    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();
    expect(api.actions.map((a) => a['action']), [
      'addToList',
      'addToList',
      'addToList',
    ]);
    expect(asMap(api.actions[0]['fields']), containsPair('listId', ''));
    expect(asMap(api.actions[1]['fields']), containsPair('listId', 'new-list'));
    expect(
      asMap(api.actions[1]['fields']),
      containsPair('reference', 'Joh1,2'),
    );
    expect(
      asMap(api.actions[2]['fields']),
      containsPair('reference', 'Joh1,3'),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'partial merged block stays selected and names the created collection',
    (tester) async {
      tester.view.physicalSize = const Size(500, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final data = readerFixture();
      final chapter = asMap(asMaps(data['columns']).first['initialChapter']);
      final rows = asMap(chapter['chapter'])['rows'] as List;
      asMap((asMap(rows.first)['cells'] as List).first)['verseEnd'] = 2;
      rows.removeAt(1);
      final api = SelectionApi(data, failAt: 2);
      addTearDown(api.dispose);
      await tester.pumpWidget(app(api, const ReaderScreen(path: '/Joh1')));
      await tester.pumpAndSettle();
      await selectVerse(tester, 1, longPress: true);
      await selectVerse(tester, 3);
      await tester.tap(find.byTooltip('Auswahl zu Sammlungen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Neue Sammlung mit diesen Versen'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Meine Sammlung');
      await tester.tap(find.text('Übernehmen'));
      await tester.pumpAndSettle();
      expect(api.actions.map((a) => asMap(a['fields'])['reference']), [
        'Joh1,1',
        'Joh1,2',
      ]);
      expect(find.textContaining('1 von 3 Versen bestätigt'), findsOneWidget);
      expect(find.textContaining('Sammlungsübersicht'), findsOneWidget);
      await tester.tap(find.text('Schließen'));
      await tester.pumpAndSettle();
      expectSelection(
        tester,
        (verse: 1, index: 0),
        (verse: 3, index: 10),
        'Johannes 1,1–3',
      );
      expect(
        tester
            .widget<VerseText>(
              find.byWidgetPredicate(
                (w) => w is VerseText && w.verseNumber == '1–2',
              ),
            )
            .selected,
        isTrue,
      );
      expect(
        tester
            .widget<VerseText>(
              find.byWidgetPredicate(
                (w) => w is VerseText && w.verseNumber == '3',
              ),
            )
            .selected,
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final allPresent in [false, true]) {
    testWidgets(
      'collection selection ${allPresent ? 'removes all present' : 'adds only missing verses'}',
      (tester) async {
        tester.view.physicalSize = const Size(500, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final data = readerFixture();
        data['lists'] = [
          {'id': 'list0', 'title': 'Meine Sammlung'},
        ];
        final chapter = asMap(asMaps(data['columns']).first['initialChapter']);
        chapter['markedVerses'] = [
          {'listId': 'list0', 'verse': 1},
          if (allPresent) {'listId': 'list0', 'verse': 2},
        ];
        final api = SelectionApi(data);
        addTearDown(api.dispose);
        await tester.pumpWidget(app(api, const ReaderScreen(path: '/Joh1')));
        await tester.pumpAndSettle();
        await selectVerse(tester, 1, longPress: true);
        await selectVerse(tester, 2);
        await tester.tap(find.byTooltip('Auswahl zu Sammlungen'));
        await tester.pumpAndSettle();
        expect(find.text('Sammlungen · Johannes 1,1–2'), findsOneWidget);
        expect(
          find.text(
            allPresent
                ? 'Alle Verse enthalten · Tippen zum Entfernen'
                : 'Fehlende Verse hinzufügen',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Meine Sammlung'));
        await tester.pumpAndSettle();
        expect(
          api.actions.map((a) => a['action']),
          allPresent ? ['removeFromList', 'removeFromList'] : ['addToList'],
        );
        expect(
          api.actions.map((a) => asMap(a['fields'])['reference']),
          allPresent ? ['Joh1,1', 'Joh1,2'] : ['Joh1,2'],
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
