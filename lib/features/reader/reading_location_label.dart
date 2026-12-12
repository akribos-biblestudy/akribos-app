import 'package:flutter/material.dart';

import '../../core/json.dart';
import 'books.dart';

/// The toolbar keeps its compact resource label. While it is hidden the
/// moving copy shows only the current passage, including on the way back.
class ReadingLocationLabel extends StatelessWidget {
  const ReadingLocationLabel({
    super.key,
    required String title,
    required String reference,
  }) : text = reference == '' ? title : '$title · $reference',
       _abbreviated = null;

  const ReadingLocationLabel._focused(this.text, this._abbreviated);

  factory ReadingLocationLabel.focused(Json reference) {
    final id = asInt(reference['book']);
    if (id < 1 || id > bibleBooks.length || reference['chapter'] == null) {
      return const ReadingLocationLabel._focused('Lesen', 'Lesen');
    }
    final book = bibleBooks[id - 1];
    final name = book.name.replaceFirst('.', '. ');
    final numbers = referenceLabel(reference)
        .substring(book.abbreviation.length);
    return ReadingLocationLabel._focused(
      '$name $numbers',
      '${book.abbreviation} $numbers',
    );
  }

  /// Always use the full name for accessibility, even on a narrow screen.
  final String text;
  final String? _abbreviated;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final abbreviated = _abbreviated;
    final style = theme.textTheme.labelLarge!.copyWith(
      color: theme.colorScheme.primary,
      backgroundColor: abbreviated == null
          ? null
          : theme.scaffoldBackgroundColor,
    );
    if (abbreviated == null) {
      return Text(
        text,
        style: style,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
      );
    }

    // The parent supplies the width of the final slot beside the camera
    // throughout the flight. Its moving tap target must not change this choice.
    final measuredStyle = DefaultTextStyle.of(context).style
        .merge(style)
        .copyWith(
          fontWeight: MediaQuery.boldTextOf(context) ? FontWeight.bold : null,
          letterSpacing: MediaQuery.maybeLetterSpacingOverrideOf(context),
          wordSpacing: MediaQuery.maybeWordSpacingOverrideOf(context),
        );
    final fullWidth = TextPainter.computeWidth(
      text: TextSpan(text: text, style: measuredStyle),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
      maxLines: 1,
    );
    return LayoutBuilder(
      builder: (context, constraints) => FittedBox(
        alignment: Alignment.centerLeft,
        // Even a very narrow slot must keep the last verse digit visible.
        fit: BoxFit.scaleDown,
        child: Text(
          fullWidth <= constraints.maxWidth ? text : abbreviated,
          style: style,
          maxLines: 1,
          softWrap: false,
        ),
      ),
    );
  }
}
