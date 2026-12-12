import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

const verses = [
  'Am Anfang schuf Gott Himmel und Erde.',
  'Und die Erde war wüst und leer, und es war finster auf der Tiefe; und der Geist Gottes schwebte auf dem Wasser.',
  'Und Gott sprach: Es werde Licht! und es ward Licht.',
  'Und Gott sah, daß das Licht gut war. Da schied Gott das Licht von der Finsternis',
  'und nannte das Licht Tag und die Finsternis Nacht. Da ward aus Abend und Morgen der erste Tag.',
  'Und Gott sprach: Es werde eine Feste zwischen den Wassern, und die sei ein Unterschied zwischen den Wassern.',
];
final words = [for (final v in verses) v.split(' ')];
final offsets = [
  0,
  for (var i = 1; i < words.length; i++)
    words.take(i).fold<int>(0, (n, w) => n + w.length),
];
final flat = words.expand((w) => w).toList();
const colors = [Color(0xffffd783), Color(0xffa4dccb), Color(0xffc7b9f1)];
const names = ['Gold', 'Mint', 'Flieder'];
typedef Mark = ({int from, int to, int color});
String ref(int index) {
  final v = offsets.lastIndexWhere((offset) => offset <= index);
  return '1 Mo 1,${v + 1} · Wort ${index - offsets[v] + 1}';
}

class Marking extends StatefulWidget {
  const Marking({super.key, required this.variant});
  final int variant;
  @override
  State<Marking> createState() => _MarkingState();
}

class _MarkingState extends State<Marking> {
  final paragraphs = List.generate(verses.length, (_) => GlobalKey());
  final viewport = GlobalKey();
  final scroll = ScrollController();
  final focus = FocusNode();
  final saved = <Mark>[];
  List<Mark>? undo;
  int? anchor, extent, pointer, editing, hover;
  int color = 0;
  bool beginHandle = false, pickingEnd = false;
  Offset? dragPosition;
  Timer? autoScroll;
  int get left => math.min(anchor!, extent!);
  int get right => math.max(anchor!, extent!);
  int? hit(Offset global, {bool nearest = false}) {
    for (var v = 0; v < verses.length; v++) {
      final para =
          paragraphs[v].currentContext?.findRenderObject() as RenderParagraph?;
      if (para == null || !para.attached) continue;
      final p = para.globalToLocal(global);
      if (p.dy < 0 || p.dy >= para.size.height) continue;
      if (!nearest && (p.dx < 0 || p.dx >= para.size.width)) return null;
      final pos = para.getPositionForOffset(p).offset;
      var start = 0;
      for (var i = 0; i < words[v].length; i++) {
        final end = start + words[v][i].length;
        if (pos <= end || i == words[v].length - 1) {
          final boxes = para.getBoxesForSelection(
            TextSelection(baseOffset: start, extentOffset: end),
          );
          if (nearest || boxes.any((b) => b.toRect().inflate(2).contains(p))) {
            return offsets[v] + i;
          }
          return null;
        }
        start = end + 1;
      }
    }
    return null;
  }

  void start(int at, {bool allowExisting = true}) {
    focus.requestFocus();
    final index = allowExisting
        ? saved.lastIndexWhere((m) => m.from <= at && at <= m.to)
        : -1;
    setState(() {
      editing = index < 0 ? null : index;
      if (index < 0) {
        anchor = at;
        extent = at;
      } else {
        final m = saved[index];
        anchor = m.from;
        extent = m.to;
        color = m.color;
      }
      beginHandle = false;
      pickingEnd = widget.variant == 1;
    });
  }

  void cancel() {
    endDrag();
    setState(() {
      anchor = null;
      extent = null;
      editing = null;
      pickingEnd = false;
    });
  }

  void commit() {
    if (anchor == null) return;
    endDrag();
    setState(() {
      undo = List.of(saved);
      final m = (from: left, to: right, color: color);
      if (editing == null) {
        saved.add(m);
      } else {
        saved[editing!] = m;
      }
      anchor = null;
      extent = null;
      editing = null;
      pickingEnd = false;
    });
  }

