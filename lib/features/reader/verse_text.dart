import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' show BoxHeightStyle;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../core/json.dart';
import '../../theme/akribos_theme.dart';
import 'reader_rich_text.dart';

const assignmentNote =
    'Automatische Wortzuordnung; fachlich noch nicht bestätigt.';

/// Whether the source explicitly breaks a line within this verse.
bool verseHasSourceLineBreak(dynamic segments) {
  if (segments is! List) return false;
  for (final item in segments) {
    if (item is! Map) continue;
    final segment = asMap(item);
    if (segment['kind'] == 'br') return true;
    if ((segment['kind'] == 'wj' || segment['kind'] == 'nd') &&
        verseHasSourceLineBreak(segment['children'])) {
      return true;
    }
  }
  return false;
}

class VerseRun {
  VerseRun(
    this.text, {
    this.word,
    this.position,
    this.wordIndex,
    this.note,
    this.assignment = false,
    this.italic = false,
    this.divineName = false,
    this.redLetter = false,
  });
  final String text;
  final Json? word;
  final int? position;
  final int? wordIndex;
  final String? note;
  final bool assignment;
  final bool italic;
  final bool divineName;
  final bool redLetter;
}

/// Positions count tagged words only, exactly like verse_words.position. The
/// separate highlight cursor counts whitespace-delimited display words.
List<VerseRun> verseRuns(List<dynamic> segments, {String? studiedStrong}) {
  var position = 0;
  var wordIndex = -1;
  var openWord = false;
  final result = <VerseRun>[];
  var lastExplicitBreak = 0;
  void visit(List<dynamic> items, {bool red = false, bool divine = false}) {
    Json? precedingWord;
    for (final item in items) {
      if (item is String) {
        for (final match in RegExp(r'\s+|\S+').allMatches(item)) {
          final text = match.group(0)!;
          if (text.trim().isEmpty) {
            openWord = false;
            result.add(VerseRun(text, divineName: divine, redLetter: red));
          } else {
            if (!openWord) wordIndex++;
            openWord = true;
            precedingWord = null;
            result.add(
              VerseRun(
                text,
                wordIndex: wordIndex,
                divineName: divine,
                redLetter: red,
              ),
            );
          }
        }
        continue;
      }
      final segment = asMap(item);
      final kind = segment['kind'];
      if (kind == 'w') {
        if (!openWord) wordIndex++;
        openWord = true;
        result.add(
          VerseRun(
            asString(segment['text']),
            word: segment,
            position: position++,
            wordIndex: wordIndex,
            divineName: divine,
            redLetter: red,
          ),
        );
        precedingWord = segment;
        continue;
      }
      if (kind == 'nd' || kind == 'wj') {
        visit(
          segment['children'] as List? ?? [],
          red: red || kind == 'wj',
          divine: divine || kind == 'nd',
        );
      } else if (kind == 'br') {
        openWord = false;
        // Imported XML can retain indentation/newlines directly before a br.
        // Like HTML, show that source whitespace and the br as one line break;
        // distinct explicit br segments must still remain distinct.
        var start = result.length;
        var containsLineBreak = false;
        while (start > lastExplicitBreak &&
            result[start - 1].word == null &&
            result[start - 1].note == null &&
            result[start - 1].text.trim().isEmpty) {
          final text = result[--start].text;
          containsLineBreak |= text.contains('\n') || text.contains('\r');
        }
        if (containsLineBreak) result.removeRange(start, result.length);
        result.add(VerseRun('\n'));
        lastExplicitBreak = result.length;
      } else if (kind == 'em') {
        for (final match in RegExp(
          r'\s+|\S+',
        ).allMatches(asString(segment['text']))) {
          final text = match.group(0)!;
          if (text.trim().isEmpty) {
            openWord = false;
          } else {
            if (!openWord) wordIndex++;
            openWord = true;
          }
          result.add(
            VerseRun(
              text,
              wordIndex: text.trim().isEmpty ? null : wordIndex,
              italic: true,
              divineName: divine,
              redLetter: red,
            ),
          );
        }
      } else if (kind == 'note') {
        final text = asString(segment['text']);
        final marker = asString(segment['marker']);
        final automatic =
            marker.trim().isEmpty &&
            text.trim().replaceAll(RegExp(r'\s+'), ' ') == assignmentNote;
        if (!automatic) {
          result.add(
            VerseRun(marker.trim().isEmpty ? '*' : marker.trim(), note: text),
          );
        } else if (studiedStrong != null &&
            precedingWord != null &&
            strongNumbers(precedingWord).contains(studiedStrong)) {
          result.add(
            VerseRun(
              'ⓘ',
              assignment: true,
              note:
                  'Die Strong-Zuordnung von „${precedingWord['text']}“ zu $studiedStrong ist fachlich noch nicht bestätigt.',
            ),
          );
        }
      }
      precedingWord = null;
    }
  }

  visit(segments);
  return _placeVerseNotes(result);
}

