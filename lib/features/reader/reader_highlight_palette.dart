import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/json.dart';
import '../../theme/akribos_theme.dart';
import 'verse_text.dart';

/// Floats inside the reading viewport and leaves the rest of the text tappable.
class ReaderHighlightPaletteLayout extends SingleChildLayoutDelegate {
  const ReaderHighlightPaletteLayout(this.verse);
  final Rect verse;

  static const _gap = 8.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final gutter = math.min(56.0, constraints.maxWidth * .14);
    final width = math.min(344.0, constraints.maxWidth - 2 * gutter);
    final above = verse.top - 2 * _gap;
    final below = constraints.maxHeight - verse.bottom - 2 * _gap;
    // A very tall verse can fill the viewport. Keep the palette available at
    // the bottom in that case, with no change to the text's layout.
    final height = math.max(above, below);
    return BoxConstraints.tightFor(width: width).copyWith(
      maxHeight: height >= 120
          ? height
          : math.max(0, constraints.maxHeight - 2 * _gap),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final above = verse.top - _gap - childSize.height;
    final below = verse.bottom + _gap;
    final maxTop = math.max(_gap, size.height - _gap - childSize.height);
    return Offset(
      (size.width - childSize.width) / 2,
      above >= _gap ? above : below.clamp(_gap, maxTop),
    );
  }

  @override
  bool shouldRelayout(ReaderHighlightPaletteLayout oldDelegate) =>
      oldDelegate.verse != verse;
}

class ReaderHighlightPalette extends StatelessWidget {
  const ReaderHighlightPalette({
    super.key,
    required this.reference,
    required this.styles,
    required this.marks,
    required this.activeStyleId,
    required this.onChoose,
    this.onRemove,
    this.onLogin,
  });

  final String reference;
  final List<Json> styles, marks;
  final String? activeStyleId;
  final ValueChanged<String>? onChoose;
  final VoidCallback? onRemove, onLogin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final eInk = AkribosThemeTokens.of(context).eInk;
    return Material(
      elevation: eInk ? 0 : 7,
      color: colors.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: eInk ? Colors.black : colors.outline,
          width: eInk ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              reference,
              textAlign: TextAlign.center,
              style: theme.textTheme.labelLarge,
            ),
            if (onLogin != null)
              TextButton(
                onPressed: onLogin,
                child: const Text('Anmelden zum Markieren'),
              )
            else ...[
              if (marks.isEmpty)
                const Text('Unmarkiert')
              else
                for (final mark in marks)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _swatch(context, mark, size: 12),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            '${asString(mark['name'], 'Markierung')}${mark['resourceId'] != null ? ' (Teilbereich)' : ''}',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              if (styles.isEmpty)
                const Text('Keine Markierungsfarben vorhanden.'),
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  for (final style in styles)
                    Semantics(
                      selected: style['id'] == activeStyleId,
                      child: IconButton(
                        tooltip: asString(style['name'], 'Markieren'),
                        onPressed: onChoose == null
                            ? null
                            : () => onChoose!(asString(style['id'])),
                        icon: _swatch(
                          context,
                          style,
                          selected: style['id'] == activeStyleId,
                        ),
                      ),
                    ),
                  if (onRemove != null)
                    IconButton(
                      tooltip: 'Versmarkierung entfernen',
                      onPressed: onRemove,
                      icon: const Icon(Icons.format_color_reset_outlined),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _swatch(
    BuildContext context,
    Json style, {
    double size = 27,
    bool selected = false,
  }) {
    final colors = Theme.of(context).colorScheme;
    final color =
        verseColor(asString(style['color']))?.withValues(alpha: 1) ??
        colors.surface;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? colors.onSurface : colors.outline,
          width: selected ? 2 : 1,
        ),
      ),
      child: selected
          ? Icon(
              Icons.check,
              size: 17,
              color: color.computeLuminance() > .35
                  ? Colors.black
                  : Colors.white,
            )
          : null,
    );
  }
}