  void moveTo(int at) {
    if (anchor == null) return;
    setState(() {
      if (beginHandle) {
        anchor = at;
      } else {
        extent = at;
      }
    });
  }

  void extend(Offset global) {
    dragPosition = global;
    final at = hit(global, nearest: true);
    if (at != null) moveTo(at);
    autoScroll ??= Timer.periodic(const Duration(milliseconds: 35), (_) {
      final box = viewport.currentContext?.findRenderObject() as RenderBox?;
      final pos = dragPosition;
      if (box == null || pos == null || !scroll.hasClients) return;
      final y = box.globalToLocal(pos).dy;
      final dy = y < 28
          ? -7
          : y > box.size.height - 28
          ? 7
          : 0;
      if (dy == 0) return;
      final target = (scroll.offset + dy)
          .clamp(0, scroll.position.maxScrollExtent)
          .toDouble();
      if (target == scroll.offset) return;
      scroll.jumpTo(target);
      final word = hit(pos, nearest: true);
      if (word != null) moveTo(word);
    });
  }

  void endDrag() {
    autoScroll?.cancel();
    autoScroll = null;
    dragPosition = null;
    pointer = null;
    penIsDown = false;
  }

  void nudge(int d) {
    if (anchor != null) {
      moveTo(((beginHandle ? anchor! : extent!) + d).clamp(0, flat.length - 1));
    }
  }

  @override
  void didUpdateWidget(Marking old) {
    super.didUpdateWidget(old);
    if (widget.variant != old.variant) {
      endDrag();
      anchor = null;
      extent = null;
      editing = null;
      pickingEnd = false;
    }
  }