// A leading note has no preceding word anchor and describes the whole verse.
// Keep source word/highlight indices: this is a display-only ordering of runs.
List<VerseRun> _placeVerseNotes(List<VerseRun> source) {
  final letters = RegExp(r'[\p{L}\p{N}]', unicode: true);
  final first = source.indexWhere(
    (run) => run.note == null && letters.hasMatch(run.text),
  );
  final last = source.lastIndexWhere(
    (run) => run.note == null && letters.hasMatch(run.text),
  );
  final ending = <VerseRun>[];
  final result = <VerseRun>[];
  for (var i = 0; i < source.length; i++) {
    final run = source[i];
    if (run.note != null && !run.assignment && (i < first || i > last)) {
      ending.add(run);
    } else {
      result.add(run);
    }
  }
  if (ending.isNotEmpty) {
    final markers = ending.map((run) => run.text).toSet();
    final note = VerseRun(
      markers.join(', '),
      note: ending.length == 1
          ? ending.single.note
          : ending.map((run) => '${run.text}: ${run.note}').join('\n\n'),
    );
    var insert = result.length;
    while (insert > 0 && result[insert - 1].text.trim().isEmpty) {
      insert--;
    }
    result.insert(insert, note);
  }
  // Source XML sometimes separates a word from its marker with whitespace.
  // Move that whitespace behind the marker, keeping the scripture bytes and
  // previously computed word indices unchanged.
  for (var i = 1; i < result.length; i++) {
    if (result[i].note == null ||
        result[i - 1].note != null ||
        result[i - 1].text.trim().isNotEmpty) {
      continue;
    }
    final gap = result.removeAt(i - 1);
    result.insert(i, gap);
  }
  return result;
}

List<String> strongNumbers(Json word) => word['strongs'] is List
    ? (word['strongs'] as List).whereType<String>().toList()
    : [if (asString(word['strong']).isNotEmpty) asString(word['strong'])];

String versePlainText(List<dynamic> segments) =>
    verseRuns(segments)
        .where((run) => run.note == null)
        .map((run) => run.text)
        .join()
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

TextDirection verseDirection(List<dynamic> segments) {
  final firstLetter = RegExp(r'[A-Za-z\u0370-\u03ff\u1f00-\u1fff\u0590-\u05ff]')
      .firstMatch(versePlainText(segments))
      ?.group(0);
  return firstLetter != null && RegExp(r'[\u0590-\u05ff]').hasMatch(firstLetter)
      ? TextDirection.rtl
      : TextDirection.ltr;
}

Color? verseColor(String value) {
  final hex = value.replaceFirst('#', '');
  final parsed = int.tryParse(hex, radix: 16);
  if (parsed == null || (hex.length != 6 && hex.length != 8)) return null;
  return Color(hex.length == 6 ? 0xff000000 | parsed : parsed);
}

Color? verseHighlightSwatch(BuildContext context, String value) {
  final color = verseColor(value);
  return color != null && AkribosThemeTokens.of(context).eInkColor
      ? _colorEInkHighlight(color)
      : color;
}

Color _colorEInkHighlight(Color color) {
  final strongest = math.max(color.r, math.max(color.g, color.b));
  final weakest = math.min(color.r, math.min(color.g, color.b));
  final intensity = (color.r + color.g + color.b) / 3;
  // Keep the slightly tinted catalogue grey neutral and legible on white.
  if (strongest - weakest <= 8 / 255) {
    final grey = (math.min(intensity, .46) * 255).round();
    return Color.fromARGB(255, grey, grey, grey);
  }
  // Increase HSI saturation by scaling all channel distances from the mean.
  // Fit the result to the display range with one RGB multiplier to preserve hue.
  final saturation = 1 - weakest / intensity;
  final target = math.max(.50, saturation * 1.45).clamp(0, 1);
  final gain = target / saturation;
  double saturated(double channel) => intensity + (channel - intensity) * gain;
  final exposure = math.min(1.0, .84 / saturated(strongest));
  int channel(double value) => (saturated(value) * exposure * 255).round();
  return Color.fromARGB(
    255,
    channel(color.r),
    channel(color.g),
    channel(color.b),
  );
}

/// One verse in a paragraph. Offsets for Strong words restart for every verse.
class VersePassage {
  const VersePassage({
    required this.segments,
    this.number,
    this.highlights = const [],
    this.onWord,
    this.onOpen,
    this.onSelect,
    this.selected = false,
  });
  final List<dynamic> segments;
  final String? number;
  final List<Json> highlights;
  final void Function(Json word, int position)? onWord;
  final VoidCallback? onOpen;
  final VoidCallback? onSelect;
  final bool selected;
}

/// UTF-16 boundaries in the shaped paragraph. Tagged and untagged runs can
/// belong to the same display word, independently of Strong positions.
typedef DisplayWord = ({int passage, int index, int start, int end});

