import 'package:flutter/material.dart';

import '../../core/json.dart';
import 'reader_verse_selection.dart';
import 'verse_text.dart';

class ReaderHighlightPalette extends StatelessWidget {
  const ReaderHighlightPalette({super.key, required this.selection});

  final ReaderVerseSelection selection;
  String? get activeStyleId => selection.activeStyleId;

  @override
  Widget build(BuildContext context) => selection.signedIn
      ? _colorRow(context)
      : TextButton(
          onPressed: selection.onLogin,
          child: const Text(
            'Anmelden zum Markieren',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        );

  Widget _colorRow(BuildContext context) {
    final active = selection.styles
        .where((style) => style['id'] == activeStyleId)
        .firstOrNull;
    final labels = (active == null ? selection.marks : [active]).map((mark) {
      final name = asString(mark['name'], 'Markierung');
      return mark['resourceId'] == null ? name : '$name (Teilbereich)';
    }).toSet();
    final caption = labels.join(', ');
    Widget captionLabel() => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 168),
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
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      primary: false,
      child: Row(
        children: [
          if (selection.styles.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: Text('Keine Markierungsfarben vorhanden.'),
            ),
          for (final style in selection.styles) ...[
            Semantics(
              selected: style['id'] == activeStyleId,
              child: IconButton(
                tooltip: asString(style['name'], 'Markieren'),
                onPressed: selection.onChoose == null
                    ? null
                    : () => selection.onChoose!(asString(style['id'])),
                icon: _swatch(
                  context,
                  style,
                  selected: style['id'] == activeStyleId,
                ),
              ),
            ),
            if (identical(style, active) && caption.isNotEmpty) captionLabel(),
          ],
          if (active == null && caption.isNotEmpty) captionLabel(),
        ],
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
        verseHighlightSwatch(
          context,
          asString(style['color']),
        )?.withValues(alpha: 1) ??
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
