import 'package:flutter/material.dart';

/// A downward drag at the top of a scrollable moves the modal route itself,
/// just like a drag on the native handle.
Future<T?> showReaderBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool useSafeArea = true,
  bool showDragHandle = false,
  BoxConstraints? constraints,
  Color? backgroundColor,
  Color? barrierColor,
  ShapeBorder? shape,
}) {
  final systemReducedMotion = View.of(context)
      .platformDispatcher
      .accessibilityFeatures
      .disableAnimations;
  // E-Ink opens the sheet immediately. A closing transition still completes
  // the drag from its current position. Respect the separate OS preference.
  final style = systemReducedMotion
      ? AnimationStyle.noAnimation
      : MediaQuery.disableAnimationsOf(context)
      ? const AnimationStyle(
          duration: Duration.zero,
          reverseDuration: Duration(milliseconds: 240),
        )
      : null;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useSafeArea: useSafeArea,
    showDragHandle: showDragHandle,
    constraints: constraints,
    backgroundColor: backgroundColor,
    barrierColor: barrierColor,
    shape: shape,
    sheetAnimationStyle: style,
    builder: (_) => _PullToDismiss(child: Builder(builder: builder)),
  );
}

class _PullToDismiss extends StatefulWidget {
  const _PullToDismiss({required this.child});

  final Widget child;

  @override
  State<_PullToDismiss> createState() => _PullToDismissState();
}

class _PullToDismissState extends State<_PullToDismiss> {
  double _pull = 0, _height = 0;
  int? _pointer;
  BottomSheet? _sheet;

  void _finish({required bool dismiss}) {
    _pointer = null;
    final sheet = _sheet;
    final close = dismiss && (_pull >= 72 || _pull > _height / 2);
    _sheet = null;
    _pull = 0;
    if (sheet == null || ModalRoute.of(context)?.isCurrent != true) return;
    sheet.onDragEnd?.call(DragEndDetails(), isClosing: close);
    if (close) {
      sheet.onClosing();
    } else {
      sheet.animationController!.forward();
    }
  }

  bool _scroll(ScrollNotification notification) {
    if (_pointer == null ||
        notification.metrics.axisDirection != AxisDirection.down) {
      return false;
    }
    if (notification is OverscrollNotification &&
        notification.dragDetails != null &&
        notification.overscroll < 0 &&
        notification.metrics.pixels <= notification.metrics.minScrollExtent) {
      if (_sheet == null) {
        final sheet = context.findAncestorWidgetOfExactType<BottomSheet>();
        final box = context.findRenderObject();
        if (sheet?.animationController?.isCompleted != true ||
            box is! RenderBox ||
            !box.hasSize) {
          return false;
        }
        _height =
            box.size.height +
            (sheet!.showDragHandle == true ? kMinInteractiveDimension : 0);
        if (_height <= 0) return false;
        sheet.onDragStart?.call(
          DragStartDetails(
            globalPosition: notification.dragDetails!.globalPosition,
          ),
        );
        _sheet = sheet;
      }
      _moveSheet(-notification.overscroll);
    }
    return false;
  }

  void _moveSheet(double delta) {
    _pull = (_pull + delta).clamp(0, _height);
    _sheet!.animationController!.value = 1 - _pull / _height;
  }

  double _returnToTop(double offset) {
    if (_pull == 0) return offset;
    final previous = _pull;
    _moveSheet(offset);
    return offset + previous - _pull;
  }

  @override
  Widget build(BuildContext context) {
    final scroll = ScrollConfiguration.of(context);
    return Listener(
      onPointerDown: (event) => _pointer ??= event.pointer,
      onPointerUp: (event) {
        if (_pointer == event.pointer) _finish(dismiss: true);
      },
      onPointerCancel: (event) {
        if (_pointer == event.pointer) _finish(dismiss: false);
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: _scroll,
        child: ScrollConfiguration(
          // Report the attempted movement as overscroll without moving the
          // content inside its frame, including on iOS.
          behavior: scroll.copyWith(
            overscroll: false,
            physics: AlwaysScrollableScrollPhysics(
              parent: _SheetScrollPhysics(_returnToTop),
            ),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

class _SheetScrollPhysics extends ClampingScrollPhysics {
  const _SheetScrollPhysics(this.returnToTop, {super.parent});

  final double Function(double) returnToTop;

  @override
  _SheetScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      _SheetScrollPhysics(returnToTop, parent: buildParent(ancestor));

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) {
    if (offset < 0 &&
        position.axisDirection == AxisDirection.down &&
        position.pixels <= position.minScrollExtent) {
      // Give a reversing drag to the sheet first. The list can take any
      // remaining movement once the sheet is back in its original position.
      return returnToTop(offset);
    }
    return super.applyPhysicsToUserOffset(position, offset);
  }
}
