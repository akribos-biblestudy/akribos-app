import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:akribos_app/core/api_client.dart';
import 'package:akribos_app/core/app_scope.dart';
import 'package:akribos_app/core/deep_link.dart';
import 'package:akribos_app/main.dart';
import 'package:akribos_app/features/reader/reader_screen.dart';
import 'package:akribos_app/features/reader/verse_text.dart';
import 'package:akribos_app/features/reader/reader_state.dart';
import 'package:akribos_app/features/reader/reader_local_store.dart';
import 'package:akribos_app/features/documents/documents_screen.dart';
import 'package:akribos_app/widgets/floating_navigation.dart';
import 'package:akribos_app/widgets/fullscreen_app_bar.dart';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:akribos_app/features/search/search_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SeedApi extends AppApi {
  _SeedApi() : super(server: 'https://example.test', cookies: CookieJar());
  final List<String> pageCalls = [];
  final List<String> getCalls = [];
  Completer<Json>? initialReader;
  final Json _seed = asMap(
    jsonDecode(
      File(
        const String.fromEnvironment(
          'AKRIBOS_CAPTURE_BOOTSTRAP',
          defaultValue: 'test/fixtures/bootstrap.json',
        ),
      ).readAsStringSync(),
    ),
  );
  final Json reader = asMap(
    jsonDecode(
      File(
        const String.fromEnvironment(
          'AKRIBOS_CAPTURE_READER',
          defaultValue: 'test/fixtures/reader.json',
        ),
      ).readAsStringSync(),
    ),
  );
  @override
  Future<Json> loadBootstrap() async {
    bootstrap = _seed;
    return bootstrap;
  }

  @override
  Future<Json> page(String path) async {
    pageCalls.add(path);
    if (!path.startsWith('/search') && initialReader != null) {
      final pending = initialReader!;
      initialReader = null;
      return pending.future;
    }
    if (path.startsWith('/search')) return {'query': '', 'results': {}};
    if (path == '/login') return {'pending': null, 'redirectTo': '/account'};
    if (path.startsWith('/help')) return {'topics': [], 'results': []};
    if (Uri.parse(path).path == '/notes') {
      final passage = Uri.parse(path).queryParameters['passage'];
      // The notes page requires an explicit verse or range in a passage filter.
      final invalidPassage = passage != null && !passage.contains(',');
      const first = {
        'id': 'note',
        'kind': 'note',
        'title': 'Persönliche Notiz',
      };
      const last = {
        'id': 'last',
        'kind': 'note',
        'title': 'Notiz zum letzten Vers',
      };
      const other = {
        'id': 'other',
        'kind': 'note',
        'title': 'Notiz zu 1. Mose',
      };
      return {
        'documents': switch (passage) {
          null => [other, first, last],
          'Joh3,1-999' => [first, last],
          'Joh3,36' => [last],
          '1Mo2,1-999' => [other],
          _ => [],
        },
        'filters': {'kind': 'note', 'passage': passage},
        if (invalidPassage) 'filterError': 'passage',
      };
    }
    if (Uri.parse(path).path == '/sermons') {
      return {
        'sermons': [
          {
            'id': 'sermon',
            'kind': 'sermon',
            'title': 'Meine Ausarbeitung',
            'sermonStatus': 'idea',
          },
        ],
        'board': {
          'columns': [
            {'id': 'idea', 'name': 'Ideen'},
          ],
        },
        'filters': {},
      };
    }
    // A finite viewport fixture: live chapter loading is tested against the real server separately.
    for (final column in asMaps(reader['columns'])) {
      asMap(column['initialChapter'])['navigation'] = {
        'previous': null,
        'next': null,
      };
    }
    reader['user'] = _seed['user'];
    return reader;
  }

  @override
  Future<dynamic> get(String path) async {
    getCalls.add(path);
    return {'hits': [], 'total': 0, 'page': 1, 'pageCount': 1};
  }

  @override
  Future<ApiResult> action(String path, String action, Json fields) async =>
      ApiResult(type: 'success', status: 200, data: reader);
  @override
  Future<dynamic> send(String method, String path, {dynamic data}) async => {
    'saved': true,
  };
}

class _PlanApi extends _SeedApi {
  final planActions = <(String, Json)>[];
  @override
  Future<ApiResult> action(String path, String action, Json fields) async {
    planActions.add((action, Map.of(fields)));
    return super.action(path, action, fields);
  }
}

class _NewsApi extends _SeedApi {
  _NewsApi() {
    _seed['user'] = {'id': 'reader'};
    _seed['unreadNews'] = {'id': 'announcement', 'title': 'Neue Werkzeuge'};
  }
  bool subscribed = false;
  final newsWrites = <String>[];

