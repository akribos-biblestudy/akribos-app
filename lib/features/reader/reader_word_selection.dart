import 'dart:async';
import 'dart:ui' show BoxHeightStyle;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../core/json.dart';
import 'books.dart';
import 'verse_text.dart';

typedef WordPoint = ({int verse, int index});

typedef _Point = ({int book, int chapter, WordPoint word});

int _compareChapters(_Point a, _Point b) => a.book != b.book
    ? a.book.compareTo(b.book)
    : a.chapter.compareTo(b.chapter);

int _compare(_Point a, _Point b) {
  final chapter = _compareChapters(a, b);
  if (chapter != 0) return chapter;
  if (a.word.verse != b.word.verse) return a.word.verse.compareTo(b.word.verse);
  return a.word.index.compareTo(b.word.index);
}

/// Visible, inclusive word boundaries. Persisted highlights are always split
/// at chapter boundaries before converting them to request fields.
class ReaderWordRange {
  ReaderWordRange(int book, int chapter, WordPoint a, WordPoint b)
    : this._between(
        (book: book, chapter: chapter, word: a),
        (book: book, chapter: chapter, word: b),
      );

  ReaderWordRange.between(Json a, int startWord, Json b, int endWord)
    : this._between(_at(a, startWord), _at(b, endWord));

  ReaderWordRange._between(_Point a, _Point b)
    : _start = _compare(a, b) <= 0 ? a : b,
      _end = _compare(a, b) <= 0 ? b : a;

  static _Point _at(Json ref, int index) => (
    book: asInt(ref['book']),
    chapter: asInt(ref['chapter']),
    word: (verse: asInt(ref['verse']), index: index),
  );
  final _Point _start, _end;
  int get book => _start.book;
  int get chapter => _start.chapter;
  WordPoint get first => _start.word;
  WordPoint get last => _end.word;
  bool get spansChapters =>
      _start.book != _end.book || _start.chapter != _end.chapter;

  bool sameBounds(ReaderWordRange? other) =>
      other != null && _start == other._start && _end == other._end;

  bool sameChapter(Json reference) =>
      reference['book'] == book && reference['chapter'] == chapter;
  bool endsIn(Json reference) =>
      reference['book'] == _end.book && reference['chapter'] == _end.chapter;

  bool contains(WordPoint word) =>
      _contains((book: book, chapter: chapter, word: word));

  bool _contains(_Point point) =>
      _compare(_start, point) <= 0 && _compare(point, _end) <= 0;

  bool containsAt(Json ref, int index) => _contains(_at(ref, index));

  bool includesChapter(Json ref) {
    final point = _at(ref, 0);
    return _compareChapters(_start, point) <= 0 &&
        _compareChapters(point, _end) <= 0;
  }

  bool includesVerse(Json ref) =>
      _compare(_start, _at(ref, first.index)) <= 0 &&
      _compare(_at(ref, last.index), _end) <= 0;

