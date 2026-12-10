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
    this.readingTitle,
    this.back,
  });

  final bool visible;
  final Widget title, account;
  final Widget? back, readingTitle;

  static const _toolbarHeight = 52.0;
  static const _target = 48.0;
  static const _cornerInset = 24.0;
  static const _cameraGap = 8.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final center = width / 2;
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
      for (final feature in cutouts) {
        final cutout = feature.bounds;
        top = math.max(top, cutout.bottom);
        if (cutout.right <= center) {
          left = math.max(left, cutout.right + _cameraGap);
        } else if (cutout.left >= center) {
          right = math.max(right, width - cutout.left + _cameraGap);
        } else {
          hasCentralOpening = true;
          leftLaneEnd = math.min(leftLaneEnd, cutout.left - _cameraGap);
          rightLaneStart = math.max(rightLaneStart, cutout.right + _cameraGap);
        }
      }
      if (cutouts.isEmpty && top > 0) {
        // Some platforms report only a safe area. Leave a central opening
        // wide enough for a notch while using the strips to either side.
        hasCentralOpening = true;
        final opening = math.min(width * .55, 220.0);
        leftLaneEnd = center - opening / 2;
        rightLaneStart = center + opening / 2;
      }

      final readingLeft = left;
      final readingEnd = hasCentralOpening ? leftLaneEnd : width - right;
      final roomForReading = readingEnd - readingLeft >= _target;
      final leftTargets = back == null ? _target : 2 * _target;
      final hasRoomBesideCamera =
          leftLaneEnd - left >= leftTargets &&
          width - right - rightLaneStart >= _target;
      if (!hasRoomBesideCamera) {
        left = system.left + _cornerInset;
        right = system.right + _cornerInset;
        leftLaneEnd = width - right - _target;
      }

      final theme = Theme.of(context);
      final bar = ReadingChrome(
        visible: visible,
        child: Material(
          color: theme.appBarTheme.backgroundColor ?? theme.colorScheme.surface,
          shape: theme.appBarTheme.shape,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              left,
              (hasRoomBesideCamera ? 0 : top) + _toolbarHeight - _target,
              right,
              0,
            ),
            child: SizedBox(
              height: _target,
              child: Row(
                children: [
                  SizedBox(
                    width: math.max(0, leftLaneEnd - left),
                    child: Row(
                      children: [
                        if (back != null) SizedBox(width: _target, child: back),
                        Flexible(child: title),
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
      return ConstrainedBox(
        constraints: BoxConstraints(minHeight: top),
        child: Stack(
          alignment: Alignment.topLeft,
          children: [
            bar,
            if (readingTitle != null)
              ReadingChrome(
                visible: !visible,
                alignment: Alignment.bottomLeft,
                child: Padding(
                  padding: EdgeInsets.only(
                    left: roomForReading
                        ? readingLeft
                        : system.left + _cornerInset,
                    top: roomForReading ? 0 : top,
                  ),
                  child: SizedBox(
                    width: roomForReading
                        ? readingEnd - readingLeft
                        : math.max(
                            0,
                            width - system.horizontal - 2 * _cornerInset,
                          ),
                    height: roomForReading ? math.max(top, 40) : 40,
                    child: readingTitle,
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}
