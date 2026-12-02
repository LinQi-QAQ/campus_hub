import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

abstract interface class ScreenBrightnessBoost {
  Future<void> setMaxBrightness(bool enabled);
}

class MethodChannelScreenBrightnessBoost implements ScreenBrightnessBoost {
  const MethodChannelScreenBrightnessBoost();

  static const _channel = MethodChannel(
    'com.linqi.campus_hub/display_brightness',
  );

  @override
  Future<void> setMaxBrightness(bool enabled) async {
    try {
      await _channel.invokeMethod<void>('setMaxBrightness', {
        'enabled': enabled,
      });
    } on MissingPluginException {
      // Desktop and other unsupported platforms keep their original brightness.
    } on PlatformException {
      // The identity page remains available if the window rejects the change.
    }
  }
}

class ParcelBrightnessScope extends StatefulWidget {
  const ParcelBrightnessScope({
    required this.enabled,
    required this.brightness,
    required this.child,
    super.key,
  });

  final bool enabled;
  final ScreenBrightnessBoost brightness;
  final Widget child;

  @override
  State<ParcelBrightnessScope> createState() => _ParcelBrightnessScopeState();
}

class _ParcelBrightnessScopeState extends State<ParcelBrightnessScope>
    with WidgetsBindingObserver {
  bool _boosted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _update(WidgetsBinding.instance.lifecycleState);
  }

  @override
  void didUpdateWidget(covariant ParcelBrightnessScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_boosted && !identical(oldWidget.brightness, widget.brightness)) {
      _boosted = false;
      unawaited(oldWidget.brightness.setMaxBrightness(false));
    }
    _update(WidgetsBinding.instance.lifecycleState);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _update(state);

  void _update(AppLifecycleState? state) {
    _set(
      widget.enabled && (state == null || state == AppLifecycleState.resumed),
    );
  }

  void _set(bool enabled) {
    if (_boosted == enabled) return;
    _boosted = enabled;
    unawaited(widget.brightness.setMaxBrightness(enabled));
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
