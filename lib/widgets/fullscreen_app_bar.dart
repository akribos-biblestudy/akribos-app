import 'dart:math' as math;
import 'dart:ui' show DisplayFeatureType;

import 'package:flutter/material.dart';

import '../features/reader/reading_scroll.dart';

class FullscreenAppBar extends StatelessWidget {
  const FullscreenAppBar({
    super.key,
    required this.visible,
    required this.title,
    required this.account,
    this.readingSlot,
    this.onBack,
  });

  final bool visible;
  final Widget title, account;
  final GlobalKey? readingSlot;
  final VoidCallback? onBack;

  static const _toolbarHeight = 52.0;
  static const _target = 48.0;
  static const _cornerInset = 24.0;
  static const _cameraGap = 8.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final center = width / 2;
      final theme = Theme.of(context);
      final ios = theme.platform == TargetPlatform.iOS;
      final system = MediaQuery.viewPaddingOf(context);
      final cutouts = MediaQuery.displayFeaturesOf(context).where(
        (feature) =>
            feature.type == DisplayFeatureType.cutout &&
            feature.bounds.top < _toolbarHeight &&
            feature.bounds.bottom > 0 &&
            feature.bounds.right > system.left &&
            feature.bounds.left < width - system.right,
      );

      var top = system.top;
      var left = system.left + _cornerInset;
      var right = system.right + _cornerInset;
      var leftLaneEnd = center;
      var rightLaneStart = center;
      var hasCentralOpening = false;
      double? islandCenter;
      for (final feature in cutouts) {
        final cutout = feature.bounds;
        top = math.max(top, cutout.bottom);
        if (cutout.right <= center) {
          left = math.max(left, cutout.right + _cameraGap);
        } else if (cutout.left >= center) {
          right = math.max(right, width - cutout.left + _cameraGap);
        } else {
          hasCentralOpening = true;
          if (cutout.top > 0) islandCenter = cutout.center.dy;
          leftLaneEnd = math.min(leftLaneEnd, cutout.left - _cameraGap);
          rightLaneStart = math.max(rightLaneStart, cutout.right + _cameraGap);
        }
      }
      if (cutouts.isEmpty && top > 0) {
        // iOS commonly reports only the safe area. A tall top inset is a
        // proxy for the island. Allow 160pt including clearance, retaining
        // the wider reservation on phones with a shallow, wide notch.
        hasCentralOpening = true;
        final opening = ios && top > _toolbarHeight
            ? 160.0
            : math.min(width * .55, 220.0);
        leftLaneEnd = center - opening / 2;
        rightLaneStart = center + opening / 2;
      }

      final hasRoomBesideCamera =
          leftLaneEnd - left >= _target &&
          width - right - rightLaneStart >= _target;
      if (!hasRoomBesideCamera) {
        left = system.left + _cornerInset;
        right = system.right + _cornerInset;
        leftLaneEnd = width - right - _target;
      }

      // On a narrow iPhone, Back takes the logo's place. Both sides still
      // have a full touch target without moving the header below the island.
      final showTitle = onBack == null || leftLaneEnd - left >= _target + 108;
      final height = hasRoomBesideCamera
          ? math.max(top, _toolbarHeight)
          : top + _toolbarHeight;
      final centerOnCamera = hasRoomBesideCamera && hasCentralOpening && ios;
      final toolbarTop = centerOnCamera
          ? ((islandCenter ?? height / 2) - _target / 2).clamp(
              0.0,
              height - _target,
            )
          : height - _target;
      final readingLeft =
          left + (leftLaneEnd - left - _target).clamp(0.0, 12.0);
      final readingEnd = hasRoomBesideCamera && hasCentralOpening
          ? leftLaneEnd
          : width - right;
      final bar = ReadingChrome(
        visible: visible,
        child: Material(
          color: theme.appBarTheme.backgroundColor ?? theme.colorScheme.surface,
          shape: theme.appBarTheme.shape,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              left,
              toolbarTop,
              right,
              height - toolbarTop - _target,
            ),
            child: SizedBox(
              height: _target,
              child: Row(
                children: [
                  SizedBox(
                    width: math.max(0, leftLaneEnd - left),
                    child: Row(
                      children: [
                        if (onBack != null)
                          SizedBox(
                            width: _target,
                            child: IconButton(
                              tooltip: 'Zurück',
                              icon: const Icon(
                                Icons.arrow_back_ios_new,
                                size: 20,
                              ),
                              onPressed: onBack,
                            ),
                          ),
                        if (showTitle) Flexible(child: title),
                      ],
                    ),
                  ),
                  const Spacer(),
                  SizedBox(width: _target, child: account),
                ],
              ),
            ),
          ),
        ),
      );
      return SizedBox(
        width: width,
        height: height,
        child: Stack(
          alignment: Alignment.topLeft,
          children: [
            bar,
            if (readingSlot != null)
              Positioned(
                left: readingLeft,
                top: toolbarTop,
                width: math.max(0, readingEnd - readingLeft),
                height: _target,
                child: SizedBox(key: readingSlot),
              ),
          ],
        ),
      );
    },
  );
}
