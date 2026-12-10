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
