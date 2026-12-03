import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../core/campus_session.dart';
import 'home_widget_snapshot.dart';

enum CampusHomeWidgetKind {
  nextLesson('next_lesson'),
  todaySchedule('today_schedule');

  const CampusHomeWidgetKind(this.platformValue);
  final String platformValue;
}

enum CampusWidgetLaunchAction { home, parcels, identity }

abstract interface class HomeWidgetBridge {
  bool get isSupported;
  Future<void> syncSnapshot(String jsonPayload);
  Future<bool> requestPinWidget(CampusHomeWidgetKind kind);
  Future<CampusWidgetLaunchAction?> consumeLaunchAction();
  void setLaunchActionHandler(ValueChanged<CampusWidgetLaunchAction>? handler);
}

class PlatformHomeWidgetBridge implements HomeWidgetBridge {
  const PlatformHomeWidgetBridge();

  static const _channel = MethodChannel('com.linqi.campus_hub/home_widget');

  @override
  bool get isSupported => Platform.isAndroid;

  CampusWidgetLaunchAction? _parse(Object? value) => CampusWidgetLaunchAction
      .values
      .where((action) => action.name == value)
      .firstOrNull;

  @override
  Future<void> syncSnapshot(String jsonPayload) async {
    if (isSupported) {
      await _channel.invokeMethod<void>('syncSnapshot', jsonPayload);
    }
  }

  @override
  Future<bool> requestPinWidget(CampusHomeWidgetKind kind) async =>
      isSupported &&
      (await _channel.invokeMethod<bool>(
            'requestPinWidget',
            kind.platformValue,
          ) ??
          false);

  @override
  Future<CampusWidgetLaunchAction?> consumeLaunchAction() async => isSupported
      ? _parse(await _channel.invokeMethod<Object?>('consumeLaunchAction'))
      : null;

  @override
  void setLaunchActionHandler(ValueChanged<CampusWidgetLaunchAction>? handler) {
    if (!isSupported) return;
    _channel.setMethodCallHandler(
      handler == null
          ? null
          : (call) async {
              if (call.method != 'launchAction') return;
              if (_parse(call.arguments) case final action?) handler(action);
            },
    );
  }
}

class HomeWidgetController extends ChangeNotifier with WidgetsBindingObserver {
  HomeWidgetController({
    required this.session,
    required this.bridge,
    required this.now,
    required this.onLaunchAction,
  }) {
    session.addListener(_onChanged);
    WidgetsBinding.instance.addObserver(this);
    if (bridge.isSupported) {
      bridge.setLaunchActionHandler(_handleLaunchAction);
      unawaited(_consume());
      unawaited(sync());
    }
  }

  final CampusSession session;
  final HomeWidgetBridge bridge;
  final DateTime Function() now;
  final ValueChanged<CampusWidgetLaunchAction> onLaunchAction;
  Future<void> _pending = Future.value();
  String? _sent;
  bool _disposed = false;

  bool get isSupported => bridge.isSupported;
  HomeWidgetSnapshot get snapshot =>
      buildHomeWidgetSnapshot(session.data, now());

  void _onChanged() {
    notifyListeners();
    unawaited(sync());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _onChanged();
  }

  Future<bool> sync({bool force = false}) {
    if (!isSupported || _disposed) return Future.value(false);
    final task = _pending.then((_) async {
      if (_disposed) return false;
      final instant = now();
      final snapshot = buildHomeWidgetSnapshot(session.data, instant);
      final payload = snapshot.toJson();
      final state = resolveHomeWidgetState(snapshot, instant);
      final key = jsonEncode([
        {...payload}..remove('generatedAtMs'),
        for (final lesson in state.today?.lessons ?? const <HomeWidgetLesson>[])
          lesson.endMinute <= state.minute
              ? 2
              : lesson.startMinute <= state.minute
              ? 1
              : 0,
      ]);
      if (!force && key == _sent) return true;
      try {
        await bridge.syncSnapshot(jsonEncode(payload));
        _sent = key;
        return true;
      } on Exception {
        return false;
      }
    });
    _pending = task.then<void>((_) {});
    return task;
  }

  Future<bool> requestPinWidget(CampusHomeWidgetKind kind) async {
    if (!isSupported || _disposed) return false;
    await sync();
    if (_disposed) return false;
    try {
      return await bridge.requestPinWidget(kind);
    } on Exception {
      return false;
    }
  }

  Future<void> _consume() async {
    try {
      final action = await bridge.consumeLaunchAction();
      if (action != null) _handleLaunchAction(action);
    } on Exception {
      // Unsupported host or an engine being torn down.
    }
  }

  void _handleLaunchAction(CampusWidgetLaunchAction action) {
    if (!_disposed) onLaunchAction(action);
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    session.removeListener(_onChanged);
    if (bridge.isSupported) bridge.setLaunchActionHandler(null);
    super.dispose();
  }
}