class VerseText extends StatefulWidget {
  const VerseText({
    super.key,
    required this.segments,
    this.onWord,
    this.direction,
    this.studiedStrong,
    this.highlights = const [],
    this.fontSize = 19,
    this.needles = const [],
    this.verseNumber,
    this.onVerseNumber,
    this.selectable = true,
    this.passages,
    this.showHighlightLabels = false,
    this.selectionMode = false,
    this.wordSelection = false,
    this.onTextTap,
    this.onSelectVerse,
    this.selected = false,
  });
  final List<dynamic> segments;
  final List<VersePassage>? passages;
  final void Function(Json word, int position)? onWord;
  final TextDirection? direction;
  final String? studiedStrong;
  final List<Json> highlights;
  final double fontSize;
  final List<String> needles;
  final String? verseNumber;
  final VoidCallback? onVerseNumber;
  final bool selectable;
  final bool showHighlightLabels;
  final bool selectionMode;
  final bool wordSelection;
  final void Function(DisplayWord? word)? onTextTap;
  final bool selected;
  final VoidCallback? onSelectVerse;
  @override
  State<VerseText> createState() => VerseTextState();
}

class VerseTextState extends State<VerseText> {
  final _recognizers = <TapGestureRecognizer>[];
  final _noteTextPainter = TextPainter();
  final _hovered = ValueNotifier<VerseHoverTarget?>(null);
  final _textKey = GlobalKey();
  bool _active = true;

  @override
  void deactivate() {
    _active = false;
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    _active = true;
  }

  final _starts = <int>[];
  final _words = <DisplayWord>[];
  Iterable<DisplayWord> get words => _words;

  DisplayWord? wordAt(Offset local, {required bool snap}) {
    final render = paragraph;
    if (render == null || _words.isEmpty) return null;
    final offset = render.getPositionForOffset(local).offset;
    var low = 0, high = _words.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (_words[mid].end < offset) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    DisplayWord? nearest;
    var distance = double.infinity;
    for (final i in [low, low - 1, low + 1]) {
      if (i < 0 || i >= _words.length) continue;
      final word = _words[i];
      for (final box in render.getBoxesForSelection(
        TextSelection(baseOffset: word.start, extentOffset: word.end),
      )) {
        final rect = box.toRect();
        final d =
            (local -
                    Offset(
                      local.dx.clamp(rect.left, rect.right),
                      local.dy.clamp(rect.top, rect.bottom),
                    ))
                .distanceSquared;
        if (d < distance) {
          distance = d;
          nearest = word;
        }
      }
    }
    return snap || distance <= 4 ? nearest : null;
  }

  void selectPassageAt(Offset local) {
    final passage = _passages[passageAt(local)];
    (passage.onSelect ?? passage.onOpen)?.call();
  }

  // A caret can resolve to the previous verse from anywhere in the empty
  // remainder of a line. Only accept hits near a painted verse number.
  bool selectNumberAt(Offset local) {
    final render = paragraph;
    if (render == null) return false;
    final index = passageAt(local);
    final passage = _passages[index];
    if (passage.number == null || passage.onSelect == null) return false;
    final start = _starts[index];
    final boxes = render.getBoxesForSelection(
      TextSelection(
        baseOffset: start,
        extentOffset: start + passage.number!.length,
      ),
    );
    if (!boxes.any((box) => box.toRect().inflate(6).contains(local))) {
      return false;
    }
    passage.onSelect!();
    return true;
  }

  List<VersePassage> _passages = [];
  List<Object?>? _presentationInputs;
  Widget? _presentation;
  RenderParagraph? get paragraph {
    if (!_active) return null;
    final render = _textKey.currentContext?.findRenderObject();
    return render is RenderParagraph ? render : null;
  }

  /// Actual glyph positions, also used to preserve the verse while reflowing.
  double passageTop(int index) {
    if (index < 0 || index >= _starts.length) return 0;
    final boxes = paragraph?.getBoxesForSelection(
      TextSelection(
        baseOffset: _starts[index],
        extentOffset: _starts[index] + 1,
      ),
      // The verse number is smaller than its first word. Use the tallest run
      // on its line so restoring the verse cannot clip scripture or a note.
      boxHeightStyle: BoxHeightStyle.max,
    );
    return boxes == null || boxes.isEmpty ? 0 : boxes.first.top;
  }

  int passageAt(Offset local) {
    final offset = paragraph?.getPositionForOffset(local).offset ?? 0;
    final index = _starts.lastIndexWhere((start) => start <= offset);
    return index < 0 ? 0 : index;
  }

  int passageAtHeight(double y) {
    // At the leading edge of a line, including RTL paragraphs.
    final render = paragraph;
    return passageAt(
      Offset(
        widget.direction == TextDirection.rtl ? render?.size.width ?? 0 : 0,
        y,
      ),
    );
  }