  @override
  void dispose() {
    endDrag();
    focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  Color? background(int at) {
    if (anchor != null && left <= at && at <= right) return colors[color];
    for (var i = saved.length - 1; i >= 0; i--) {
      final m = saved[i];
      if (i != editing && m.from <= at && at <= m.to) return colors[m.color];
    }
    return null;
  }

  Widget verse(int v) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 26,
          child: Text(
            '${v + 1}',
            style: const TextStyle(color: Color(0xff56746b), fontSize: 12),
          ),
        ),
        Expanded(
          child: MouseRegion(
            cursor: SystemMouseCursors.text,
            onHover: (e) {
              final next = hit(e.position);
              if (next != hover) setState(() => hover = next);
            },
            onExit: (_) => setState(() => hover = null),
            child: paragraph(v),
          ),
        ),
      ],
    ),
  );
  int? gripPointer;
  bool penIsDown = false;
  Widget paragraph(int v) {
    final text = TextSpan(
      style: const TextStyle(
        fontFamily: 'AkribosText',
        fontSize: 22,
        height: 1.55,
        color: Color(0xff212e2c),
      ),
      children: [
        for (var i = 0; i < words[v].length; i++) ...[
          if (i > 0)
            TextSpan(
              text: ' ',
              style: TextStyle(
                backgroundColor:
                    background(offsets[v] + i - 1) == background(offsets[v] + i)
                    ? background(offsets[v] + i)
                    : null,
              ),
            ),
          TextSpan(
            text: words[v][i],
            style: TextStyle(
              backgroundColor: background(offsets[v] + i),
              decoration: hover == offsets[v] + i
                  ? TextDecoration.underline
                  : TextDecoration.none,
            ),
          ),
        ],
      ],
    );
    final scale = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final children = <Widget>[
          RichText(key: paragraphs[v], text: text, textScaler: scale),
        ];
        if (anchor != null && widget.variant == 0) {
          final painter = TextPainter(
            text: text,
            textDirection: TextDirection.ltr,
            textScaler: scale,
          )..layout(maxWidth: constraints.maxWidth);
          for (final begin in [true, false]) {
            final at = begin ? left : right;
            final local = at - offsets[v];
            if (local < 0 || local >= words[v].length) continue;
            final char = words[v]
                .take(local)
                .fold<int>(0, (n, w) => n + w.length + 1);
            final boxes = painter.getBoxesForSelection(
              TextSelection(
                baseOffset: char,
                extentOffset: char + words[v][local].length,
              ),
            );
            if (boxes.isEmpty) continue;
            final glyph = (begin ? boxes.first : boxes.last).toRect();
            final x = begin ? glyph.left : glyph.right;
            final y = begin ? glyph.top : glyph.bottom;
            children.add(
              Positioned(
                left: (x - 16)
                    .clamp(0, math.max(0, constraints.maxWidth - 32))
                    .toDouble(),
                top: (y - (begin ? 18 : 12))
                    .clamp(0, math.max(0, painter.height - 28))
                    .toDouble(),
                width: 32,
                height: 28,
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (e) {
                    if (penIsDown && e.kind == PointerDeviceKind.touch) return;
                    gripPointer = e.pointer;
                    setState(
                      () => beginHandle = begin
                          ? (anchor! <= extent!)
                          : (anchor! > extent!),
                    );
                  },
                  child: RawGestureDetector(
                    gestures: {
                      EagerGestureRecognizer:
                          GestureRecognizerFactoryWithHandlers<
                            EagerGestureRecognizer
                          >(EagerGestureRecognizer.new, (_) {}),
                    },
                    child: Center(
                      child: Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: const Color(0xff256058),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 1.5),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }
          painter.dispose();
        }
        return Stack(clipBehavior: Clip.none, children: children);
      },
    );
  }

  Widget handle(bool begin) {
    final at = begin ? anchor! : extent!;
    // Endpoint handles can be dragged from this large target onto any rendered word.
    return Semantics(
      selected: beginHandle == begin,
      child: GestureDetector(
        onPanStart: (_) => setState(() => beginHandle = begin),
        onPanUpdate: (e) => extend(e.globalPosition),
        onPanEnd: (_) => endDrag(),
        onPanCancel: endDrag,
        child: ChoiceChip(
          label: Text('${begin ? 'Anfang' : 'Ende'} · ${flat[at]}'),
          selected: beginHandle == begin,
          onSelected: (_) => setState(() {
            beginHandle = begin;
            pickingEnd = true;
          }),
        ),
      ),
    );
  }

  void selectAt(Offset global, {required bool pen}) {
    final at = hit(global);
    if (at == null) return;
    if (!pen && pickingEnd && anchor != null) {
      moveTo(at);
      setState(() => pickingEnd = false);
      return;
    }
    start(at, allowExisting: !pen);
  }

  @override
  Widget build(BuildContext context) {
    final active = anchor != null;
    return Column(
      children: [
        Expanded(
          key: viewport,
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(
              dragDevices: {
                PointerDeviceKind.touch,
                PointerDeviceKind.trackpad,
              },
            ),
            child: SingleChildScrollView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 660),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '1. Mose 1',
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const Text('Luther 1912'),
                      const SizedBox(height: 12),
                      Text(
                        widget.variant == 0
                            ? 'Maus ziehen · Finger halten und ziehen · Stift direkt streichen. Anfang und Ende lassen sich nachjustieren.'
                            : 'Maus: Anfang und Ende anklicken. Finger: Anfang halten, dann Endwort antippen. Der Stift markiert direkt.',
                      ),
                      const Divider(height: 28),
                      Focus(
                        focusNode: focus,
                        onKeyEvent: (node, e) {
                          if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
                            return KeyEventResult.ignored;
                          }
                          final k = e.logicalKey;
                          if (k == LogicalKeyboardKey.escape && active) {
                            cancel();
                          } else if (k == LogicalKeyboardKey.enter ||
                              k == LogicalKeyboardKey.space) {
                            if (active) {
                              commit();
                            } else {
                              start(0);
                            }
                          } else if (active &&
                              (k == LogicalKeyboardKey.arrowLeft ||
                                  k == LogicalKeyboardKey.arrowRight)) {
                            nudge(k == LogicalKeyboardKey.arrowLeft ? -1 : 1);
                          } else {
                            return KeyEventResult.ignored;
                          }
                          return KeyEventResult.handled;
                        },
                        child: Listener(
                          behavior: HitTestBehavior.opaque,
                          onPointerDown: (e) {
                            if (gripPointer == e.pointer ||
                                (penIsDown &&
                                    e.kind == PointerDeviceKind.touch)) {
                              return;
                            }
                            if (pointer != null && pointer != e.pointer) {
                              cancel();
                              return;
                            }
                            if (e.kind == PointerDeviceKind.touch) return;
                            if (e.buttons != kPrimaryButton) return;
                            final at = hit(e.position);
                            if (at == null) return;
                            pointer = e.pointer;
                            penIsDown = e.kind == PointerDeviceKind.stylus;
                            selectAt(
                              e.position,
                              pen: e.kind == PointerDeviceKind.stylus,
                            );
                          },
                          onPointerMove: (e) {
                            if (gripPointer == e.pointer) {
                              extend(e.position);
                              return;
                            }
                            if (pointer == e.pointer &&
                                (e.kind == PointerDeviceKind.stylus ||
                                    widget.variant == 0)) {
                              extend(e.position);
                            }
                          },
                          onPointerUp: (e) {
                            if (gripPointer == e.pointer) {
                              gripPointer = null;
                              endDrag();
                              return;
                            }
                            if (pointer != e.pointer) return;
                            endDrag();
                            if (e.kind == PointerDeviceKind.stylus) commit();
                          },
                          onPointerCancel: (_) {
                            if (pointer != null || gripPointer != null) {
                              gripPointer = null;
                              cancel();
                            }
                          },
                          child: GestureDetector(
                            excludeFromSemantics: true,
                            supportedDevices: const {PointerDeviceKind.touch},
                            behavior: HitTestBehavior.opaque,
                            onLongPressStart: (e) {
                              if (gripPointer != null || penIsDown) return;
                              final at = hit(e.globalPosition);
                              if (at != null) start(at);
                            },
                            onLongPressMoveUpdate: (e) {
                              if (!penIsDown) extend(e.globalPosition);
                            },
                            onLongPressEnd: (_) {
                              if (!penIsDown) endDrag();
                            },
                            onTapUp: (e) {
                              if (anchor != null &&
                                  (widget.variant == 1 || pickingEnd)) {
                                if (gripPointer != null || penIsDown) return;
                                final at = hit(e.globalPosition);
                                if (at != null) {
                                  moveTo(at);
                                  setState(() => pickingEnd = false);
                                }
                              }
                            },
                            child: Column(
                              children: [
                                for (var v = 0; v < verses.length; v++)
                                  verse(v),
                              ],
                            ),
                          ),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => start(0, allowExisting: false),
                        icon: const Icon(Icons.keyboard),
                        label: const Text(
                          'Auswahl mit Tastatur oder Tasten beginnen',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        Material(
          elevation: 4,
          color: const Color(0xfff7f6f0),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (active) ...[
                  Text(
                    '${ref(left)} bis ${ref(right)} · ${right == left ? '1 Wort' : '${right - left + 1} Wörter'}',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                  Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      handle(true),
                      handle(false),
                      IconButton(
                        tooltip: 'Ein Wort zurück',
                        onPressed: () => nudge(-1),
                        icon: const Icon(Icons.chevron_left),
                      ),
                      IconButton(
                        tooltip: 'Ein Wort weiter',
                        onPressed: () => nudge(1),
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                ],
                Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.center,
                  children: [
                    for (var i = 0; i < colors.length; i++)
                      IconButton(
                        tooltip: names[i],
                        onPressed: () => setState(() => color = i),
                        icon: CircleAvatar(
                          radius: 12,
                          backgroundColor: colors[i],
                          child: color == i
                              ? const Icon(
                                  Icons.check,
                                  size: 16,
                                  color: Colors.black,
                                )
                              : null,
                        ),
                      ),
                    if (active) ...[
                      TextButton(
                        onPressed: cancel,
                        child: const Text('Abbrechen'),
                      ),
                      FilledButton(
                        onPressed: commit,
                        child: const Text('Übernehmen'),
                      ),
                    ] else
                      Text(
                        saved.length == 1
                            ? '1 Markierung'
                            : '${saved.length} Markierungen',
                      ),
                    if (undo != null)
                      IconButton(
                        tooltip: 'Rückgängig',
                        onPressed: () {
                          cancel();
                          setState(() {
                            saved
                              ..clear()
                              ..addAll(undo!);
                            undo = null;
                          });
                        },
                        icon: const Icon(Icons.undo),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
