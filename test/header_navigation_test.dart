import 'package:akribos_app/core/api_client.dart';
import 'package:akribos_app/core/app_scope.dart';
import 'package:akribos_app/features/reader/reader_screen.dart';
import 'package:akribos_app/main.dart';
import 'package:akribos_app/widgets/fullscreen_app_bar.dart';
import 'package:akribos_app/widgets/ios_back_edge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'reader/native_reader_test.dart' show ReaderApi, readerFixture;

class _Guest extends ReaderApi {
  _Guest() : super(readerFixture()..remove('user'));

  @override
  Future<Json> loadBootstrap() async => bootstrap;

  @override
  Future<Json> page(String path) async {
    switch (Uri.parse(path).path) {
      case '/lists':
        throw const AppRedirect('/login?redirectTo=%2Flists');
      case '/notes':
        throw const AppRedirect('/login?redirectTo=%2Fnotes');
      case '/login':
        return {'pending': null, 'redirectTo': '/notes'};
      case '/help':
        return {'topics': [], 'results': []};
    }
    return super.page(path);
  }
}

void main() {
  final back = find.descendant(
    of: find.byType(FullscreenAppBar),
    matching: find.byTooltip('Zurück'),
  );
  Future<void> start(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = _Guest();
    addTearDown(api.dispose);
    await tester.pumpWidget(AkribosApp(api: api, enableLinks: false));
    await tester.pumpAndSettle();
  }

  Future<void> swipe(
    WidgetTester tester, {
    double x = 2,
    Offset travel = const Offset(298, 4),
  }) async {
    await tester.timedDragFrom(
      Offset(x, 380),
      travel,
      const Duration(milliseconds: 450),
    );
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, String label) async {
    final target = find.text(label).first;
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'iOS only offers back on subpages and honours guards and cancelled edge drags',
    (tester) async {
      await start(tester);
      expect(back, findsNothing);
      expect(find.byType(IosBackEdge), findsNothing);
      await swipe(tester);
      expect(find.byType(ReaderScreen), findsOneWidget);
      await open(tester, 'Mehr');
      expect(back, findsNothing);
      await open(tester, 'Lesepläne');
      expect(back, findsOneWidget);
      await open(tester, 'Die ganze Bibel');
      expect(find.text('Leseplan erstellen'), findsOneWidget);
      // Flutter owns interactive pop for the separately pushed creation route.
      await swipe(tester);
      expect(find.text('Meine Pläne'), findsOneWidget);
      await open(tester, 'Die ganze Bibel');
      await open(tester, 'Weiter');
      await open(tester, 'Plan starten');
      expect(find.text('Abschnitte'), findsOneWidget);
      expect(back, findsOneWidget);
      await swipe(tester, travel: const Offset(80, 5));
      await swipe(tester, travel: const Offset(180, 130));
      await swipe(tester, x: 60);
      expect(find.text('Abschnitte'), findsOneWidget);
      final scope = AppScope.of(tester.element(find.text('Abschnitte')));
      final owner = Object();
      scope.setNavigationGuard(owner, () async => false);
      tester.binding.scheduleFrame();
      await tester.pumpAndSettle();
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.text('Abschnitte'), findsOneWidget);
      expect(find.byType(IosBackEdge), findsNothing);
      scope.setNavigationGuard(owner, null);
      tester.binding.scheduleFrame();
      await tester.pumpAndSettle();
      expect(find.byType(IosBackEdge), findsOneWidget);
      await swipe(tester);
      expect(find.text('Meine Pläne'), findsOneWidget);
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.text('Dein Studium'), findsOneWidget);
      expect(back, findsNothing);
      await open(tester, 'Sammlungen');
      expect(find.text('Willkommen bei Akribos'), findsOneWidget);
      await swipe(tester);
      expect(find.text('Dein Studium'), findsOneWidget);
      await open(tester, 'Einstellungen');
      expect(back, findsOneWidget);
      await swipe(tester);
      expect(find.text('Dein Studium'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'guest notes redirect and direct login return to reader on both platforms',
    (tester) async {
      await start(tester);
      final ios =
          Theme.of(tester.element(find.byType(FullscreenAppBar))).platform ==
          TargetPlatform.iOS;
      for (final guestNotes in [true, false]) {
        if (guestNotes) {
          await open(tester, 'Notizen');
        } else {
          await tester.tap(find.byTooltip('Anmelden'));
          await tester.pumpAndSettle();
        }
        expect(find.text('Willkommen bei Akribos'), findsOneWidget);
        expect(back, ios ? findsOneWidget : findsNothing);
        if (ios) {
          await swipe(tester);
        } else {
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        }
        expect(find.byType(ReaderScreen), findsOneWidget);
        expect(back, findsNothing);
      }
      if (!ios) {
        await open(tester, 'Mehr');
        await open(tester, 'Lesepläne');
        expect(back, findsNothing);
        expect(find.byType(IosBackEdge), findsNothing);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Dein Studium'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant(<TargetPlatform>{
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );
}
