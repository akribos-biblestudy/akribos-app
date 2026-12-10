import 'package:akribos_app/features/reader/reader_group_badge.dart';
import 'package:akribos_app/theme/akribos_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('color E-Ink keeps black text and shows color group accents', (
    tester,
  ) async {
    final theme = buildAkribosTheme(
      Brightness.dark,
      eInk: true,
      eInkColor: true,
    );
    final tokens = theme.extension<AkribosThemeTokens>()!;
    expect(theme.brightness, Brightness.light);
    expect(theme.colorScheme.onSurface, Colors.black);
    expect(tokens.line, Colors.black);
    expect(tokens.shadow, Colors.transparent);
    expect(theme.colorScheme.primary, AkribosColors.green900);

    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: const Scaffold(body: ReaderGroupBadge(linkSet: 'A', eInk: true)),
      ),
    );
    final badge = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('reader-group-badge-A')),
    );
    final decoration = badge.decoration as BoxDecoration;
    expect(
      decoration.color,
      ReaderLinkGroupColors.backgroundColor('A', Brightness.light),
    );
    final border = decoration.border! as Border;
    expect(border.top.color, Colors.black);
    expect(find.text('A'), findsOneWidget);
  });
}
