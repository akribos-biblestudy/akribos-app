import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The app shell owns this once, above all retained navigation branches.
class ReadingScreenAwake extends StatefulWidget {
  const ReadingScreenAwake({
    super.key,
    required this.reading,
    required this.child,
  });

  final bool reading;
  final Widget child;

  @override
  State<ReadingScreenAwake> createState() => _ReadingScreenAwakeState();
}

class _ReadingScreenAwakeState extends State<ReadingScreenAwake>
    with WidgetsBindingObserver {
  static const channel = MethodChannel('de.akribos.app/reading');
  bool _enabled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sync(WidgetsBinding.instance.lifecycleState);
  }

  @override
  void didUpdateWidget(ReadingScreenAwake oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync(WidgetsBinding.instance.lifecycleState);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _sync(state);

  void _sync(AppLifecycleState? state) =>
      _set(widget.reading && state == AppLifecycleState.resumed);

  void _set(bool enabled) {
    if (enabled == _enabled) return;
    _enabled = enabled;
    unawaited(_setPlatformFlag(enabled));
  }

  Future<void> _setPlatformFlag(bool enabled) async {
    try {
      await channel.invokeMethod<void>('setKeepScreenOn', enabled);
    } on MissingPluginException {
      // The window flag exists on the two native platforms only.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _set(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