  void _clearRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _clearRecognizers();
    _noteTextPainter.dispose();
    _hovered.dispose();
    super.dispose();
  }

  TapGestureRecognizer _tap(VoidCallback action) {
    final recognizer = TapGestureRecognizer()..onTap = action;
    _recognizers.add(recognizer);
    return recognizer;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final highContrast = MediaQuery.highContrastOf(context);
    final themeTokens = theme.extension<AkribosThemeTokens>();
    final colorEInk = themeTokens?.eInkColor == true;
    final filledMarks = themeTokens?.eInk != true && !highContrast;
    final textScaler = MediaQuery.textScalerOf(context);
    final devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
    final inheritedStyle = DefaultTextStyle.of(context).style;
    _passages =
        widget.passages ??
        [
          VersePassage(
            segments: widget.segments,
            number: widget.verseNumber,
            highlights: widget.highlights,
            onWord: widget.onWord,
            onOpen: widget.onVerseNumber,
            onSelect: widget.onSelectVerse,
            selected: widget.selected,
          ),
        ];
    // Chapter reloads replace their segment lists. Selecting another tab or
    // persisting a position only recreates passage/highlight wrappers: keep the
    // shaped paragraph, recognizers and note overlay intact for those updates.
    // Actions resolve the current passage below instead of retaining callbacks
    // from a previous parent build.
    final inputs = <Object?>[
      colors,
      theme.textTheme.labelSmall?.fontFamily,
      inheritedStyle,
      highContrast,
      colorEInk,
      filledMarks,
      textScaler,
      devicePixelRatio,
      widget.fontSize,
      widget.direction,
      if (widget.direction == null) widget.segments,
      widget.studiedStrong,
      widget.selectable,
      widget.passages != null,
      widget.showHighlightLabels,
      widget.selectionMode,
      widget.wordSelection,
      widget.needles.length,
      ...widget.needles,
      _passages.length,
      for (final passage in _passages) ...[
        passage.segments,
        passage.number,
        passage.onOpen != null,
        passage.onWord != null,
        passage.onSelect != null,
        passage.selected,
        passage.highlights.length,
        for (final range in passage.highlights) ...[
          range['start'],
          range['end'],
          range['color'],
          if (widget.showHighlightLabels) range['name'],
          if (widget.showHighlightLabels) range['label'],
        ],
      ],
    ];
    if (_presentation != null && listEquals(inputs, _presentationInputs)) {
      return _presentation!;
    }
    _presentationInputs = inputs;
    _hovered.value = null;
    _clearRecognizers();
    _starts.clear();
    _words.clear();
    final spans = <InlineSpan>[];
    final marks = <VerseMarkerRange>[];
    final notes = <VerseNoteRange>[];
    final targets = <VerseHoverTarget>[];
    final noteStyle = inheritedStyle.copyWith(
      fontFamily: 'AkribosText',
      fontFamilyFallback: const ['NotoSansHebrew'],
      fontSize: widget.fontSize * .65,
      fontWeight: FontWeight.w400,
      height: 1,
      letterSpacing: 0,
      color: colors.primary,
    );
    var offset = 0;
    var previousHasLabel = false;
    for (
      var passageIndex = 0;
      passageIndex < _passages.length;
      passageIndex++
    ) {
      final passage = _passages[passageIndex];
      if (spans.isNotEmpty) {
        spans.add(TextSpan(text: previousHasLabel ? '\n' : ' '));
        offset++;
      }
      _starts.add(offset);
      if (passage.number != null) {
        // Keep the number with the first word without creating a separate
        // widget: glyph offsets and Strong-word positions stay in one paragraph.
        final number = '${passage.number}\u00a0';
        spans.add(
          TextSpan(
            text: number,
            semanticsLabel: widget.selectionMode
                ? 'Vers ${passage.number}, ${passage.selected ? 'ausgewählt' : 'nicht ausgewählt'}'
                : null,
            recognizer: widget.selectionMode
                ? passage.onSelect == null
                      ? null
                      : _tap(() => _passages[passageIndex].onSelect?.call())
                : passage.onOpen == null
                ? null
                : _tap(() => _passages[passageIndex].onOpen?.call()),
            style: TextStyle(
              fontSize: widget.fontSize * .65,
              fontWeight: FontWeight.w700,
              color: colors.primary,
              fontFamily: theme.textTheme.labelSmall?.fontFamily,
            ),
          ),
        );
        offset += number.length;
      }
      final runs = verseRuns(
        passage.segments,
        studiedStrong: widget.studiedStrong,
      );
      var strokeSeed = 0x811c9dc5;
      if (passage.highlights.isNotEmpty) {
        final identity =
            '${passage.number ?? ''}:${runs.firstOrNull?.text ?? ''}';
        for (final unit in identity.codeUnits.take(48)) {
          strokeSeed = ((strokeSeed ^ unit) * 0x01000193) & 0x7fffffff;
        }
      }
      // Imported verse-leading whitespace must not reopen the break after
      // the number. Remove it only from this presentation, not stored segments.
      if (passage.number != null) {
        while (runs.isNotEmpty &&
            runs.first.note == null &&
            runs.first.text.trim().isEmpty) {
          runs.removeAt(0);
        }
      }
      final runOffsets = <int>[];
      for (final run in runs) {
        runOffsets.add(offset);
        final text = run.divineName ? run.text.toUpperCase() : run.text;
        if (run.note != null) {
          // The native paragraph must measure the actual marker with its word.
          // WidgetSpan can break after punctuation even behind a word joiner in
          // justified paragraphs. Only its visual baseline is raised below.
          final marker = run.text.replaceAll(RegExp(r'\s'), '\u00a0');
          void openNote() => showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Anmerkung'),
              content: SingleChildScrollView(child: SelectableText(run.note!)),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Schließen'),
                ),
              ],
            ),
          );
          spans.add(
            TextSpan(
              text: '\u2060$marker',
              semanticsLabel: 'Hinweis ${run.text} öffnen',
              style: noteStyle.copyWith(color: Colors.transparent),
              recognizer: widget.selectionMode && !widget.wordSelection
                  ? null
                  : _tap(openNote),
            ),
          );
          notes.add(VerseNoteRange(offset + 1, marker, openNote));
          if (!widget.selectionMode || widget.wordSelection) {
            targets.add(
              VerseHoverTarget(
                offset + 1,
                offset + 1 + marker.length,
                raised: true,
              ),
            );
          }
          offset += marker.length + 1;
          continue;
        }
        offset += text.length;
        final index = run.wordIndex;
        if (widget.wordSelection && index != null && text.isNotEmpty) {
          var start = offset - text.length;
          if (_words.isNotEmpty &&
              _words.last.passage == passageIndex &&
              _words.last.index == index) {
            start = _words.removeLast().start;
          }
          _words.add((
            passage: passageIndex,
            index: index,
            start: start,
            end: offset,
          ));
        }
        TapGestureRecognizer? recognizer;
        if ((!widget.selectionMode || widget.wordSelection) &&
            run.word != null &&
            passage.onWord != null) {
          targets.add(VerseHoverTarget(offset - text.length, offset));
          final displayWord =
              widget.wordSelection && index != null && text.isNotEmpty
              ? _words.last
              : null;
          recognizer = _tap(() {
            if (displayWord != null && !widget.selectionMode) {
              widget.onTextTap?.call(displayWord);
            }
            _passages[passageIndex].onWord?.call(run.word!, run.position!);
          });
        }
        final searchHit = widget.needles.any(
          (needle) =>
              needle.isNotEmpty &&
              run.text.toLowerCase().contains(needle.toLowerCase()),
        );
        spans.add(
          TextSpan(
            text: text,
            recognizer: recognizer,
            style: TextStyle(
              fontFamily: 'AkribosText',
              fontFamilyFallback: const ['NotoSansHebrew'],
              fontStyle: run.italic ? FontStyle.italic : null,
              fontSize: run.divineName ? widget.fontSize * .9 : null,
              color: run.redLetter && !highContrast
                  ? const Color(0xffa53731)
                  : null,
              backgroundColor: searchHit ? colors.tertiaryContainer : null,
              decoration:
                  run.word != null &&
                      widget.studiedStrong != null &&
                      strongNumbers(run.word!).contains(widget.studiedStrong)
                  ? TextDecoration.underline
                  : null,
            ),
          ),
        );
      }
      // Partial highlights retain the exact stored display-word boundaries.
      for (final range in passage.highlights) {
        final indices = [
          for (var i = 0; i < runs.length; i++)
            if (runs[i].wordIndex != null &&
                runs[i].wordIndex! >= asInt(range['start']) &&
                runs[i].wordIndex! <= asInt(range['end'], 100000))
              i,
        ];
        final color = verseColor(asString(range['color']));
        if (indices.isEmpty || color == null) continue;
        final last = indices.last;
        final end = last + 1 < runOffsets.length
            ? runOffsets[last + 1]
            : offset;
        marks.add(
          VerseMarkerRange(
            runOffsets[indices.first],
            end,
            color,
            strokeSeed: strokeSeed ^ asInt(range['start']),
          ),
        );
      }
      previousHasLabel = false;
      if (widget.showHighlightLabels) {
        final labels = passage.highlights
            .where((item) => item['label'] != false)
            .map((item) => asString(item['name'], 'Markierung'))
            .toSet();
        if (labels.isNotEmpty) {
          previousHasLabel = true;
          final label = ' (Markiert: ${labels.join(', ')})';
          spans.add(
            TextSpan(
              text: label,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          );
          offset += label.length;
        }
      }
    }
    final style = inheritedStyle.merge(
      TextStyle(
        fontWeight: FontWeight.w400,
        fontFamily: 'AkribosText',
        fontFamilyFallback: const ['NotoSansHebrew'],
        fontSize: widget.fontSize,
        height: 1.65,
      ),
    );
    final direction = widget.direction ?? verseDirection(widget.segments);
    final paragraphText = TextSpan(style: style, children: spans);
    // Keep the entire shaping context: bidi runs can separate a marker's parts,
    // and a long source marker can occupy more than one line.
    final noteStarts = notes.map((note) => note.start - 1).toSet();
    var paintOffset = 0;
    TextSpan noteOverlay(TextSpan span) {
      final visible = noteStarts.contains(paintOffset);
      paintOffset += span.text?.length ?? 0;
      return TextSpan(
        text: span.text,
        style: (span.style ?? const TextStyle()).copyWith(
          foreground: Paint()
            ..color = visible ? colors.primary : Colors.transparent,
          background: Paint()..color = Colors.transparent,
          decoration: TextDecoration.none,
          shadows: const [],
        ),
        children: span.children?.cast<TextSpan>().map(noteOverlay).toList(),
      );
    }

    _noteTextPainter.text = notes.isEmpty ? null : noteOverlay(paragraphText);
    final lift = textScaler.scale(widget.fontSize) * .18;
    // Touch-only readers never build a hit-test index. Pen/mouse movement
    // queries the shaped paragraph and only the adjoining interactive ranges.
    late final hoverIndex = SplayTreeMap<int, VerseHoverTarget>()
      ..addEntries(targets.map((target) => MapEntry(target.start, target)));
    Widget text = Builder(
      builder: (textContext) => CustomPaint(
        painter: VerseMarkerPainter(
          paragraph: () => paragraph,
          ranges: marks,
          highContrast: highContrast,
          colorEInk: colorEInk,
          filledMarks: filledMarks,
          darkBackground: colors.brightness == Brightness.dark,
          inkColor: colors.onSurface,
          devicePixelRatio: devicePixelRatio,
        ),
        foregroundPainter: VerseNotePainter(
          paragraph: () => paragraph,
          notes: notes,
          textPainter: _noteTextPainter,
          lift: lift,
          hovered: _hovered,
          hoverColor: colors.primary,
        ),
        child: ReaderRichText(
          key: _textKey,
          text: paragraphText,
          textDirection: direction,
          textAlign: widget.passages == null
              ? TextAlign.start
              : TextAlign.justify,
          textScaler: textScaler,
          selectionRegistrar: widget.selectable
              ? SelectionContainer.maybeOf(textContext)
              : null,
          selectionColor: colors.primary.withValues(alpha: .25),
        ),
      ),
    );
    text = GestureDetector(
      behavior: HitTestBehavior.translucent,
      // The raised top edge can lie above RenderParagraph's native glyph hit
      // box. Native span taps win inside it; this catches only remaining taps.
      onTapUp: (details) {
        final render = paragraph;
        if (render == null) return;
        final local = render.globalToLocal(details.globalPosition);
        if (widget.selectionMode && !widget.wordSelection) {
          _passages[passageAt(local)].onSelect?.call();
          return;
        }
        final painter = VerseNotePainter(
          paragraph: () => render,
          notes: notes,
          textPainter: _noteTextPainter,
          lift: textScaler.scale(widget.fontSize) * .18,
        );
        for (final note in notes) {
          if (painter.rectangles(note).any((rect) => rect.contains(local))) {
            note.onOpen();
            return;
          }
        }
        if (!widget.wordSelection) return;
        final hit = wordAt(local, snap: false);
        if (hit == null && selectNumberAt(local)) return;
        if (hit != null && widget.selectionMode) {
          _passages[hit.passage].onSelect?.call();
        } else {
          widget.onTextTap?.call(hit);
        }
      },
      onLongPressStart: widget.selectable || widget.wordSelection
          ? null
          : (details) {
              final render = paragraph;
              if (render == null) return;
              selectPassageAt(render.globalToLocal(details.globalPosition));
            },
      child: text,
    );
    if (targets.isNotEmpty) {
      void hover(PointerEvent event) {
        final render = paragraph;
        if (render == null ||
            event.down ||
            (event.kind != PointerDeviceKind.stylus &&
                event.kind != PointerDeviceKind.mouse)) {
          return;
        }
        final local = render.globalToLocal(event.position);
        VerseHoverTarget? hit({required bool raised}) {
          final point = raised ? local.translate(0, lift) : local;
          final offset = render.getPositionForOffset(point).offset;
          // The nearest caret can belong to either side of a span boundary.
          final key = hoverIndex.lastKeyBefore(offset + 1);
          if (key == null) return null;
          for (final k in [
            key,
            if (key == offset) hoverIndex.lastKeyBefore(key),
          ]) {
            final target = k == null ? null : hoverIndex[k];
            if (target != null &&
                target.raised == raised &&
                target.end >= offset &&
                target.boxes(render).any((box) => box.contains(point))) {
              return target;
            }
          }
          return null;
        }

        _hovered.value =
            (notes.isEmpty ? null : hit(raised: true)) ?? hit(raised: false);
      }

      text = MouseRegion(
        onEnter: hover,
        onExit: (_) => _hovered.value = null,
        child: Listener(
          onPointerHover: hover,
          onPointerDown: (_) => _hovered.value = null,
          child: text,
        ),
      );
    }
    return _presentation = widget.selectable
        ? SelectionArea(child: text)
        : text;
  }
}

