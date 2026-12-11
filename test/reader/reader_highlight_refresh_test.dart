import 'package:akribos_app/core/json.dart';
import 'package:akribos_app/features/reader/reader_screen.dart';
import 'package:akribos_app/features/reader/verse_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'native_reader_test.dart' show ReaderApi, app, readerFixture;

void main() {
  testWidgets('an open Bible chapter picks up remote marks and deletions', (
    tester,
  ) async {
    final api = ReaderApi(readerFixture());
    addTearDown(api.dispose);
    final first = asMap(asMaps(api.data['columns']).first['initialChapter']);
    const request = '/api/reader/43/1?resource=BIBLE0';
    await tester.pumpWidget(app(api, const ReaderScreen(path: '/Joh1,1')));
    await tester.pumpAndSettle();
    final verse = find.byWidgetPredicate(
      (widget) => widget is VerseText && widget.verseNumber == '1',
    );
    final text = tester.widget<VerseText>(verse);
    final scroll = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!;
    final offset = scroll.offset;
    expect(text.highlights.single['color'], '#facc15');

    api.getResponses[request] = {
      ...first,
      'highlights': [
        {'verse': 1, 'styleId': 'blue', 'name': 'Frage', 'color': '#38bdf8'},
      ],
    };
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    final updated = tester.widget<VerseText>(verse);
    expect(updated.highlights.single['color'], '#38bdf8');
    expect(updated.segments, same(text.segments));
    expect(scroll.offset, offset);

    api.getResponses[request] = {...first, 'highlights': []};
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(tester.widget<VerseText>(verse).highlights, isEmpty);
    expect(api.reads.where((path) => path == request), hasLength(2));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 60));
    expect(api.reads.where((path) => path == request), hasLength(2));

    api.getResponses[request] = first;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(
      tester.widget<VerseText>(verse).highlights.single['color'],
      '#facc15',
    );
    expect(api.reads.where((path) => path == request), hasLength(3));
    expect(api.pages, hasLength(1));
    expect(api.actions, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