  @override
  Future<Json> page(String path) async {
    if (Uri.parse(path).path != '/news') return super.page(path);
    pageCalls.add(path);
    final second = path.endsWith('page=2');
    return {
      'entries': [
        {
          'id': 'announcement',
          'title': second ? 'Archivbeitrag' : 'Neue Werkzeuge',
          'body': 'Die neuen Funktionen im Detail.',
          'publishedAt': '2026-12-10T12:00:00Z',
          'read': _seed['unreadNews'] == null,
        },
      ],
      'newsletterSubscribed': subscribed,
      'pageNumber': second ? 2 : 1,
      'pageCount': 2,
    };
  }

  @override
  Future<ApiResult> action(String path, String action, Json fields) async {
    if (path != '/news') return super.action(path, action, fields);
    if (action == 'read' && fields['id'] == 'announcement') {
      _seed['unreadNews'] = null;
    }
    if (action == 'subscription') subscribed = fields['subscribed'] == 'true';
    newsWrites.add(action);
    return ApiResult(type: 'success', status: 200, data: {'ok': true});
  }
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  testWidgets(
    'a plan created from More opens its section in the selected existing Bible tab',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _PlanApi();
      addTearDown(api.dispose);
      await tester.pumpWidget(AkribosApp(api: api, enableLinks: false));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Leseplan öffnen'), findsNothing);
      final tile = asMaps(asMap(api.reader['workspace'])['tiles']).first;
      await tester.tap(find.text('Mehr'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lesepläne'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Die ganze Bibel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Weiter'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Plan starten'));
      await tester.tap(find.text('Plan starten'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining(RegExp(r'^0 von 36[56] Leseeinheiten gelesen$')),
        findsOneWidget,
      );
      await tester.tap(find.text('Im Reader lesen'));
      await tester.pumpAndSettle();
      expect(
        api.planActions.any(
          (call) =>
              call.$1 == 'setTabReference' &&
              call.$2['reference'] == '1Mo1' &&
              call.$2['tileId'] == tile['id'] &&
              call.$2['tabId'] == tile['activeTabId'],
        ),
        isTrue,
      );
      expect(find.byTooltip('Leseplan öffnen'), findsOneWidget);
      await tester.tap(find.byTooltip('Leseplan öffnen'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining(RegExp(r'^0 von 36[56] Leseeinheiten gelesen$')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'news hint opens the signed-in archive and writes only on request',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final api = _NewsApi();
      addTearDown(api.dispose);
      await tester.pumpWidget(AkribosApp(api: api, enableLinks: false));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Neu bei Akribos'));
      await tester.pumpAndSettle();
      expect(api.pageCalls, contains('/news?entry=announcement'));
      expect(api.newsWrites, isEmpty);
      await tester.tap(find.text('Newsletter per E-Mail'));
      await tester.pumpAndSettle();
      expect(api.subscribed, isTrue);
      await tester.tap(find.text('Als gelesen markieren'));
      await tester.pumpAndSettle();
      expect(find.text('Als gelesen markieren'), findsNothing);
      expect(api.newsWrites, ['subscription', 'read']);
      await tester.ensureVisible(find.byTooltip('Nächste Seite'));
      await tester.tap(find.byTooltip('Nächste Seite'));
      await tester.pumpAndSettle();
      expect(find.text('Archivbeitrag'), findsOneWidget);
      await tester.tap(find.text('Mehr'));
      await tester.pumpAndSettle();
      expect(find.text('Neu bei Akribos'), findsNothing);
      expect(find.text('Neuigkeiten'), findsOneWidget);
    },
  );

  test('deep links are confined to the configured server', () {
    final server = Uri.parse('https://akribos.de');
    expect(
      appLinkPath(Uri.parse('akribos://open?path=%2FJoh3%2C16'), server),
      '/Joh3,16',
    );
    expect(
      appLinkPath(Uri.parse('https://akribos.de/invites/abc'), server),
      '/invites/abc',
    );
    expect(appLinkPath(Uri.parse('https://evil.test/login'), server), isNull);
    expect(
      appLinkPath(Uri.parse('akribos://open?path=%2F%2Fevil.test'), server),
      isNull,
    );
    expect(
      appLinkPath(Uri.parse('https://user:pass@akribos.de/login'), server),
      isNull,
    );
  });
  for (final width in [320.0, 840.0, 1280.0]) {
    testWidgets(
      'native shell fits $width px and opens account dialog navigation',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final api = _SeedApi();
        addTearDown(api.dispose);
        await tester.pumpWidget(AkribosApp(api: api, enableLinks: false));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.bySemanticsLabel('Akribos – Lesen'), findsOneWidget);
        expect(find.byType(FloatingNavigationBar), findsOneWidget);
        await tester.tap(find.byTooltip('Anmelden'));
        await tester.pumpAndSettle();
        expect(find.text('Willkommen bei Akribos'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
  testWidgets(
    'iPhone keeps one header beside the island on reader, More, news and About',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(402, 874);
      tester.view.devicePixelRatio = 1;
      const insets = FakeViewPadding(top: 62, bottom: 34);
      tester.view.padding = insets;
      tester.view.viewPadding = insets;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      final api = _NewsApi().._seed['unreadNews'] = null;
      addTearDown(api.dispose);
      await tester.pumpWidget(AkribosApp(api: api, enableLinks: false));
      await tester.pumpAndSettle();
      final header = find.byType(FullscreenAppBar);
      final back = find.descendant(
        of: header,
        matching: find.byTooltip('Zurück'),
      );
      final logo = find.bySemanticsLabel('Akribos – Lesen');
      final account = find.byTooltip('Konto');
      final surface = find.byKey(const ValueKey('floating-navigation-surface'));
      void checkHeader({bool subpage = false}) {
        final leading = subpage ? back : logo;
        expect(tester.getSize(header).height, 62);
        expect(tester.getCenter(leading).dy, 31);
        expect(tester.getCenter(account).dy, 31);
        expect(tester.getRect(leading).right, lessThanOrEqualTo(121));
        expect(tester.getRect(account).left, greaterThanOrEqualTo(281));
        if (subpage) {
          expect(logo, findsNothing);
        } else {
          expect(tester.getSize(logo).width, greaterThanOrEqualTo(95));
        }
        expect(tester.getSize(leading).width, greaterThanOrEqualTo(48));
        expect(leading.hitTestable(), findsOneWidget);
        expect(account.hitTestable(), findsOneWidget);
        expect(874 - tester.getBottomLeft(surface).dy, 34);
      }

      checkHeader();
      final viewport = find.byType(CustomScrollView).hitTestable().first;
      expect(
        MediaQuery.paddingOf(tester.element(viewport)).bottom,
        greaterThanOrEqualTo(874 - tester.getTopLeft(surface).dy),
      );
      await tester.tap(find.text('Mehr'));
      await tester.pumpAndSettle();
      checkHeader();
      for (final title in ['Neuigkeiten', 'Über Akribos']) {
        await tester.ensureVisible(find.text(title));
        await tester.tap(find.text(title));
        await tester.pumpAndSettle();
        checkHeader(subpage: true);
        await tester.tap(back);
        await tester.pumpAndSettle();
        checkHeader();
      }
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'the reading target follows a reported island and clears the landscape inset',
    (tester) async {
      final slot = GlobalKey();
      const title = SizedBox(width: 108, height: 48);
      const account = SizedBox.square(dimension: 48);
      Future<void> layout(
        Size size,
        EdgeInsets insets,
        List<ui.DisplayFeature> features,
      ) async {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: size,
                viewPadding: insets,
                displayFeatures: features,
              ),
              child: Align(
                alignment: Alignment.topCenter,
                child: FullscreenAppBar(
                  visible: true,
                  readingSlot: slot,
                  title: title,
                  account: account,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      const island = Rect.fromLTRB(134, 13, 268, 53);
      await layout(const Size(402, 874), const EdgeInsets.only(top: 62), const [
        ui.DisplayFeature(
          bounds: island,
          type: ui.DisplayFeatureType.cutout,
          state: ui.DisplayFeatureState.unknown,
        ),
      ]);
      for (final item in [
        find.byWidget(title),
        find.byWidget(account),
        find.byKey(slot),
      ]) {
        final rect = tester.getRect(item);
        expect(rect.center.dy, island.center.dy);
        expect(rect.overlaps(island), isFalse);
      }
      await layout(
        const Size(375, 812),
        const EdgeInsets.only(top: 44),
        const [],
      );
      expect(tester.getRect(find.byWidget(title)).right, lessThanOrEqualTo(85));
      expect(tester.getSize(find.byKey(slot)).width, greaterThanOrEqualTo(48));
      await layout(
        const Size(874, 402),
        const EdgeInsets.symmetric(horizontal: 62),
        const [],
      );
      expect(tester.getRect(find.byKey(slot)).left, greaterThan(62));
      expect(tester.getRect(find.byWidget(account)).right, lessThan(874 - 62));
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets('fullscreen header uses the space beside the camera cutout', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 36);
    tester.view.viewPadding = const FakeViewPadding(top: 36);
    const cutout = Rect.fromLTRB(112, 0, 278, 36);
    tester.view.displayFeatures = const [
      ui.DisplayFeature(
        bounds: cutout,
        type: ui.DisplayFeatureType.cutout,
        state: ui.DisplayFeatureState.unknown,
      ),
    ];
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    addTearDown(tester.view.resetDisplayFeatures);
    final api = _SeedApi();
    final initial = asMap(
      asMaps(api.reader['columns']).first['initialChapter'],
    );
    final chapter = asMap(initial['chapter']);
    final row = asMaps(chapter['rows']).first;
    final cell = asMaps(row['cells']).single;
    chapter['rows'] = [
      for (var verse = 1; verse <= 36; verse++)
        {
          ...row,
          'verse': verse,
          'cells': [
            {...cell, 'verse': verse, 'verseEnd': null, 'heading': null},
          ],
        },
    ];
    addTearDown(api.dispose);
    await tester.pumpWidget(AkribosApp(api: api, enableLinks: false));
    await tester.pumpAndSettle();

    final header = find.byType(FullscreenAppBar);
    final logo = find.bySemanticsLabel('Akribos – Lesen');
    final account = find.byTooltip('Anmelden');
    expect(tester.getTopLeft(header).dy, 0);
    expect(tester.getRect(logo).right, lessThan(cutout.left));
    expect(tester.getRect(account).left, greaterThan(cutout.right));
    expect(tester.getRect(logo).left, greaterThanOrEqualTo(16));
    expect(tester.getRect(account).right, lessThanOrEqualTo(374));
    expect(tester.getCenter(logo).dy, lessThan(cutout.bottom));
    expect(tester.getCenter(account).dy, lessThan(cutout.bottom));

    final viewport = find.byType(CustomScrollView).hitTestable().first;
    final normalTop = tester.getTopLeft(viewport).dy;
    final controller = tester.widget<CustomScrollView>(viewport).controller!;
    final paragraph = find.byType(VerseText).first;
    double paragraphOrigin() =>
        tester.getTopLeft(paragraph).dy + controller.position.pixels;
    final textOrigin = paragraphOrigin();
    final logoCenter = tester.getCenter(logo);
    final headerHeight = tester.getSize(header).height;
    final originKey = tester
        .widget<ReaderScreen>(find.byType(ReaderScreen).first)
        .controller!
        .readingLocationOrigin;
    final origin = tester.getCenter(find.byKey(originKey));
    expect(find.byTooltip('Tab-Einstellungen').hitTestable(), findsOneWidget);
    await tester.drag(viewport, const Offset(0, -180));
    await tester.pump();
    final location = find.byTooltip('Lesemenüs einblenden');
    final flightStart = tester.getCenter(location);
    await tester.pump(const Duration(milliseconds: 125));
    final midpoint = tester.getCenter(location);
    final midpointTextOrigin = paragraphOrigin();
    await tester.pumpAndSettle();
    final destination = tester.getCenter(location);
    expect(flightStart.dx, closeTo(origin.dx, 1));
    expect(flightStart.dy, closeTo(origin.dy, 1));
    expect(midpoint.dx, inExclusiveRange(destination.dx, flightStart.dx));
    expect(midpoint.dy, inExclusiveRange(destination.dy, flightStart.dy));
    expect(destination.dy, closeTo(logoCenter.dy, 1));
    expect(midpointTextOrigin, closeTo(textOrigin, 1));
    expect(paragraphOrigin(), closeTo(textOrigin, 1));
    expect(tester.getSize(header).height, headerHeight);
    expect(
      tester.getRect(location).left - tester.getRect(header).left,
      greaterThan(30),
    );
    expect(logo, findsNothing);
    expect(account, findsNothing);
    expect(find.byTooltip('Tab-Einstellungen').hitTestable(), findsNothing);
    final locationRef = find.descendant(
      of: location,
      matching: find.textContaining(RegExp(r'^Joh 3,[0-9]+$')),
    );
    expect(locationRef, findsOneWidget);
    final referenceText = tester.widget<Text>(locationRef);
    expect(
      referenceText.style?.color,
      Theme.of(tester.element(locationRef)).colorScheme.primary,
    );
    expect(
      find.descendant(
        of: location,
        matching: find.textContaining('Testübersetzung'),
      ),
      findsNothing,
    );
    final initialLocation = tester.widget<Text>(locationRef).data;
    final readingTop = tester.getTopLeft(viewport).dy;
    expect(readingTop, greaterThanOrEqualTo(cutout.bottom));
    expect(readingTop, normalTop);
    expect(tester.getRect(location).right, lessThan(cutout.left));
    expect(tester.getCenter(location).dy, lessThan(cutout.bottom));

    await tester.dragFrom(
      tester.getBottomLeft(viewport) + const Offset(140, -60),
      const Offset(0, -500),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(locationRef).data, isNot(initialLocation));

    await tester.tap(location);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 125));
    final returnMidpoint = tester.getCenter(location);
    expect(returnMidpoint.dx, inExclusiveRange(destination.dx, origin.dx));
    expect(returnMidpoint.dy, inExclusiveRange(destination.dy, origin.dy));
    await tester.pumpAndSettle();
    expect(paragraphOrigin(), closeTo(textOrigin, 1));
    expect(logo, findsOneWidget);
    expect(account, findsOneWidget);
    expect(find.byTooltip('Tab-Einstellungen').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'sliding from Lesen past Tabs only opens the final destination after the guard',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final api = _SeedApi();
      addTearDown(api.dispose);
      await tester.pumpWidget(AkribosApp(api: api, enableLinks: false));
      await tester.pumpAndSettle();
      final reader = find.byType(ReaderScreen);
      final scope = AppScope.of(tester.element(reader));
      final owner = Object();
      var attempts = 0;
      scope.setNavigationGuard(owner, () async => ++attempts == 2);
      await tester.pumpAndSettle();
      Offset center(String label) =>
          tester.getCenter(find.byKey(ValueKey('navigation-$label')));
      for (var attempt = 0; attempt < 2; attempt++) {
        final finger = await tester.startGesture(center('Lesen'));
        await tester.pump(const Duration(milliseconds: 650));
        await finger.moveTo(center('Tabs'));
        await tester.pumpAndSettle();
        expect(reader, findsOneWidget);
        expect(attempts, attempt);
        await finger.moveTo(center('Mehr'));
        await tester.pump();
        expect(attempts, attempt);
        await finger.up();
        await tester.pumpAndSettle();
        expect(attempts, attempt + 1);
        expect(
          find.text('Dein Studium'),
          attempt == 0 ? findsNothing : findsOneWidget,
        );
        expect(
          tester
              .getCenter(find.byKey(const ValueKey('navigation-indicator')))
              .dx,
          closeTo(center(attempt == 0 ? 'Lesen' : 'Mehr').dx, 1),
        );
      }
      scope.setNavigationGuard(owner, null);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'section switches retain the reader and search without new page loads',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _SeedApi();
      addTearDown(api.dispose);
      await tester.pumpWidget(AkribosApp(api: api, enableLinks: false));
      await tester.pumpAndSettle();
      final readerCalls = api.pageCalls.length;
      await tester.tap(find.text('Suchen'));
      await tester.pumpAndSettle();
      expect(find.byType(SearchScreen), findsOneWidget);
      expect(api.pageCalls.any((p) => p.startsWith('/search')), isFalse);
      await tester.tap(find.text('Lesen'));
      await tester.pumpAndSettle();
      expect(api.pageCalls.length, readerCalls);
      await tester.tap(find.text('Suchen'));
      await tester.pumpAndSettle();
      expect(api.pageCalls.length, readerCalls);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'navbar search reruns the retained query only in the newly visible Reader translation',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _SeedApi();
      addTearDown(api.dispose);
      final secondResource = asMaps(api.reader['readerResources'])
          .firstWhere((resource) => resource['id'] == 'SEEDPLAIN');
      final workspace = asMap(api.reader['workspace']);
      final secondTile = asMaps(workspace['tiles'])[1];
      asMaps(secondTile['tabs']).single['resourceId'] = secondResource['id'];
      final columns = asMaps(api.reader['columns']);
      columns[1]['resource'] = secondResource;
      columns[1]['initialChapter'] = jsonDecode(
        jsonEncode(columns[0]['initialChapter']),
      );
      api.reader['readerState'] = encodeReaderState(workspace, {}, '');
      final local = ReaderLocalStore(origin: api.origin, userId: null);
      FlutterSecureStorage.setMockInitialValues({
        local.storageKey: jsonEncode({
          'version': 1,
          'path': readerPath(workspace, asString(api.reader['readerState'])),
          'layoutSizes': {},
        }),
      });
      await tester.pumpWidget(AkribosApp(api: api, enableLinks: false));
      await tester.pumpAndSettle();
      final nav = find.byType(FloatingNavigationBar);
      Future<void> select(String label) async {
        await tester.tap(find.descendant(of: nav, matching: find.text(label)));
        await tester.pumpAndSettle();
      }

      List<Uri> searches() => api.getCalls
          .map(Uri.parse)
          .where((uri) => uri.path == '/api/reader/search')
          .toList();

      await select('Suchen');
      expect(find.text('Testübersetzung'), findsOneWidget);
      expect(searches(), isEmpty);
      final query = find.descendant(
        of: find.byType(SearchBox),
        matching: find.byType(TextField),
      );
      await tester.enterText(query, 'Liebe');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(searches(), hasLength(1));
      expect(searches().single.queryParameters, {
        'q': 'Liebe',
        'resource': 'SEEDDE',
        'page': '1',
      });

      await select('Lesen');
      await tester.drag(find.byType(PageView), const Offset(-350, 0));
      await tester.pumpAndSettle();
      expect(find.text('Schlicht Tab · Joh 3,16'), findsOneWidget);
      expect(
        searches(),
        hasLength(1),
        reason: 'Switching Reader tabs must not run a hidden search.',
      );
      await select('Suchen');
      expect(find.text('Testübersetzung schlicht (Schlicht)'), findsOneWidget);
      expect(tester.widget<TextField>(query).controller!.text, 'Liebe');
      expect(searches(), hasLength(2));
      expect(searches().last.queryParameters, {
        'q': 'Liebe',
        'resource': 'SEEDPLAIN',
      });
      expect(
        api.pageCalls.any((path) => Uri.parse(path).path == '/search'),
        isFalse,
      );
      expect(
        searches().every(
          (uri) => uri.queryParametersAll['resource']!.length == 1,
        ),
        isTrue,
      );

      await select('Lesen');
      await select('Suchen');
      expect(
        searches(),
        hasLength(2),
        reason: 'Revisiting the same selected resource retains its result.',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'notes destination returns from preparations while preserving navigation guards',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _SeedApi();
      api._seed['user'] = {'id': 'reader'};
      addTearDown(api.dispose);
      await tester.pumpWidget(AkribosApp(api: api, enableLinks: false));
      await tester.pumpAndSettle();
      final nav = find.byType(FloatingNavigationBar);
      Future<void> select(String label) async {
        await tester.tap(find.descendant(of: nav, matching: find.text(label)));
        await tester.pumpAndSettle();
      }

      final notesTab = find.widgetWithText(TextButton, 'Notizen');
      final preparationsTab = find.widgetWithText(TextButton, 'Ausarbeitungen');
      Future<void> openPreparations() async {
        await tester.tap(preparationsTab);
        await tester.pumpAndSettle();
      }

      await select('Notizen');
      expect(find.byTooltip('Zurück'), findsNothing);
      expect(preparationsTab, findsOneWidget);
      expect(tester.widget<TextButton>(notesTab).onPressed, isNull);
      await tester.tap(find.byTooltip('Weitere Optionen'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(PopupMenuItem<String>, 'Papierkorb'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(PopupMenuItem<String>, 'Ausarbeitungen'),
        findsNothing,
      );
      expect(find.text('Aktuelles Kapitel'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await openPreparations();
      expect(find.text('Meine Ausarbeitung'), findsOneWidget);
      expect(tester.widget<TextButton>(preparationsTab).onPressed, isNull);
      await tester.tap(notesTab);
      await tester.pumpAndSettle();
      expect(Uri.parse(api.pageCalls.last).queryParameters, {
        'kind': 'note',
        'passage': 'Joh3,1-999',
      });
      expect(tester.widget<TextButton>(notesTab).onPressed, isNull);
      expect(find.text('Persönliche Notiz'), findsOneWidget);
      expect(find.text('Meine Ausarbeitung'), findsNothing);
      await openPreparations();
      expect(find.text('Meine Ausarbeitung'), findsOneWidget);
      final scope = AppScope.of(tester.element(find.byType(DocumentsScreen)));
      final owner = Object();
      var allowLeave = false;
      var guardCalls = 0;
      scope.setNavigationGuard(owner, () async {
        guardCalls++;
        return allowLeave;
      });
      final before = api.pageCalls.length;
      await select('Notizen');
      expect(guardCalls, 1);
      expect(api.pageCalls.length, before);
      expect(find.text('Meine Ausarbeitung'), findsOneWidget);
      allowLeave = true;
      await select('Notizen');
      expect(guardCalls, 2);
      expect(tester.widget<TextButton>(notesTab).onPressed, isNull);
      scope.setNavigationGuard(owner, null);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'chapter notes can be disabled and stay disabled across navigation and restart',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final api = _SeedApi();
      api._seed['user'] = {'id': 'reader'};
      addTearDown(api.dispose);
      await tester.pumpWidget(AkribosApp(api: api, enableLinks: false));
      await tester.pumpAndSettle();
      Future<void> select(String label) async {
        await tester.tap(
          find.descendant(
            of: find.byType(FloatingNavigationBar),
            matching: find.text(label),
          ),
        );
        await tester.pumpAndSettle();
      }

      await select('Notizen');
      expect(
        find.byKey(const ValueKey('notes-current-chapter')),
        findsOneWidget,
      );
      expect(find.text('Persönliche Notiz'), findsOneWidget);
      expect(find.text('Notiz zum letzten Vers'), findsOneWidget);
      expect(find.text('Notiz zu 1. Mose'), findsNothing);
      await tester.tap(find.byTooltip('Kapitelbeschränkung aufheben'));
      await tester.pumpAndSettle();
      expect(Uri.parse(api.pageCalls.last).queryParameters, {'kind': 'note'});
      expect(find.text('Notiz zu 1. Mose'), findsOneWidget);
      await select('Lesen');
      await select('Notizen');
      expect(find.byKey(const ValueKey('notes-current-chapter')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(AkribosApp(api: api, enableLinks: false));
      await tester.pumpAndSettle();
      await select('Notizen');
      expect(find.byKey(const ValueKey('notes-current-chapter')), findsNothing);
      expect(Uri.parse(api.pageCalls.last).queryParameters, {'kind': 'note'});
      await tester.tap(find.byTooltip('Filtern'));
      await tester.pumpAndSettle();
      final chapterSwitch = find.byType(SwitchListTile);
      expect(find.text('Aktuelles Kapitel'), findsOneWidget);
      expect(tester.widget<SwitchListTile>(chapterSwitch).value, isFalse);
      expect(find.widgetWithText(TextFormField, 'Bibelstelle'), findsOneWidget);
      await tester.tap(chapterSwitch);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextFormField, 'Bibelstelle'), findsNothing);
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(Uri.parse(api.pageCalls.last).queryParameters, {'kind': 'note'});

      await tester.tap(find.byTooltip('Filtern'));
      await tester.pumpAndSettle();
      await tester.tap(chapterSwitch);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Suchtext'),
        'Gnade',
      );
      await tester.tap(find.text('Anwenden'));
      await tester.pumpAndSettle();
      expect(Uri.parse(api.pageCalls.last).queryParameters, {
        'kind': 'note',
        'q': 'Gnade',
        'passage': 'Joh3,1-999',
      });
      expect(
        find.byKey(const ValueKey('notes-current-chapter')),
        findsOneWidget,
      );
      final scope = AppScope.of(tester.element(find.byType(DocumentsScreen)));
      await scope.open('/notes?passage=Joh3%2C36&resource=SEEDDE');
      await tester.pumpAndSettle();
      expect(Uri.parse(api.pageCalls.last).queryParameters, {
        'kind': 'note',
        'passage': 'Joh3,36',
        'resource': 'SEEDDE',
      });
      expect(find.byKey(const ValueKey('notes-current-chapter')), findsNothing);
      expect(find.text('Notiz zum letzten Vers'), findsOneWidget);
      expect(find.text('Persönliche Notiz'), findsNothing);
      final workspace = asMap(api.reader['workspace']);
      final tile = asMaps(workspace['tiles'])
          .firstWhere((t) => t['id'] == workspace['focusedTileId']);
      activeTab(tile)['reference'] = {'book': 1, 'chapter': 2, 'verse': 4};
      await scope.open('/1Mo2,4');
      await tester.pumpAndSettle();
      await select('Notizen');
      expect(
        Uri.parse(api.pageCalls.last).queryParameters['passage'],
        '1Mo2,1-999',
      );
      expect(find.text('Notiz zu 1. Mose'), findsOneWidget);
      expect(find.text('Notiz zum letzten Vers'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'removed mobile routes fall back to libraries and help stays app-specific',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final api = _SeedApi();
      api._seed['user'] = {'id': 'reader'};
      addTearDown(api.dispose);
      await tester.pumpWidget(AkribosApp(api: api, enableLinks: false));
      await tester.pumpAndSettle();
      final scope = AppScope.of(tester.element(find.byType(Scaffold).first));
      await scope.open('/notes/import?old=1');
      await tester.pumpAndSettle();
      expect(Uri.parse(api.pageCalls.last).queryParameters, {
        'kind': 'note',
        'passage': 'Joh3,1-999',
      });
      expect(find.widgetWithText(TextButton, 'Notizen'), findsOneWidget);
      await scope.open('/sermons/templates');
      await tester.pumpAndSettle();
      expect(api.pageCalls.last, '/sermons');
      expect(find.text('Meine Ausarbeitung'), findsOneWidget);
      expect(find.byTooltip('Schritt bearbeiten'), findsNothing);
      expect(
        api.pageCalls.any(
          (p) =>
              p.startsWith('/notes/import') ||
              p.startsWith('/sermons/templates'),
        ),
        isFalse,
      );
      await scope.open('/menu');
      await tester.pumpAndSettle();
      for (final removed in [
        'Ausarbeitungen',
        'Notizen importieren',
        'Vorlagen',
        'Datenschutz',
        'Impressum',
        'Akribos-Link öffnen',
      ]) {
        expect(find.text(removed), findsNothing);
      }
      expect(find.text('Über Akribos'), findsOneWidget);
      await scope.open('/help/reading/old-web-guide');
      await tester.pumpAndSettle();
      expect(find.text('Wie erstelle ich einen Leseplan?'), findsOneWidget);
      expect(api.pageCalls.any((p) => p.startsWith('/help')), isFalse);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'floating navigation stays inset and opens the reader tab overview',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _SeedApi();
      addTearDown(api.dispose);
      await tester.pumpWidget(AkribosApp(api: api, enableLinks: false));
      await tester.pumpAndSettle();
      final surface = find.byKey(const ValueKey('floating-navigation-surface'));
      expect(915 - tester.getBottomLeft(surface).dy, 18);
      await tester.tap(find.text('Tabs'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Testübersetzung'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('hidden canonical reader redirect preserves the visible search', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final api = _SeedApi();
    addTearDown(api.dispose);
    final pending = Completer<Json>();
    api.initialReader = pending;
    await tester.pumpWidget(AkribosApp(api: api, enableLinks: false));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Suchen'));
    await tester.pumpAndSettle();
    pending.completeError(const AppRedirect('/Joh1'));
    await tester.pumpAndSettle();
    expect(find.byType(SearchScreen), findsOneWidget);
    final loaded = api.pageCalls.length;
    expect(api.pageCalls.last, contains('/Joh1?layout='));
    expect(api.pageCalls.last, contains('workspaceDetached=true'));
    await tester.tap(find.text('Lesen'));
    await tester.pumpAndSettle();
    expect(api.pageCalls.length, loaded);
    expect(find.byType(ReaderScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'explicit reader opening reloads an identical URL and respects guards',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final api = _SeedApi();
      addTearDown(api.dispose);
      await tester.pumpWidget(AkribosApp(api: api, enableLinks: false));
      await tester.pumpAndSettle();
      var scope = AppScope.of(tester.element(find.byType(ReaderScreen)));
      final before = api.pageCalls.length;
      await scope.open('/');
      await tester.pumpAndSettle();
      expect(api.pageCalls.length, before + 1);
      scope = AppScope.of(tester.element(find.byType(ReaderScreen)));
      final owner = Object();
      scope.setNavigationGuard(owner, () async => false);
      await tester.tap(find.text('Suchen'));
      await tester.pumpAndSettle();
      expect(api.pageCalls, isNot(contains('/search')));
      scope.setNavigationGuard(owner, null);
      await tester.tap(find.text('Suchen'));
      await tester.pumpAndSettle();
      expect(find.byType(SearchScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'guest settings expose local text presentation without account loading',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(320, 844);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final api = _SeedApi();
      addTearDown(api.dispose);
      await tester.pumpWidget(AkribosApp(api: api, enableLinks: false));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mehr'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Einstellungen'));
      await tester.tap(find.text('Einstellungen'));
      await tester.pumpAndSettle();
      expect(find.text('Textdarstellung'), findsOneWidget);
      expect(
        find.text('Zusammenhängende Absätze im Blocksatz.'),
        findsOneWidget,
      );
      expect(find.widgetWithText(ListTile, 'Versweise'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Fließtext'), findsOneWidget);
      expect(
        api.pageCalls.any(
          (path) => path.startsWith('/account') || path.startsWith('/settings'),
        ),
        isFalse,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'E-Ink preference survives restart and also reaches dialogs above navigator',
    (tester) async {
      SharedPreferences.setMockInitialValues({'eInk': true});
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _SeedApi();
      addTearDown(api.dispose);
      await tester.pumpWidget(AkribosApp(api: api, enableLinks: false));
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(Scaffold).first);
      expect(AppScope.of(context).eInk, isTrue);
      expect(MediaQuery.of(context).disableAnimations, isTrue);
      expect(Theme.of(context).colorScheme.primary, Colors.black);
      final result = showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          content: Text(
            AppScope.of(context).eInk ? 'E-Ink verfügbar' : 'Fehlt',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('E-Ink verfügbar'), findsOneWidget);
      Navigator.of(tester.element(find.byType(AlertDialog))).pop(true);
      await tester.pumpAndSettle();
      expect(await result, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('capture reproducible seeded Flutter reading views', (
    tester,
  ) async {
    if (!const bool.fromEnvironment('AKRIBOS_SCREENSHOTS')) return;
    await tester.runAsync(() async {
      final reading = FontLoader('AkribosText')
        ..addFont(rootBundle.load('assets/fonts/akribos-text-regular.ttf'));
      final controls = FontLoader('Roboto')
        ..addFont(
          File('/usr/share/fonts/noto/NotoSans-Regular.ttf')
              .readAsBytes()
              .then((bytes) => ByteData.sublistView(bytes)),
        );
      final icons = FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await reading.load();
      await controls.load();
      await icons.load();
    });
    for (final entry in [
      ('phone', 390.0, 844.0, false),
      ('phone-dark', 390.0, 844.0, false),
      ('tablet', 1280.0, 900.0, false),
      ('eink', 1200.0, 900.0, true),
    ]) {
      SharedPreferences.setMockInitialValues({
        'eInk': entry.$4,
        'theme': entry.$1 == 'phone-dark' ? 'dark' : 'light',
      });
      tester.view.physicalSize = Size(entry.$2, entry.$3);
      tester.view.devicePixelRatio = 1;
      final boundary = GlobalKey();
      final api = _SeedApi();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: AkribosApp(
            key: ValueKey(entry.$1),
            api: api,
            enableLinks: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => precacheImage(
          const AssetImage('assets/brand/wordmark.png'),
          tester.element(find.byType(Scaffold).first),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.runAsync(() async {
        final render =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await render.toImage(pixelRatio: 1);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await Directory('docs/screenshots').create(recursive: true);
        await File('docs/screenshots/${entry.$1}.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
      if (entry.$1 == 'phone') {
        await tester.tap(find.text('Tabs'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.runAsync(() async {
          final render =
              boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final capture = await render.toImage(pixelRatio: 1);
          final bytes = await capture.toByteData(
            format: ui.ImageByteFormat.png,
          );
          await File('docs/screenshots/phone-tabs.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
          capture.dispose();
        });
      }
      await tester.pumpWidget(const SizedBox.shrink());
      api.dispose();
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
