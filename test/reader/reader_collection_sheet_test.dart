import 'package:akribos_app/features/reader/reader_collection_sheet.dart';
import 'package:akribos_app/theme/akribos_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _open(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double scale = 1,
  int count = 2,
  bool multiple = false,
  Brightness brightness = Brightness.light,
  bool eInk = false,
  ValueChanged<String?>? onResult,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAkribosTheme(brightness, eInk: eInk),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          padding: const EdgeInsets.only(top: 24, bottom: 24),
        ),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () async {
                final result = await showReaderCollectionSheet(
                  context,
                  reference: multiple ? 'Johannes 3,16–17' : 'Johannes 3,16',
                  lists: [
                    for (var i = 0; i < count; i++)
                      {'id': 'list$i', 'title': 'Sammlung $i'},
                  ],
                  selectedLists: {if (count > 0) 'list0'},
                  multiple: multiple,
                );
                onResult?.call(result);
              },
              child: const Text('Öffnen'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Öffnen'));
  await tester.pumpAndSettle();
}

void main() {
  for (final multiple in [false, true]) {
    for (final (label, command) in [
      (
        multiple
            ? 'Neue Sammlung mit diesen Versen'
            : 'Neue Sammlung mit diesem Vers',
        'newList',
      ),
      ('Sammlung 0', 'list:list0'),
      ('Sammlung 1', 'list:list1'),
    ]) {
      testWidgets('selection multiple=$multiple returns $command', (
        tester,
      ) async {
        final results = <String?>[];
        await _open(tester, multiple: multiple, onResult: results.add);
        expect(
          find.text(
            multiple
                ? 'Sammlungen · Johannes 3,16–17'
                : 'Sammlungen · Johannes 3,16',
          ),
          findsOneWidget,
        );
        expect(
          find.text(
            multiple
                ? 'Alle Verse enthalten · Tippen zum Entfernen'
                : 'Vers enthalten · Tippen zum Entfernen',
          ),
          findsOneWidget,
        );
        expect(
          find.text(multiple ? 'Fehlende Verse hinzufügen' : 'Vers hinzufügen'),
          findsOneWidget,
        );
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(results, [command]);
        expect(find.byType(BottomSheet), findsNothing);
      });
    }
  }

  testWidgets('empty catalogue can create the first collection', (
    tester,
  ) async {
    final results = <String?>[];
    await _open(tester, count: 0, onResult: results.add);
    expect(find.byType(ListTile), findsOneWidget);
    await tester.tap(find.text('Neue Sammlung mit diesem Vers'));
    await tester.pumpAndSettle();
    expect(results, ['newList']);
  });

  testWidgets('large catalogues scroll and Back closes without a command', (
    tester,
  ) async {
    final results = <String?>[];
    await _open(tester, count: 120, onResult: results.add);
    expect(find.text('Sammlung 119'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Sammlung 119'),
      500,
      maxScrolls: 40,
    );
    await tester.pumpAndSettle();
    expect(find.text('Sammlung 119').hitTestable(), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(results, [null]);
  });

  testWidgets('pulling down at the start dismisses without a command', (
    tester,
  ) async {
    final results = <String?>[];
    await _open(tester, count: 40, multiple: true, onResult: results.add);
    await tester.drag(find.byType(ListView), const Offset(0, 170));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(results, [null]);
  });

  for (final (size, scale, brightness, eInk) in [
    (const Size(320, 568), 2.5, Brightness.light, false),
    (const Size(568, 320), 2.0, Brightness.dark, false),
    (const Size(768, 1024), 1.0, Brightness.light, true),
  ]) {
    testWidgets('reachable choices, visible outline and close at $size', (
      tester,
    ) async {
      final results = <String?>[];
      await _open(
        tester,
        size: size,
        scale: scale,
        brightness: brightness,
        eInk: eInk,
        onResult: results.add,
      );
      final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
      expect(
        (sheet.shape! as RoundedRectangleBorder).side.width,
        eInk ? 2 : 1.5,
      );
      await tester.scrollUntilVisible(find.text('Sammlung 1'), 160);
      await tester.pumpAndSettle();
      expect(find.text('Sammlung 1').hitTestable(), findsOneWidget);
      await tester.tap(find.byTooltip('Sammlungen schließen'));
      await tester.pumpAndSettle();
      expect(results, [null]);
      expect(tester.takeException(), isNull);
    });
  }
}