  /// Never infer Strong positions from display words. Keep punctuation and
  /// notes outside the quoted text when they belong to unselected words.
  String excerpt(int verse, List<dynamic> segments) {
    final runs = verseRuns(segments);
    bool included(VerseRun run) =>
        run.wordIndex != null &&
        contains((verse: verse, index: run.wordIndex!));
    final start = runs.indexWhere(included);
    if (start < 0) return '';
    return runs
        .getRange(start, runs.lastIndexWhere(included) + 1)
        .where((run) => run.note == null)
        .map((run) => run.text)
        .join()
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  Json get reference => {
    'book': book,
    'chapter': chapter,
    'verse': first.verse,
  };

  String shareText(List<Json> cells, String title, Uri origin) {
    final text = cells
        .map(
          (cell) => excerpt(
            asInt(cell['verse']),
            cell['segments'] as List? ?? const [],
          ),
        )
        .where((part) => part.isNotEmpty)
        .join(' ');
    final end = asInt(cells.last['verseEnd'], last.verse);
    final ref = referenceLabel({
      ...reference,
      if (end > first.verse) 'verseEnd': end,
    });
    return '$text ($title)\n${origin.resolve('/$ref')}';
  }

  Json fields(String resourceId) {
    if (spansChapters) {
      throw StateError('A highlight must stay within one chapter');
    }
    return {
      'resourceId': resourceId,
      'startWord': first.index,
      'endWord': last.index,
      if (first.verse != last.verse) 'endVerse': last.verse,
    };
  }

  static ReaderWordRange? fromMark(Json ref, Json mark, String resourceId) {
    if (mark['resourceId'] != resourceId ||
        mark['startWord'] is! int ||
        mark['endWord'] is! int) {
      return null;
    }
    final verse = asInt(mark['verse']);
    return ReaderWordRange(
      asInt(ref['book']),
      asInt(ref['chapter']),
      (verse: verse, index: asInt(mark['startWord'])),
      (verse: asInt(mark['endVerse'], verse), index: asInt(mark['endWord'])),
    );
  }
}

typedef _Block = ({
  VerseTextState text,
  RenderParagraph render,
  List<Json> refs,
});

/// Keep one long-press recognizer on the viewport, even if the paragraph that
/// received the initial press is recycled during edge scrolling. Span taps
/// still enter Flutter's gesture arena directly and retain their Strong links.
class ReaderWordSelector extends StatefulWidget {
  const ReaderWordSelector({
    super.key,
    required this.child,
    required this.paragraphs,
    required this.visible,
    required this.references,
    required this.scroll,
    required this.topInset,
    required this.range,
    required this.savedMarkAt,
    required this.onChange,
    required this.onBlankTap,
    required this.enabled,
  });
  final Widget child;
  final Map<String, GlobalKey<VerseTextState>> paragraphs;
  final Iterable<String> visible;
  final Map<String, List<Json>> references;
  final ScrollController scroll;
  final double topInset;
  final ReaderWordRange? range;
  final ReaderWordRange? Function(ReaderWordRange point) savedMarkAt;
  final void Function(ReaderWordRange range, {required bool reopening})
  onChange;
  final VoidCallback? onBlankTap;
  final bool enabled;

  @override
  State<ReaderWordSelector> createState() => _ReaderWordSelectorState();
}

class _ReaderWordSelectorState extends State<ReaderWordSelector> {
  final _stack = GlobalKey();
  Timer? _timer;
  ReaderWordRange? _preview;
  bool _reopening = false;
  _Point? _fixed, _last;
  Offset? _touch, _startTouch;
  Offset _adjust = Offset.zero;

  Iterable<_Block> _blocks() sync* {
    for (final key in widget.visible) {
      final text = widget.paragraphs[key]?.currentState;
      final render = text?.paragraph;
      final refs = widget.references[key];
      if (text == null ||
          !text.mounted ||
          render == null ||
          !render.attached ||
          !render.hasSize ||
          refs == null ||
          refs.isEmpty) {
        continue;
      }
      yield (text: text, render: render, refs: refs);
    }
  }

  _Point _point(_Block block, DisplayWord word) =>
      ReaderWordRange._at(block.refs[word.passage], word.index);

  void _start(LongPressStartDetails details) {
    _stop();
    final global = details.globalPosition;
    for (final block in _blocks()) {
      final local = block.render.globalToLocal(global);
      if (!(Offset.zero & block.render.size).contains(local)) continue;
      final hit = block.text.wordAt(local, snap: false);
      if (hit == null) {
        if (!block.text.selectNumberAt(local)) widget.onBlankTap?.call();
        return;
      }
      final word = _point(block, hit);
      final range = ReaderWordRange._between(word, word);
      _fixed = _last = word;
      _startTouch = global;
      HapticFeedback.selectionClick();
      // Resolve once, before the first painted frame. The action bar waits
      // until release, but uses the very same bounds even after a refresh.
      final saved = widget.savedMarkAt(range);
      _reopening = saved != null;
      final end = block.text.words.lastWhere((w) => w.passage == hit.passage);
      setState(() {
        _preview =
            saved ??
            (widget.range?._contains(word) == true
                ? range
                : ReaderWordRange(word.book, word.chapter, (
                    verse: word.word.verse,
                    index: 0,
                  ), _point(block, end).word));
      });
      return;
    }
    widget.onBlankTap?.call();
  }

  void _move(Offset global) {
    final fixed = _fixed;
    if (!widget.enabled || fixed == null) return;
    if (_startTouch != null && (global - _startTouch!).distance < 5) return;
    _startTouch = null;
    _touch = global;
    final position = global + _adjust;
    var distance = double.infinity;
    _Point? next;
    for (final block in _blocks()) {
      final local = block.render.globalToLocal(position);
      final height = block.render.size.height;
      final y = local.dy.clamp(0.0, height);
      final delta = (local.dy - y).abs();
      if (delta >= distance) continue;
      final word = block.text.wordAt(Offset(local.dx, y), snap: true);
      if (word == null) continue;
      next = _point(block, word);
      distance = delta;
      if (delta == 0) break;
    }
    if (next != null && next != _last) {
      _last = next;
      _reopening = false;
      setState(() => _preview = ReaderWordRange._between(fixed, next!));
    }
    _edgeScroll();
  }

