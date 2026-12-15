import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/akribos_theme.dart';

@immutable
class FloatingNavigationDestination {
  const FloatingNavigationDestination({
    required this.label,
    required this.icon,
    this.selectedIcon,
    this.semanticLabel,
  });

  final String label;
  final Widget icon;
  final Widget? selectedIcon;
  final String? semanticLabel;
}

/// A compact, inset destination bar for phone and tablet windows.
///
/// Only the rounded surface filters the reader behind it. High contrast and
/// E-Ink keep a solid surface with an explicit border.
/// No navigation occurs internally: the owner can flush edits before switching.
class FloatingNavigationBar extends StatelessWidget {
  const FloatingNavigationBar({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
    this.eInk = false,
    this.hideWhenKeyboardOpen = true,
    this.maxWidth = 560,
  }) : assert(destinations.length >= 4 && destinations.length <= 5),
       assert(selectedIndex >= 0 && selectedIndex < destinations.length),
       assert(maxWidth >= 280);

  final List<FloatingNavigationDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int>? onSelected;
  final bool eInk;
  final bool hideWhenKeyboardOpen;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    if (hideWhenKeyboardOpen && media.viewInsets.bottom > 0) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final ios = theme.platform == TargetPlatform.iOS;
    final dark = theme.brightness == Brightness.dark;
    final tokens = AkribosThemeTokens.of(context);
    final monochrome = eInk || tokens.eInk;
    final still = monochrome || media.disableAnimations;
    final highContrast = monochrome || media.highContrast;
    final duration = still ? Duration.zero : const Duration(milliseconds: 160);
    final foreground = monochrome
        ? Colors.black
        : dark || highContrast
        ? tokens.accent
        : Color.lerp(tokens.accent, AkribosColors.green900, .5)!;
    final background = monochrome ? Colors.white : tokens.surfaceRaised;
    final muted = monochrome
        ? Colors.black
        : highContrast
        ? theme.colorScheme.onSurface
        : Color.lerp(tokens.muted, theme.colorScheme.onSurface, .22)!;
    final selectedBackground = monochrome
        ? const Color(0xffeeeeee)
        : tokens.accentSoft;
    // Light glass catches the light along the upper edge only. The lower
    // shadow gives the indicator depth without a uniform white outline.
    final indicatorGradient = highContrast
        ? null
        : LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: dark
                ? [
                    Color.lerp(
                      selectedBackground,
                      foreground,
                      .09,
                    )!.withValues(alpha: .84),
                    selectedBackground.withValues(alpha: .65),
                  ]
                : const [Color(0xe6dbedd7), Color(0xe6c9dfc4)],
          );
    final indicatorBorder = highContrast
        ? Border.all(color: foreground, width: 1.5)
        : dark
        ? Border.all(color: Colors.white.withValues(alpha: .16))
        : null;
    final glassHighlight = Color.lerp(
      background,
      Colors.white,
      dark ? .26 : 1,
    )!;
    final labelStyle = theme.textTheme.labelSmall!.copyWith(
      fontSize: 11,
      height: 1.15,
      fontWeight: FontWeight.w600,
      letterSpacing: 0,
    );

    return SafeArea(
      top: false,
      minimum: EdgeInsets.only(bottom: ios ? 16 : 0),
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 8, 16, ios ? 0 : 18),
        child: Align(
          alignment: Alignment.bottomCenter,
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final cellWidth =
                    (constraints.maxWidth - 12) / destinations.length;
                double labelHeight = 0;
                for (final destination in destinations) {
                  final painter = TextPainter(
                    text: TextSpan(text: destination.label, style: labelStyle),
                    textDirection: Directionality.of(context),
                    textScaler: media.textScaler,
                    maxLines: 2,
                    ellipsis: '…',
                  )..layout(maxWidth: math.max(1, cellWidth - 8));
                  labelHeight = math.max(labelHeight, painter.height);
                  painter.dispose();
                }
                final height = math.max(60.0, labelHeight + 46);
                final radius = BorderRadius.circular(
                  highContrast ? 26 : (height + 10) / 2,
                );
                final surface = DecoratedBox(
                  decoration: BoxDecoration(
                    color: highContrast ? background : null,
                    gradient: highContrast
                        ? null
                        : LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              glassHighlight.withValues(
                                alpha: dark ? .42 : .78,
                              ),
                              background.withValues(alpha: dark ? .52 : .44),
                              background.withValues(alpha: dark ? .40 : .30),
                              glassHighlight.withValues(
                                alpha: dark ? .30 : .65,
                              ),
                            ],
                            stops: const [0, .14, .88, 1],
                          ),
                    border: Border.all(
                      color: monochrome
                          ? Colors.black
                          : highContrast
                          ? theme.colorScheme.onSurface
                          : Colors.white.withValues(alpha: dark ? .33 : .95),
                      width: monochrome ? 2 : (highContrast ? 1.5 : 1),
                    ),
                    borderRadius: radius,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(5),
                    child: _DestinationStrip(
                      count: destinations.length,
                      selected: selectedIndex,
                      onSelected: onSelected,
                      duration: duration,
                      indicator: BoxDecoration(
                        color: highContrast ? selectedBackground : null,
                        gradient: indicatorGradient,
                        border: indicatorBorder,
                        boxShadow: dark || highContrast
                            ? null
                            : const [
                                BoxShadow(
                                  color: Color(0xc0ffffff),
                                  offset: Offset(0, -1),
                                  blurStyle: BlurStyle.outer,
                                  blurRadius: .6,
                                ),
                                BoxShadow(
                                  color: Color(0x302a5426),
                                  offset: Offset(0, 1),
                                  blurStyle: BlurStyle.outer,
                                  blurRadius: 1.2,
                                ),
                                BoxShadow(
                                  color: Color(0x162a5426),
                                  offset: Offset(0, 2),
                                  blurStyle: BlurStyle.outer,
                                  blurRadius: 4,
                                ),
                              ],
                        borderRadius: BorderRadius.circular(
                          highContrast ? 20 : height / 2,
                        ),
                      ),
                      button: (index, highlighted) => _DestinationButton(
                        destination: destinations[index],
                        selected: selectedIndex == index,
                        highlighted: highlighted,
                        onPressed: onSelected == null
                            ? null
                            : () => onSelected!(index),
                        height: height,
                        foreground: foreground,
                        muted: muted,
                        selectedBackground: selectedBackground,
                        highContrast: highContrast,
                        duration: duration,
                        labelStyle: labelStyle,
                      ),
                    ),
                  ),
                );
                return DecoratedBox(
                  key: const ValueKey('floating-navigation-surface'),
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    boxShadow: monochrome
                        ? const []
                        : [
                            BoxShadow(
                              color: tokens.shadow,
                              blurRadius: 24,
                              offset: const Offset(0, 6),
                            ),
                            BoxShadow(
                              color: tokens.shadow,
                              blurRadius: 2,
                              offset: const Offset(0, 1),
                            ),
                          ],
                  ),
                  child: FocusTraversalGroup(
                    child: highContrast
                        ? surface
                        : ClipRRect(
                            borderRadius: radius,
                            child: BackdropFilter(
                              filter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
                              child: surface,
                            ),
                          ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// During a drag only the indicator and icon tint move. The selected screen
/// and its accessibility state belong to the shell until it accepts the change.
class _DestinationStrip extends StatefulWidget {
  const _DestinationStrip({
    required this.count,
    required this.selected,
    required this.onSelected,
    required this.duration,
    required this.indicator,
    required this.button,
  });

  final int count, selected;
  final ValueChanged<int>? onSelected;
  final Duration duration;
  final Decoration indicator;
  final Widget Function(int index, bool highlighted) button;

  @override
  State<_DestinationStrip> createState() => _DestinationStripState();
}

class _DestinationStripState extends State<_DestinationStrip> {
  double? _drag;

  void _cancel() {
    if (_drag != null) setState(() => _drag = null);
  }

  void _release(DragEndDetails details) {
    final target = _drag?.round();
    _cancel();
    // A repeat tap on Lesen opens the tab grid. Sliding back to Lesen
    // should leave the current reader alone.
    if (target != null && target != widget.selected) {
      widget.onSelected?.call(target);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth / widget.count;
      final rtl = Directionality.of(context) == TextDirection.rtl;
      final enabled = widget.onSelected != null;
      final position = _drag ?? widget.selected.toDouble();

      void follow(Offset point) {
        final x = rtl ? constraints.maxWidth - point.dx : point.dx;
        final next = (x / width - .5).clamp(0.0, widget.count - 1.0);
        if (next == _drag) return;
        if (next.round() != (_drag?.round() ?? widget.selected) &&
            widget.duration != Duration.zero) {
          HapticFeedback.selectionClick();
        }
        setState(() => _drag = next);
      }

      // An accepted Flutter drag also ends on a system pointer cancellation.
      // Discard its provisional position before the drag recognizer ends.
      return Listener(
        onPointerCancel: (_) => _cancel(),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onHorizontalDragStart: enabled
              ? (d) => follow(d.localPosition)
              : null,
          onHorizontalDragUpdate: enabled
              ? (d) => follow(d.localPosition)
              : null,
          onHorizontalDragEnd: enabled ? _release : null,
          onHorizontalDragCancel: _cancel,
          child: Stack(
            children: [
              AnimatedPositionedDirectional(
                duration: _drag == null ? widget.duration : Duration.zero,
                curve: Curves.easeOutCubic,
                start: position * width,
                width: width,
                top: 0,
                bottom: 0,
                child: DecoratedBox(
                  key: const ValueKey('navigation-indicator'),
                  decoration: widget.indicator,
                ),
              ),
              Row(
                children: [
                  for (var index = 0; index < widget.count; index++)
                    Expanded(
                      child: widget.button(index, index == position.round()),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _DestinationButton extends StatefulWidget {
  const _DestinationButton({
    required this.destination,
    required this.selected,
    required this.highlighted,
    required this.onPressed,
    required this.height,
    required this.foreground,
    required this.muted,
    required this.selectedBackground,
    required this.highContrast,
    required this.duration,
    required this.labelStyle,
  });
  final FloatingNavigationDestination destination;
  final bool selected, highlighted, highContrast;
  final VoidCallback? onPressed;
  final double height;
  final Color foreground, muted, selectedBackground;
  final Duration duration;
  final TextStyle labelStyle;
  @override
  State<_DestinationButton> createState() => _DestinationButtonState();
}

class _DestinationButtonState extends State<_DestinationButton> {
  bool _focused = false, _pressed = false;
  @override
  Widget build(BuildContext context) {
    final color = widget.highlighted ? widget.foreground : widget.muted;
    return Semantics(
      key: ValueKey('navigation-${widget.destination.label}'),
      container: true,
      button: true,
      selected: widget.selected,
      enabled: widget.onPressed != null,
      label: widget.destination.semanticLabel ?? widget.destination.label,
      onTap: widget.onPressed,
      child: ExcludeSemantics(
        child: Tooltip(
          // A pause before sliding must not give a long-press tooltip the drag.
          triggerMode: TooltipTriggerMode.manual,
          message: widget.destination.semanticLabel ?? widget.destination.label,
          child: FocusableActionDetector(
            enabled: widget.onPressed != null,
            onShowFocusHighlight: (value) => setState(() => _focused = value),
            actions: {
              ActivateIntent: CallbackAction<ActivateIntent>(
                onInvoke: (_) {
                  widget.onPressed?.call();
                  return null;
                },
              ),
            },
            mouseCursor: widget.onPressed == null
                ? SystemMouseCursors.basic
                : SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onPressed,
              onTapDown: widget.onPressed == null
                  ? null
                  : (_) => setState(() => _pressed = true),
              onTapUp: (_) => setState(() => _pressed = false),
              onTapCancel: () => setState(() => _pressed = false),
              child: AnimatedContainer(
                duration: widget.duration,
                height: widget.height,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
                decoration: BoxDecoration(
                  color: _pressed && !widget.highlighted
                      ? widget.selectedBackground
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(
                    widget.highContrast ? 20 : widget.height / 2,
                  ),
                  border: Border.all(
                    color: _focused ? widget.foreground : Colors.transparent,
                    width: 1.5,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconTheme(
                      data: IconThemeData(size: 23, color: color),
                      child: widget.highlighted
                          ? widget.destination.selectedIcon ??
                                widget.destination.icon
                          : widget.destination.icon,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      widget.destination.label,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: widget.labelStyle.copyWith(color: color),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
