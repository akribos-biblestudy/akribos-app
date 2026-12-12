import 'package:akribos_app/features/reader/reader_controller.dart';
import 'package:akribos_app/features/reading_plan_preview/create_plan.dart';
import 'package:akribos_app/features/reading_plan_preview/plan.dart';
import 'package:akribos_app/features/reading_plan_preview/plan_screen.dart';
import 'package:akribos_app/features/reading_plan_preview/reading_history.dart';
import 'package:akribos_app/features/reading_plan_preview/reader_strip.dart';
import 'package:akribos_app/features/reading_plan_preview/shelf.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  final server = Uri.parse('https://reader.example');
  test('parallel plans, source weighting, local owner isolation and calendar boundaries', () async {
    final shelf = PlanShelf(server, 'tester');
    await shelf.ready;
    final a = Plan.preset(PlanTemplate.newTestament);
    final b = Plan.preset(PlanTemplate.bible)..start = DateTime(2024, 2, 29);
    expect(b.days, 365);
    expect(b.sessions().first.first, 0);
    expect(b.sessions().last.last, chapters.length - 1);
    expect(
      b.sessions().fold<int>(0, (n, s) => n + s.last - s.first + 1),
      chapters.length,
    );
    final month = Plan('Monat', 0, 1, 1, 'Monate', true, DateTime(2024, 1, 31));
    expect(month.days, 29);
    await shelf.change(() {
      shelf.plans.addAll([a, b]);
      shelf.selectedId = b.id;
      b.setDone(0, true);
    });
    final restored = PlanShelf(server, 'tester');
    await restored.ready;
    expect(restored.current!.id, b.id);
    expect(restored.current!.done, [0]);
    expect(restored.current!.readAt(0), b.readAt(0));
    expect(restored.plans, hasLength(2));
    final guest = PlanShelf(server, null),
        otherOrigin = PlanShelf(Uri.parse('https://other.example'), 'tester');
    await Future.wait([guest.ready, otherOrigin.ready]);
    expect(guest.plans, isEmpty);
    expect(otherOrigin.plans, isEmpty);
    await restored.change(() => restored.byId(b.id)!.paused = true);
    expect(restored.current!.id, a.id);
    for (final value in [shelf, restored, guest, otherOrigin]) {
      value.dispose();
    }
  });

  testWidgets(
    'a matching Bible chapter opens the day menu and requires an explicit completion',
    (tester) async {
      final shelf = PlanShelf(server, null);
      await shelf.ready;
      final reader = ReaderController();
      final calls = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReadingPlanStrip(
              shelf: shelf,
              reader: reader,
              onDetails: (_) async {},
              onRead: (_, i) async {
                calls.add(i);
              },
            ),
          ),
        ),
      );
      expect(find.text('Details'), findsNothing);
      final plan = Plan('Test', 0, 1, 2, 'Tage', false, DateTime.now());
      await shelf.change(() => shelf.plans.add(plan));
      reader.updateReference({'book': 1, 'chapter': 1});
      await tester.pumpAndSettle();
      expect(find.text('Details'), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('Details')).semanticsLabel,
        'Details zum Lesetag',
      );
      expect(plan.done, isEmpty);
      await tester.tap(find.text('Details'));
      await tester.pumpAndSettle();
      expect(plan.done, isEmpty);
      expect(find.text('Leseplan öffnen'), findsOneWidget);
      expect(find.text('Schritte'), findsNothing);
      await tester.tap(find.text('Als gelesen markieren'));
      await tester.pumpAndSettle();
      expect(plan.done, [0]);
      expect(plan.readAt(0), isNotNull);
      expect(find.text('Fortsetzen'), findsOneWidget);
      await tester.tap(find.text('Fortsetzen'));
      await tester.pumpAndSettle();
      expect(calls, [1]);
      expect(plan.done, [0]);
      expect(plan.readAt(0), isNotNull);
      await tester.pumpWidget(const SizedBox.shrink());
      reader.dispose();
      shelf.dispose();
    },
  );
  test('templates partition all chapters, and each scheduled day obeys the calendar', () {
    final old = Plan.preset(PlanTemplate.oldTestament);
    final newer = Plan.preset(PlanTemplate.newTestament);
    expect(old.from, 0);
    expect(old.to + 1, newer.from);
    expect(chapters[newer.from].book, 39);
    expect(newer.to, chapters.length - 1);
    expect([old.amount, newer.amount], [9, 3]);
    for (final template in PlanTemplate.values) {
      final plan = Plan.preset(template)..start = DateTime(2026, 3, 28);
      for (final days in [
        daily,
        weekdaysOnly,
        {1, 3, 5},
        {7},
      ]) {
        plan.weekdays = days;
        final expected = <int>[
          for (var day = 0; day < plan.days; day++)
            if (days.contains(plan.dateAt(day).weekday)) day,
        ];
        final entries = plan.sessions();
        expect(entries.first.day, expected.first);
        expect(entries.last.day, expected.last);
        expect(entries.map((e) => e.day), expected);
        expect(entries.first.first, plan.from);
        expect(entries.last.last, plan.to);
        for (var i = 1; i < entries.length; i++) {
          expect(entries[i].first, entries[i - 1].last + 1);
        }
        expect(Plan.restore(plan.encode()).sessions(), entries);
      }
    }
  });

  test('short and sparse schedules respect selected first and last eligible weekdays', () {
    final plan = Plan('Woche', 0, 1, 7, 'Tage', false, DateTime(2026, 12, 12))
      ..weekdays = weekdaysOnly;
    expect(plan.sessions().map((entry) => entry.day), [2, 6]);
    plan.amount = 2;
    expect(plan.sessions(), isEmpty);
    plan.weekdays = {};
    expect(plan.sessions(), isEmpty);
    plan.weekdays = {7};
    expect(plan.sessions().single, (day: 1, first: 0, last: 1));
  });

  test('actual completion times take precedence, old plans stay undated and undo clears the timestamp', () {
    final input = Plan(
      'Alt',
      0,
      1,
      2,
      'Tage',
      false,
      DateTime(2025, 2, 1),
    ).encode();
    input.remove('weekdays');
    input.remove('readAt');
    input['done'] = [1];
    final old = Plan.restore(input);
    final other = Plan('Neu', 3, 4, 2, 'Tage', false, DateTime(2026, 4, 1));
    expect(old.weekdays, daily);
    expect(old.readAt(1), isNull);
    old.setDone(0, true, at: DateTime(2026, 4, 3, 11));
    other.setDone(1, true, at: DateTime(2026, 4, 3, 12));
    final entries = readingHistory([old, other]);
    expect(entries.map((e) => e.plan.name), ['Neu', 'Alt', 'Alt']);
    expect(entries.last.at, isNull);
    expect(Plan.restore(other.encode()).readAt(1), DateTime(2026, 4, 3, 12));
    other.setDone(1, false);
    expect(other.readAt(1), isNull);
    expect(readingHistory([old, other]), hasLength(2));
  });

  testWidgets(
    'fourth template opens an editable passage independent of reading days',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final shelf = PlanShelf(server, null);
      await shelf.ready;
      addTearDown(shelf.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReadingPlansPreview(
              shelf: shelf,
              planId: null,
              onDetails: (_) async {},
              onRead: (_, _) async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Neuen Leseplan erstellen'), findsOneWidget);
      expect(find.text('Vorlagen'), findsNothing);
      expect(
        tester
            .widgetList<ListTile>(find.byType(ListTile))
            .map((tile) => (tile.title! as Text).data),
        [
          'Die ganze Bibel',
          'Neues Testament',
          'Altes Testament',
          'Eigene Auswahl',
        ],
      );
      await tester.tap(find.text('Eigene Auswahl'));
      await tester.pumpAndSettle();
      expect(find.text('Mein Leseplan'), findsOneWidget);
      expect(find.text('21 Kapitel · Joh 1–21'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('plan-name')),
        'Abschiedsreden',
      );
      await tester.tap(find.byKey(const ValueKey(('Startkapitel', 1))));
      await tester.pumpAndSettle();
      await tester.tap(find.text('13').last);
      await tester.pumpAndSettle();
      expect(find.text('9 Kapitel · Joh 13–21'), findsOneWidget);
      await tester.tap(find.text('Weiter'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Jeden Tag').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Eigene Auswahl').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fr'));
      await tester.pumpAndSettle();
      final start = find.text('Plan starten');
      await tester.ensureVisible(start);
      await tester.tap(start);
      await tester.pumpAndSettle();
      final plan = shelf.plans.single;
      expect(plan.name, 'Abschiedsreden');
      expect(span(plan.from, plan.to), 'Joh 13–21');
      expect(plan.days, 7);
      expect(plan.weekdays, {5});
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'specific days validate and the preview shows real calendar dates',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final plan = Plan(
        'Woche',
        0,
        20,
        7,
        'Tage',
        false,
        DateTime(2026, 12, 12),
      );
      await tester.pumpWidget(
        MaterialApp(home: CreateReadingPlan(initial: plan)),
      );
      await tester.tap(find.text('Weiter'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Jeden Tag').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Eigene Auswahl').last);
      await tester.pumpAndSettle();
      expect(find.text('Wähle mindestens einen Lesetag.'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Plan starten'),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('Mo'));
      await tester.tap(find.text('Fr'));
      await tester.pumpAndSettle();
      expect(plan.weekdays, {1, 5});
      expect(find.text('Mo, 14.12.2026'), findsOneWidget);
      expect(find.text('Fr, 18.12.2026'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'history shows actual reading days and opens the original section without changing progress',
    (tester) async {
      final shelf = PlanShelf(server, null);
      await shelf.ready;
      final plan = Plan(
        'Am Morgen',
        0,
        1,
        2,
        'Tage',
        true,
        DateTime(2026, 11, 1),
      );
      plan.setDone(0, true, at: DateTime(2026, 11, 5, 8, 45));
      final opened = <int>[];
      await shelf.change(() => shelf.plans.add(plan));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReadingPlansPreview(
              shelf: shelf,
              planId: null,
              onDetails: (_) async {},
              onRead: (_, chapter) async {
                opened.add(chapter);
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Verlauf'));
      await tester.pumpAndSettle();
      expect(find.text('Do, 5.11.2026'), findsOneWidget);
      await tester.tap(find.text('1Mo 1'));
      await tester.pumpAndSettle();
      expect(opened, [0]);
      expect(plan.done, [0]);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      shelf.dispose();
    },
  );
}
