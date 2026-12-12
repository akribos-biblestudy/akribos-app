import 'dart:ui' as ui;

import 'package:akribos_app/core/api_client.dart';
import 'package:akribos_app/features/reader/reader_screen.dart';
import 'package:akribos_app/features/reader/reading_location_label.dart';
import 'package:akribos_app/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'reader/native_reader_test.dart' show ReaderApi, readerFixture;

class _TitleApi extends ReaderApi {
  _TitleApi(super.data);
  @override
  Future<Json> loadBootstrap() async => bootstrap;
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // Give the controller labels measurable glyphs in the cutout fixture.
    await (FontLoader('Roboto')
          ..addFont(rootBundle.load('assets/fonts/akribos-text-regular.ttf')))
        .load();
  });
  for (final title in ['Luther 1912', 'Schlachter 2000']) {
    testWidgets(
      '$title stays in the toolbar and only the reference moves, without switching formats',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final hasCutout = title.startsWith('Schlachter');
        if (hasCutout) {
          tester.view.displayFeatures = const [
            ui.DisplayFeature(
              bounds: Rect.fromLTRB(100, 0, 290, 29),
              type: ui.DisplayFeatureType.cutout,
              state: ui.DisplayFeatureState.unknown,
            ),
          ];
          addTearDown(tester.view.resetDisplayFeatures);
        }
        final data = readerFixture();
        asMaps(data['readerResources']).first['tabTitle'] = title;
        SharedPreferences.setMockInitialValues({});
        final api = _TitleApi(data);
        addTearDown(api.dispose);
        await tester.pumpWidget(AkribosApp(api: api, enableLinks: false));
        await tester.pumpAndSettle();
        final controller = tester
            .widget<ReaderScreen>(find.byType(ReaderScreen).first)
            .controller!;
        final source = find.byKey(controller.readingLocationOrigin);
        final flight = find.byTooltip('Lesemenüs einblenden');
        Rect lastDigit(Finder root) {
          final widget = find
              .descendant(of: root, matching: find.textContaining(title))
              .first;
          final paragraph = tester.renderObject<RenderParagraph>(widget);
          return paragraph
              .getBoxesForSelection(
                TextSelection(
                  baseOffset: title.length - 1,
                  extentOffset: title.length,
                ),
              )
              .single
              .toRect();
        }

        final original = lastDigit(source);
        final reference = find.descendant(
          of: flight,
          matching: find.byType(Text),
        );
        String? book;
        void check({bool moving = true}) {
          expect(controller.readingLocationInFlight.value, moving);
          expect(flight, moving ? findsOneWidget : findsNothing);
          expect(
            find.byType(ReadingLocationLabel),
            moving ? findsNWidgets(2) : findsOneWidget,
          );
          final opacities = tester.widgetList<Opacity>(
            find.ancestor(of: source, matching: find.byType(Opacity)),
          );
          expect(opacities.any((item) => item.opacity == 0), moving);
          expect(lastDigit(source), original);
          expect(
            find.descendant(
              of: source,
              matching: find.textContaining('$title · Joh 1'),
            ),
            findsOneWidget,
          );
          if (!moving) return;
          expect(reference, findsOneWidget);
          final line = tester.widget<Text>(reference);
          expect(line.maxLines, 1);
          expect(line.softWrap, isFalse);
          expect(line.data, matches(RegExp(r'^Joh(annes)? 1(,\d+)?$')));
          book ??= line.data!.split(' ').first;
          expect(line.data!.split(' ').first, book);
        }

        check(moving: false);
        await tester.drag(
          find.byType(CustomScrollView).first,
          const Offset(0, -95),
        );
        await tester.pump();
        check();
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 48));
          check();
        }
        await tester.pumpAndSettle();
        check();

        final originalReference = controller.reference;
        controller.updateReference({'book': 44, 'chapter': 28, 'verse': 31});
        await tester.pumpAndSettle();
        expect(
          tester.widget<Text>(reference).data,
          hasCutout ? 'Apg 28,31' : 'Apostelgeschichte 28,31',
        );
        expect(
          find.bySemanticsLabel('Apostelgeschichte 28,31'),
          findsOneWidget,
        );
        if (hasCutout) {
          expect(tester.getRect(flight).right, lessThan(100));
        }
        controller.updateReference(originalReference);
        await tester.pumpAndSettle();
        check();
        await tester.tap(flight);
        await tester.pump();
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 48));
          check();
        }
        await tester.pumpAndSettle();
        check(moving: false);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'fits full names first and keeps every digit even with large text',
    (tester) async {
      Future<void> check(
        Json reference,
        double width,
        double scale,
        String expected,
      ) async {
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: Center(
                child: SizedBox(
                  width: width,
                  height: 48,
                  child: ReadingLocationLabel.focused(reference),
                ),
              ),
            ),
          ),
        );
        final label = find.byType(ReadingLocationLabel);
        final line = find.descendant(of: label, matching: find.byType(Text));
        expect(tester.widget<Text>(line).data, expected);
        final paragraph = tester.renderObject<RenderParagraph>(line);
        final box = paragraph
            .getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: expected.length),
            )
            .single
            .toRect();
        final last = paragraph.localToGlobal(box.bottomRight);
        // Glyphs may be snapped to the nearest pixel after scaleDown.
        expect(last.dx, lessThanOrEqualTo(tester.getRect(label).right + .5));
        expect(last.dy, lessThanOrEqualTo(tester.getRect(label).bottom + .5));
      }

      final luke = {'book': 42, 'chapter': 24, 'verse': 48};
      await check(luke, 240, 1, 'Lukas 24,48');
      await check(luke, 48, 2.5, 'Lk 24,48');
      await check({'book': 1, 'chapter': 1}, 220, 1, '1. Mose 1');
      final acts = {'book': 44, 'chapter': 28, 'verse': 30, 'verseEnd': 31};
      await check(acts, 270, 1, 'Apostelgeschichte 28,30-31');
      await check(acts, 72, 1.4, 'Apg 28,30-31');
      await check(acts, 270, 1, 'Apostelgeschichte 28,30-31');
    },
  );
}