  double _speed() {
    final viewport = _stack.currentContext?.findRenderObject() as RenderBox?;
    final touch = _touch;
    if (viewport == null || touch == null || !widget.scroll.hasClients) {
      return 0;
    }
    final y = viewport.globalToLocal(touch).dy;
    final top = widget.topInset + 36;
    final bottom = viewport.size.height - 36;
    if (top >= bottom) return 0;
    final dy = y - y.clamp(top, bottom);
    return (dy * .23).clamp(-12.0, 12.0);
  }

  void _edgeScroll() {
    if (_timer != null || _speed() == 0) return;
    _timer = Timer.periodic(const Duration(milliseconds: 24), (_) {
      final speed = _speed();
      if (speed == 0) {
        _timer?.cancel();
        _timer = null;
        return;
      }
      final pos = widget.scroll.position;
      final target = (pos.pixels + speed).clamp(
        pos.minScrollExtent,
        pos.maxScrollExtent,
      );
      if (target == pos.pixels) return;
      widget.scroll.jumpTo(target);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _touch != null) _move(_touch!);
      });
    });
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    _fixed = _last = null;
    _preview = null;
    _reopening = false;
    _touch = _startTouch = null;
    _adjust = Offset.zero;
  }

  void _finish() {
    final preview = _preview;
    final reopening = _reopening;
    setState(_stop);
    if (preview != null && widget.enabled) {
      widget.onChange(preview, reopening: reopening);
    }
  }

  void _cancel() {
    if (_fixed != null) setState(_stop);
  }

  @override
  void didUpdateWidget(ReaderWordSelector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled || widget.range == null && oldWidget.range != null) {
      _stop();
    }
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  Widget _handle(bool leading, _WordOverlay overlay) {
    return RawGestureDetector(
      key: ValueKey(leading ? 'word-leading' : 'word-trailing'),
      behavior: HitTestBehavior.translucent,
      gestures: {
        PanGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<PanGestureRecognizer>(
              PanGestureRecognizer.new,
              (pan) {
                pan
                  ..gestureSettings = const DeviceGestureSettings(touchSlop: 3)
                  ..dragStartBehavior = DragStartBehavior.down
                  ..onStart = (details) {
                    final range = widget.range;
                    if (range == null) return;
                    _stop();
                    _fixed = leading ? range._end : range._start;
                    _last = leading ? range._start : range._end;
                    // Follow the measured line center, even at large font sizes
                    // or when the toolbar forced the dot to switch sides.
                    _adjust = Offset(
                      0,
                      overlay.toLineCenter[leading ? 0 : 1] ?? 0,
                    );
                  }
                  ..onUpdate = (details) {
                    _move(details.globalPosition);
                  }
                  ..onEnd = (_) {
                    _finish();
                  }
                  ..onCancel = _cancel;
              },
            ),
      },
      child: IgnorePointer(
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: overlay.color,
              shape: BoxShape.circle,
              border: Border.all(
                color: Theme.of(context).colorScheme.surface,
                width: 1.5,
              ),
            ),
            child: const SizedBox.square(dimension: 16),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    final range = _preview ?? widget.range;
    final overlay = range == null
        ? null
        : _WordOverlay(
            range,
            color,
            _stack,
            _blocks,
            widget.scroll,
            widget.topInset,
            _adjust == Offset.zero ? null : _fixed,
            _adjust.dy,
          );
    return Listener(
      onPointerCancel: (_) => _cancel(),
      child: GestureDetector(
        excludeFromSemantics: true,
        behavior: HitTestBehavior.translucent,
        onTap: widget.onBlankTap,
        onLongPressStart: widget.enabled ? _start : null,
        onLongPressMoveUpdate: widget.enabled
            ? (d) => _move(d.globalPosition)
            : null,
        onLongPressEnd: widget.enabled ? (_) => _finish() : null,
        child: Stack(
          key: _stack,
          fit: StackFit.expand,
          children: [
            widget.child,
            if (overlay != null)
              ClipRect(
                child: CustomPaint(
                  painter: overlay,
                  child: Flow(
                    delegate: _WordHandles(overlay, widget.scroll),
                    children: [_handle(true, overlay), _handle(false, overlay)],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Resolve the real text boxes during paint so a change of width, font or
/// scroll position never leaves handles behind at old screen coordinates.
class _WordOverlay extends CustomPainter {
  _WordOverlay(
    this.range,
    this.color,
    this.stack,
    this.blocks,
    ScrollController scroll,
    this.topInset,
    this.fixed,
    this.dragOffset,
  ) : super(repaint: scroll);
  final _Point? fixed;
  final double dragOffset;
  final toLineCenter = <int, double>{};
  final double topInset;
  final ReaderWordRange range;
  final Color color;
  final GlobalKey stack;
  final Iterable<_Block> Function() blocks;

  @override
  bool hitTest(Offset position) => false;

  @override
  void paint(Canvas canvas, Size size) {
    geometry(size, canvas);
  }

  // Flow is a separate repaint boundary. It can paint before its parent,
  // particularly when the selection changes during a drag.
  Map<int, Offset> geometry(Size size, [Canvas? canvas]) {
    final handles = <int, Offset>{};
    final viewport = stack.currentContext?.findRenderObject() as RenderBox?;
    if (viewport == null || size.height < topInset + 40) return handles;
    final fill = Paint()..color = color.withValues(alpha: .24);
    final stroke = Paint()
      ..color = color
      ..strokeWidth = 2;
    for (final block in blocks()) {
      final origin = block.render.localToGlobal(
        Offset.zero,
        ancestor: viewport,
      );
      if (origin.dy >= size.height ||
          origin.dy + block.render.size.height < 0) {
        continue;
      }
      DisplayWord? first, last;
      for (final word in block.text.words) {
        final point = ReaderWordRange._at(block.refs[word.passage], word.index);
        if (_compare(range._end, point) < 0) break;
        if (_compare(point, range._start) < 0) continue;
        first ??= word;
        last = word;
      }
      if (first == null || last == null) continue;
      final boxes = block.render.getBoxesForSelection(
        TextSelection(baseOffset: first.start, extentOffset: last.end),
        boxHeightStyle: BoxHeightStyle.max,
      );
      if (boxes.isEmpty) continue;
      for (final box in boxes) {
        canvas?.drawRect(box.toRect().shift(origin), fill);
      }
      void stem(int i, TextBox box, bool leading) {
        final x = origin.dx + (leading ? box.start : box.end);
        final y = origin.dy + (leading ? box.top : box.bottom);
        // An aligned verse can begin immediately below the floating toolbar.
        // Tuck its grip alongside the line so the whole target remains usable.
        final center = origin.dy + (box.top + box.bottom) / 2;
        if (center < topInset || center > size.height) return;
        final dragging = fixed == (leading ? range._end : range._start);
        final preferred = dragging
            ? center - dragOffset
            : y + (leading ? -5 : 5);
        final clipped = preferred < topInset + 8 || preferred > size.height - 8;
        final other = origin.dy + (leading ? box.bottom : box.top);
        final dot = Offset(
          x,
          clipped ? other.clamp(topInset + 20, size.height - 20) : preferred,
        );
        final top = origin.dy + box.top;
        final bottom = origin.dy + box.bottom;
        canvas?.drawLine(
          Offset(x, dot.dy < top ? dot.dy : top.clamp(topInset, size.height)),
          Offset(
            x,
            dot.dy > bottom ? dot.dy : bottom.clamp(topInset, size.height),
          ),
          stroke,
        );
        toLineCenter[i] = center - dot.dy;
        handles[i] = dot;
      }

      if (range.sameChapter(block.refs.first) &&
          first.index == range.first.index &&
          block.refs[first.passage]['verse'] == range.first.verse) {
        stem(0, boxes.first, true);
      }
      if (range.endsIn(block.refs.last) &&
          last.index == range.last.index &&
          block.refs[last.passage]['verse'] == range.last.verse) {
        stem(1, boxes.last, false);
      }
    }
    return handles;
  }

  @override
  bool shouldRepaint(_WordOverlay oldDelegate) => true;
}

class _WordHandles extends FlowDelegate {
  _WordHandles(this.overlay, ScrollController scroll) : super(repaint: scroll);
  final _WordOverlay overlay;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      const BoxConstraints.tightFor(width: 40, height: 40);

  @override
  void paintChildren(FlowPaintingContext context) {
    for (final entry in overlay.geometry(context.size).entries) {
      final p = entry.value;
      context.paintChild(
        entry.key,
        transform: Matrix4.translationValues(p.dx - 20, p.dy - 20, 0),
      );
    }
  }

  @override
  bool shouldRepaint(_WordHandles oldDelegate) => true;
}