class VerseHoverTarget {
  const VerseHoverTarget(this.start, this.end, {this.raised = false});
  final int start, end;
  final bool raised;

  Iterable<Rect> boxes(RenderParagraph paragraph) => paragraph
      .getBoxesForSelection(TextSelection(baseOffset: start, extentOffset: end))
      .map((box) => box.toRect());
}

class VerseNoteRange {
  const VerseNoteRange(this.start, this.text, this.onOpen);
  final int start;
  final String text;
  final VoidCallback onOpen;
}

/// Superscript is a paint offset only. The native paragraph owns line breaking,
/// advances, selection, semantics and taps, including arbitrarily named markers.
class VerseNotePainter extends CustomPainter {
  VerseNotePainter({
    required this.paragraph,
    required this.notes,
    required this.textPainter,
    required this.lift,
    this.hovered,
    this.hoverColor = Colors.black,
  }) : super(repaint: hovered);
  final ValueListenable<VerseHoverTarget?>? hovered;
  final Color hoverColor;
  final RenderParagraph? Function() paragraph;
  final List<VerseNoteRange> notes;
  final TextPainter textPainter;
  final double lift;

  List<Rect> rectangles(VerseNoteRange note) =>
      paragraph()
          ?.getBoxesForSelection(
            TextSelection(
              baseOffset: note.start,
              extentOffset: note.start + note.text.length,
            ),
          )
          .map((box) => box.toRect().shift(Offset(0, -lift)))
          .toList() ??
      [];

