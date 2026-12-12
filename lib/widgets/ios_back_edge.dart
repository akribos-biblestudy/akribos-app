import 'package:flutter/material.dart';

/// Shell subpages share one Navigator route. Only their leading edge offers
/// the same guarded back action as the chevron. Pushed routes retain Flutter's
/// own interactive pop gesture, and the Reader never mounts this hit target.
class IosBackEdge extends StatefulWidget {
  const IosBackEdge({super.key, required this.onBack});
  final VoidCallback onBack;

  @override
  State<IosBackEdge> createState() => _IosBackEdgeState();
}

class _IosBackEdgeState extends State<IosBackEdge> {
  Offset? _start;
  double _vertical = 0;

  @override
  Widget build(BuildContext context) => Positioned(
    top: 0,
    bottom: 0,
    left: 0,
    width: 20,
    child: GestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      onHorizontalDragDown: (details) {
        _start = details.globalPosition;
        _vertical = 0;
      },
      onHorizontalDragUpdate: (details) {
        final start = _start;
        if (start == null) return;
        final dy = (details.globalPosition.dy - start.dy).abs();
        if (dy > _vertical) _vertical = dy;
      },
      onHorizontalDragCancel: () => _start = null,
      onHorizontalDragEnd: (details) {
        final start = _start;
        _start = null;
        if (start == null || ModalRoute.isCurrentOf(context) != true) return;
        final dx = details.globalPosition.dx - start.dx;
        final speed = details.primaryVelocity ?? 0;
        final distance = MediaQuery.sizeOf(context).width * .42;
        if (dx >= 64 &&
            dx > 2 * _vertical &&
            speed >= 0 &&
            (dx >= distance || speed >= 900)) {
          widget.onBack();
        }
      },
    ),
  );
}
