import 'package:flutter/material.dart';

/// Reading chrome reacts to deliberate vertical drags in the text viewport.
class ReadingScroll extends StatefulWidget {
  const ReadingScroll({super.key, this.onFocusChanged, required this.child});

  final ValueChanged<bool>? onFocusChanged;
  final Widget child;

  @override
  State<ReadingScroll> createState() => _ReadingScrollState();
}

class _ReadingScrollState extends State<ReadingScroll> {
  double _travel = 0;

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) {
      return false;
    }
    if (notification is ScrollStartNotification ||
        notification is ScrollEndNotification) {
      _travel = 0;
    }
    if (notification is ScrollUpdateNotification &&
        notification.dragDetails != null) {
      final delta = notification.scrollDelta ?? 0;
      if (_travel.sign != delta.sign) _travel = 0;
      _travel += delta;
      if (_travel.abs() >= 24) {
        widget.onFocusChanged?.call(_travel > 0);
        _travel = 0;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: widget.child,
      );
}

/// Slide and fade an app control while returning its space to the reader.
class ReadingChrome extends StatelessWidget {
  const ReadingChrome({
    super.key,
    required this.visible,
    required this.child,
    this.axis = Axis.vertical,
    this.alignment = Alignment.topCenter,
  });

  final bool visible;
  final Widget child;
  final Axis axis;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    if (View.of(context)
        .platformDispatcher
        .accessibilityFeatures
        .disableAnimations) {
      return visible ? child : const SizedBox.shrink();
    }
    final exit = axis == Axis.vertical
        ? Offset(0, alignment.y)
        : Offset(alignment.x, 0);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 260),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInOutCubic,
      layoutBuilder: (active, outgoing) => Stack(
        alignment: alignment,
        children: [
          for (final entry in outgoing)
            IgnorePointer(
              key: entry.key,
              child: ExcludeSemantics(child: entry),
            ),
          ?active,
        ],
      ),
      transitionBuilder: (content, animation) => SizeTransition(
        axis: axis,
        alignment: alignment,
        sizeFactor: animation,
        child: SlideTransition(
          position: Tween(begin: exit, end: Offset.zero).animate(animation),
          child: FadeTransition(opacity: animation, child: content),
        ),
      ),
      child: visible
          ? KeyedSubtree(key: const ValueKey(true), child: child)
          : const SizedBox.shrink(key: ValueKey(false)),
    );
  }
}
