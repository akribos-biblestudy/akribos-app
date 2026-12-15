import 'package:akribos_app/theme/akribos_theme.dart';
import 'package:akribos_app/widgets/floating_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const destinations = [
  FloatingNavigationDestination(
    label: 'Lesen',
    icon: Icon(Icons.menu_book_outlined),
  ),
  FloatingNavigationDestination(label: 'Suchen', icon: Icon(Icons.search)),
  FloatingNavigationDestination(label: 'Tabs', icon: Icon(Icons.tab)),
  FloatingNavigationDestination(label: 'Notizen', icon: Icon(Icons.edit_note)),
  FloatingNavigationDestination(label: 'Mehr', icon: Icon(Icons.more_horiz)),
];

Widget frame({
  double scale = 1,
  double keyboard = 0,
  bool eInk = false,
  bool highContrast = false,
  TextDirection direction = TextDirection.ltr,
  ValueChanged<int>? onSelected,
}) => MaterialApp(
  theme: buildAkribosTheme(Brightness.light, eInk: eInk),
  home: MediaQuery(
    data: MediaQueryData(
      textScaler: TextScaler.linear(scale),
      highContrast: highContrast,
      viewInsets: EdgeInsets.only(bottom: keyboard),
      padding: const EdgeInsets.only(bottom: 24),
    ),
    child: Scaffold(
      extendBody: true,
      body: const Text('Inhalt'),
      bottomNavigationBar: Directionality(
        textDirection: direction,
        child: FloatingNavigationBar(
          destinations: destinations,
          selectedIndex: 0,
          onSelected: onSelected ?? (_) {},
          eInk: eInk,
        ),
      ),
    ),
  ),
);