  @override
  void paint(Canvas canvas, Size size) {
    final render = paragraph();
    if (render == null) return;
    final target = hovered?.value;
    if (target != null) {
      final pen = Paint()
        ..color = hoverColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;
      for (final box in target.boxes(render)) {
        final bounds = target.raised ? box.translate(0, -lift) : box;
        canvas.drawRRect(
          RRect.fromRectAndRadius(bounds, const Radius.circular(3)),
          pen,
        );
      }
    }
    final clip = canvas.getLocalClipBounds();
    if (!notes.any(
      (note) => rectangles(note).any((rect) => rect.overlaps(clip)),
    )) {
      return;
    }
    // Match RenderParagraph's layout, not an isolated marker. The state owns
    // and disposes this painter; repeated paints reuse its shaped paragraph.
    textPainter
      ..textDirection = render.textDirection
      ..textAlign = render.textAlign
      ..textScaler = render.textScaler
      ..strutStyle = render.strutStyle
      ..textWidthBasis = render.textWidthBasis
      ..textHeightBehavior = render.textHeightBehavior
      ..locale = render.locale
      ..maxLines = render.maxLines
      ..ellipsis = render.overflow == TextOverflow.ellipsis ? '\u2026' : null
      ..layout(
        minWidth: render.constraints.minWidth,
        maxWidth: render.softWrap || render.overflow == TextOverflow.ellipsis
            ? render.constraints.maxWidth
            : double.infinity,
      );
    textPainter.paint(canvas, Offset(0, -lift));
  }

