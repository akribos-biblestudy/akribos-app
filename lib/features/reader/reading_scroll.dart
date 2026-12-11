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

/// Slide and fade an app control. Overlays can keep their measured size.
class ReadingChrome extends StatelessWidget {
  const ReadingChrome({
    super.key,
    required this.visible,
    required this.child,
    this.axis = Axis.vertical,
    this.alignment = Alignment.topCenter,
    this.maintainSize = false,
  });

  final bool visible;
  final Widget child;
  final Axis axis;
  final Alignment alignment;
  final bool maintainSize;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = View.of(context)
        .platformDispatcher
        .accessibilityFeatures
        .disableAnimations;
    final exit = axis == Axis.vertical
        ? Offset(0, alignment.y)
        : Offset(alignment.x, 0);
    if (maintainSize) {
      return TweenAnimationBuilder<double>(
        tween: Tween(end: visible ? 1 : 0),
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 260),
        curve: Curves.easeInOutCubic,
        child: ExcludeFocus(
          excluding: !visible,
          child: ExcludeSemantics(
            excluding: !visible,
            child: IgnorePointer(ignoring: !visible, child: child),
          ),
        ),
        builder: (_, progress, child) => ClipRect(
          child: FractionalTranslation(
            translation: exit * (1 - progress),
            child: Opacity(opacity: progress, child: child),
          ),
        ),
      );
    }
    if (reduceMotion) return visible ? child : const SizedBox.shrink();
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

/// Keep the content viewport fixed and report the fully extended toolbar
/// height for reaching the start of the scroll content.
class ReadingTopOverlay extends StatelessWidget {
  const ReadingTopOverlay({
    super.key,
    required this.chrome,
    required this.body,
  });

  final Widget chrome;
  final Widget Function(double topInset) body;

  @override
  Widget build(BuildContext context) => CustomMultiChildLayout(
    delegate: _ReadingOverlayLayout(),
    children: [
      LayoutId(
        id: _ReadingOverlaySlot.body,
        child: LayoutBuilder(
          builder: (_, constraints) =>
              SizedBox.expand(child: body(constraints.minHeight)),
        ),
      ),
      LayoutId(id: _ReadingOverlaySlot.chrome, child: chrome),
    ],
  );
}

enum _ReadingOverlaySlot { body, chrome }

class _ReadingOverlayLayout extends MultiChildLayoutDelegate {
  @override
  void performLayout(Size size) {
    final chrome = layoutChild(
      _ReadingOverlaySlot.chrome,
      BoxConstraints.tightFor(width: size.width),
    );
    // The full height is the viewport. Its minimum records the part covered by
    // the toolbar, measured before the scroll view's first layout.
    layoutChild(
      _ReadingOverlaySlot.body,
      BoxConstraints(
        minWidth: size.width,
        maxWidth: size.width,
        minHeight: chrome.height.clamp(0.0, size.height),
        maxHeight: size.height,
      ),
    );
    positionChild(_ReadingOverlaySlot.body, Offset.zero);
    positionChild(_ReadingOverlaySlot.chrome, Offset.zero);
  }

  @override
  bool shouldRelayout(_ReadingOverlayLayout oldDelegate) => false;
}