void main() {
  test(
    'theme uses explicit PWA paper colors and separate heading typography',
    () {
      final light = buildAkribosTheme(Brightness.light);
      final dark = buildAkribosTheme(Brightness.dark);
      expect(light.scaffoldBackgroundColor, const Color(0xfff8f7f2));
      expect(light.colorScheme.surface, const Color(0xfffffefa));
      expect(light.colorScheme.primary, const Color(0xff2a6b28));
      expect(dark.scaffoldBackgroundColor, const Color(0xff111512));
      expect(dark.colorScheme.surface, const Color(0xff171c18));
      expect(light.textTheme.headlineMedium!.fontFamily, 'AkribosText');
      expect(light.colorScheme.surfaceTint, Colors.transparent);
    },
  );

  testWidgets(
    'five destinations fit 320px and 200 percent text with accessible targets',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final semantics = tester.ensureSemantics();
      int? selection;
      await tester.pumpWidget(
        frame(scale: 2, onSelected: (index) => selection = index),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final bar = tester.getRect(
        find.byKey(const ValueKey('floating-navigation-surface')),
      );
      expect(bar.left, 16);
      expect(bar.right, 304);
      expect(800 - bar.bottom, 24 + 18);
      for (final destination in destinations) {
        final target = find.byKey(ValueKey('navigation-${destination.label}'));
        expect(tester.getSize(target).width, greaterThanOrEqualTo(48));
        expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
        expect(find.bySemanticsLabel(destination.label), findsOneWidget);
      }
      expect(
        tester.getSemantics(find.byKey(const ValueKey('navigation-Lesen'))),
        matchesSemantics(
          label: 'Lesen',
          isButton: true,
          isSelected: true,
          hasSelectedState: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      await tester.tap(find.byKey(const ValueKey('navigation-Notizen')));
      expect(selection, 3);
      semantics.dispose();
    },
  );

  final reader = find.byKey(const ValueKey('navigation-Lesen'));
  final tabs = find.byKey(const ValueKey('navigation-Tabs'));
  final more = find.byKey(const ValueKey('navigation-Mehr'));
  final indicator = find.byKey(const ValueKey('navigation-indicator'));

  testWidgets(
    'the pale green indicator has a light upper edge and a soft shadow',
    (tester) async {
      await tester.pumpWidget(frame());
      final decoration =
          tester.widget<DecoratedBox>(indicator).decoration as BoxDecoration;
      expect(decoration.border, isNull);
      final edges = decoration.boxShadow!;
      expect(
        edges.any((edge) => edge.offset.dy < 0 && edge.color.r == 1),
        isTrue,
      );
      expect(
        edges.any(
          (edge) =>
              edge.offset.dy > 0 && edge.blurRadius > 1 && edge.color.r < .5,
        ),
        isTrue,
      );
      final label = tester.widget<Text>(
        find.descendant(of: reader, matching: find.text('Lesen')),
      );
      final ink = label.style!.color!.computeLuminance();
      for (final color in decoration.gradient!.colors) {
        final lightest = Color.alphaBlend(color, Colors.white);
        final darkest = Color.alphaBlend(color, Colors.black);
        expect(lightest.g - lightest.r, inInclusiveRange(.05, .11));
        expect(
          (darkest.computeLuminance() + .05) / (ink + .05),
          greaterThanOrEqualTo(4.5),
        );
      }
    },
  );

  for (final direction in TextDirection.values) {
    testWidgets(
      'the indicator follows the finger past Tabs and commits once on release, $direction',
      (tester) async {
        final calls = <int>[];
        await tester.pumpWidget(
          frame(direction: direction, onSelected: calls.add),
        );
        final drag = await tester.startGesture(tester.getCenter(reader));
        await drag.moveTo(tester.getCenter(tabs));
        await tester.pump();
        final between = Offset.lerp(
          tester.getCenter(tabs),
          tester.getCenter(more),
          .25,
        )!;
        await drag.moveTo(between);
        await tester.pump();
        expect(tester.getCenter(indicator).dx, closeTo(between.dx, 1));
        await drag.moveTo(tester.getCenter(more));
        await tester.pump();
        expect(calls, isEmpty);
        await drag.up();
        await tester.pumpAndSettle();
        expect(calls, [4]);
        // The parent can decline navigation, e.g. if saving an edit failed.
        expect(
          tester.getCenter(indicator).dx,
          closeTo(tester.getCenter(reader).dx, 1),
        );
      },
    );
  }

  testWidgets(
    'cancelling or dragging back to Lesen never triggers its repeat tap',
    (tester) async {
      final calls = <int>[];
      await tester.pumpWidget(frame(onSelected: calls.add));
      for (final cancel in [true, false]) {
        final drag = await tester.startGesture(tester.getCenter(reader));
        await drag.moveTo(tester.getCenter(tabs));
        await tester.pump();
        if (cancel) {
          await drag.cancel();
        } else {
          await drag.moveTo(tester.getCenter(reader));
          await drag.up();
        }
        await tester.pumpAndSettle();
        expect(calls, isEmpty);
        expect(
          tester.getCenter(indicator).dx,
          closeTo(tester.getCenter(reader).dx, 1),
        );
      }
      await tester.tap(reader);
      expect(calls, [0]);
    },
  );

  testWidgets(
    'glass is clipped to the navigation and disabled in high contrast',
    (tester) async {
      await tester.pumpWidget(frame());
      final glass = find.byType(BackdropFilter);
      final surface = find.byKey(const ValueKey('floating-navigation-surface'));
      expect(glass, findsOneWidget);
      expect(tester.getRect(glass), tester.getRect(surface));
      expect(
        find.ancestor(of: glass, matching: find.byType(ClipRRect)),
        findsOneWidget,
      );
      await tester.pumpWidget(frame(highContrast: true));
      await tester.pumpAndSettle();
      expect(glass, findsNothing);
    },
  );

  testWidgets('tablet keeps the floating bar centered and compact', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(frame());
    final bar = tester.getRect(
      find.byKey(const ValueKey('floating-navigation-surface')),
    );
    expect(bar.width, 560);
    expect(bar.center.dx, 640);
  });

  testWidgets(
    'keyboard frees the writing area and e-ink disables glass and motion',
    (tester) async {
      await tester.pumpWidget(frame(keyboard: 300));
      expect(find.byType(FloatingNavigationBar), findsOneWidget);
      expect(
        find.byKey(const ValueKey('floating-navigation-surface')),
        findsNothing,
      );
      await tester.pumpWidget(frame(eInk: true));
      await tester.pumpAndSettle();
      expect(find.byType(BackdropFilter), findsNothing);
      for (final container in tester.widgetList<AnimatedContainer>(
        find.byType(AnimatedContainer),
      )) {
        expect(container.duration, Duration.zero);
      }
      final theme = Theme.of(
        tester.element(find.byType(FloatingNavigationBar)),
      );
      expect(theme.colorScheme.onSurface, Colors.black);
      expect(theme.colorScheme.surface, Colors.white);
      expect(tester.takeException(), isNull);
    },
  );
}