  @override
  bool shouldRepaint(VerseNotePainter oldDelegate) => true;
}

class VerseMarkerRange {
  const VerseMarkerRange(
    this.start,
    this.end,
    this.color, {
    required this.strokeSeed,
  });
  final int start, end, strokeSeed;
  final Color color;
}

/// Uses the rendered paragraph itself: shaping, scaling and bidirectional text
/// must match the ink exactly. Paint runs behind glyphs and never intercepts taps.
class VerseMarkerPainter extends CustomPainter {
  VerseMarkerPainter({
    required this.paragraph,
    required this.ranges,
    required this.highContrast,
    required this.inkColor,
    this.colorEInk = false,
    required this.filledMarks,
    this.darkBackground = false,
    this.devicePixelRatio = 1,
  });
  final Color inkColor;
  final RenderParagraph? Function() paragraph;
  final List<VerseMarkerRange> ranges;
  final bool highContrast, colorEInk, filledMarks, darkBackground;
  final double devicePixelRatio;

  List<Rect> rectangles(VerseMarkerRange range) {
    final render = paragraph();
    if (render == null) return [];
    final boxes = render.getBoxesForSelection(
      TextSelection(baseOffset: range.start, extentOffset: range.end),
    );
    // A line-ending space may extend beyond a justified paragraph, especially
    // with RTL text. Keep the continuous marker inside the actual text column.
    final bounds = Offset.zero & render.size;
    final rects =
        boxes
            .map((box) => box.toRect().intersect(bounds))
            .where((r) => r.width > 0)
            .toList()
          ..sort((a, b) {
            final line = a.center.dy.compareTo(b.center.dy);
            return (a.center.dy - b.center.dy).abs() < 4
                ? a.left.compareTo(b.left)
                : line;
          });
    final merged = <Rect>[];
    for (final rect in rects) {
      if (merged.isNotEmpty) {
        final previous = merged.last;
        if ((previous.center.dy - rect.center.dy).abs() <
                previous.height * .45 &&
            rect.left <= previous.right + 1) {
          merged[merged.length - 1] = previous.expandToInclude(rect);
          continue;
        }
      }
      merged.add(rect);
    }
    return merged;
  }

