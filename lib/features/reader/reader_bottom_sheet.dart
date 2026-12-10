import 'package:flutter/material.dart';

/// The native handle still drags the route. Pulling past the content's top
/// edge uses the same dismissal from a scrollable, even with short content.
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
  AnimationStyle? sheetAnimationStyle,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: isScrollControlled,
  useSafeArea: useSafeArea,
  showDragHandle: showDragHandle,
  constraints: constraints,
  backgroundColor: backgroundColor,
  barrierColor: barrierColor,
  shape: shape,
  sheetAnimationStyle:
      sheetAnimationStyle ??
      (MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null),
  builder: (_) => _PullToDismiss(child: Builder(builder: builder)),
);

class _PullToDismiss extends StatefulWidget {
  const _PullToDismiss({required this.child});

  final Widget child;

  @override
  State<_PullToDismiss> createState() => _PullToDismissState();
}

class _PullToDismissState extends State<_PullToDismiss> {
  double _pull = 0;
  bool _settling = false;
  int? _pointer;

  void _finish({required bool dismiss}) {
    _pointer = null;
    if (dismiss && _pull >= 72 && ModalRoute.of(context)?.isCurrent == true) {
      // An explicit gesture closes the sheet even from a nested action page.
      Navigator.pop(context);
      return;
    }
    if (_pull != 0) {
      setState(() {
        _settling = true;
        _pull = 0;
      });
    }
  }

  bool _scroll(ScrollNotification notification) {
    if (_pointer == null ||
        notification.metrics.axisDirection != AxisDirection.down) {
      return false;
    }
    final metrics = notification.metrics;
    double? delta;
    if (notification is OverscrollNotification &&
        notification.dragDetails != null &&
        notification.overscroll < 0 &&
        metrics.pixels <= metrics.minScrollExtent) {
      delta = -notification.overscroll;
    } else if (notification is ScrollUpdateNotification &&
        notification.dragDetails != null) {
      // iOS allows the position itself to move outside the scroll bounds.
      if (_pull > 0 || metrics.pixels < metrics.minScrollExtent) {
        delta = notification.dragDetails!.delta.dy;
      }
    }
    if (delta != null) {
      final next = (_pull + delta).clamp(0.0, 180.0);
      if (next != _pull) {
        setState(() {
          _settling = false;
          _pull = next;
        });
      }
    }
    return false;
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
          behavior: scroll.copyWith(
            physics: AlwaysScrollableScrollPhysics(
              parent: scroll.getScrollPhysics(context),
            ),
          ),
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: _pull * .55),
            duration: _settling && !MediaQuery.disableAnimationsOf(context)
                ? const Duration(milliseconds: 160)
                : Duration.zero,
            curve: Curves.easeOutCubic,
            builder: (_, offset, child) =>
                Transform.translate(offset: Offset(0, offset), child: child),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
