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
    final gutter = math.min(40.0, constraints.maxWidth * .085);
    final width = math.min(420.0, constraints.maxWidth - 2 * gutter);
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
    required this.selectionCount,
    required this.styles,
    required this.marks,
    required this.activeStyleId,
    required this.onChoose,
    this.onLogin,
  });

  final String reference;
  final int selectionCount;
  final List<Json> styles, marks;
  final String? activeStyleId;
  final ValueChanged<String>? onChoose;
  final VoidCallback? onLogin;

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
      child: Semantics(
        label: 'Markierung $reference',
        explicitChildNodes: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: onLogin != null
              ? TextButton(
                  onPressed: onLogin,
                  child: const Text('Anmelden zum Markieren', maxLines: 1),
                )
              : _colorRow(context),
        ),
      ),
    );
  }

  Widget _colorRow(BuildContext context) {
    final active = styles
        .where((style) => style['id'] == activeStyleId)
        .firstOrNull;
    final labels = (active == null ? marks : [active]).map((mark) {
      final name = asString(mark['name'], 'Markierung');
      return mark['resourceId'] == null ? name : '$name (Teilbereich)';
    }).toSet();
    final caption = labels.join(', ');
    return LayoutBuilder(
      builder: (_, constraints) {
        final captionWidth = math.min(112.0, constraints.maxWidth * .35);
        return Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                primary: false,
                child: Row(
                  children: [
                    if (selectionCount > 1)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text('$selectionCount Verse'),
                      ),
                    if (styles.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Text('Keine Markierungsfarben vorhanden.'),
                      ),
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
                    // Keep the same scroll extent when a caption is added or
                    // removed, including when the last color is at the edge.
                    if (caption.isEmpty) SizedBox(width: captionWidth),
                  ],
                ),
              ),
            ),
            if (caption.isNotEmpty)
              SizedBox(
                width: captionWidth,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Tooltip(
                    message: 'Markierung „$caption“',
                    child: Text(
                      caption,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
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