  Color _underlineColor(Color color) {
    if (colorEInk) return _colorEInkHighlight(color);
    final hsl = HSLColor.fromColor(color.withValues(alpha: 1));
    final chroma =
        math.max(color.r, math.max(color.g, color.b)) -
        math.min(color.r, math.min(color.g, color.b));
    final lightness = darkBackground
        ? math.max(hsl.lightness, .63)
        : math.min(hsl.lightness, .54);
    // The catalogue's neutral grey (#E5E7EB) has a slight blue cast. Judge
    // neutrality by actual channel spread, which HSL saturation exaggerates
    // in very light colors. Darken pastels without magnifying that effect.
    final saturation = chroma <= 8 / 255
        ? 0.0
        : ((chroma * 1.10) / (1 - (2 * lightness - 1).abs())).clamp(0.0, 1.0);
    return hsl.withLightness(lightness).withSaturation(saturation).toColor();
  }

  Color _fillColor(Color color) {
    final hsl = HSLColor.fromColor(color);
    // Keep text legible even with very dark or very bright custom swatches.
    final lightness = darkBackground
        ? hsl.lightness.clamp(.35, .64)
        : hsl.lightness.clamp(.70, .79);
    return hsl
        .withLightness(lightness)
        .withAlpha(darkBackground ? .39 : .69)
        .toColor();
  }

  Path _strokePath(
    Rect rect, {
    required int seed,
    required double thickness,
    bool markerBand = false,
  }) {
    final random = math.Random(seed);
    final left = rect.left, right = rect.right, width = rect.width;
    final baseline = rect.bottom - thickness / 2;
    final curvature = markerBand ? .45 : 1.0;
    final bend =
        (width * .016).clamp(.22, 1.32) *
        (.83 + random.nextDouble() * .32) *
        (random.nextBool() ? 1 : -1) *
        curvature;
    final knee = markerBand
        ? .51 + random.nextDouble() * .10
        : .46 + random.nextDouble() * .20;
    final tilt = (random.nextDouble() - .5) * .75 * curvature;
    final half = thickness / 2;
    final startHalf =
        half *
        (markerBand
            ? .87 + random.nextDouble() * .08
            : .62 + random.nextDouble() * .27);
    final endHalf =
        half *
        (markerBand
            ? .84 + random.nextDouble() * .09
            : .48 + random.nextDouble() * .28);
    final leftY = baseline + tilt;
    final middleY = baseline - bend * .32;
    final rightY = baseline - tilt;
    final firstBend = leftY + bend;
    final secondBend = rightY - bend * .85;
    final middle = left + width * knee;
    final before = left + (middle - left) * .46;
    final after = middle + (right - middle) * .53;
    // The bends, slope and tapered ends vary by verse and wrapped line. A
    // filled outline keeps a solid core on low-resolution E-Ink panels.
    return Path()
      ..moveTo(left, leftY - startHalf)
      ..cubicTo(
        before,
        firstBend - half,
        before,
        firstBend - half,
        middle,
        middleY - half,
      )
      ..cubicTo(
        after,
        secondBend - half,
        after,
        secondBend - half,
        right,
        rightY - endHalf,
      )
      ..lineTo(right, rightY + endHalf)
      ..cubicTo(
        after,
        secondBend + half,
        after,
        secondBend + half,
        middle,
        middleY + half,
      )
      ..cubicTo(
        before,
        firstBend + half,
        before,
        firstBend + half,
        left,
        leftY + startHalf,
      )
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final coloredUnderlines = !filledMarks && (colorEInk || !highContrast);
    final nominalThickness = colorEInk ? 3.0 : 2.0;
    final thickness =
        (nominalThickness * devicePixelRatio).ceil() / devicePixelRatio;
    for (final range in ranges) {
      final paint = Paint()
        ..color = filledMarks
            ? _fillColor(range.color)
            : coloredUnderlines
            ? _underlineColor(range.color)
            : inkColor;
      for (final (line, rect) in rectangles(range).indexed) {
        canvas.drawPath(
          _strokePath(
            filledMarks ? rect.translate(0, -rect.height * .07) : rect,
            seed: range.strokeSeed ^ (line * 0x45d9f3b),
            thickness: filledMarks ? rect.height * .86 : thickness,
            markerBand: filledMarks,
          ),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(VerseMarkerPainter oldDelegate) => true;
}
