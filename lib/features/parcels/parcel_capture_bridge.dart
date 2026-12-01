import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../core/campus_session.dart';
import 'parcel_models.dart';
import 'parcel_parser.dart';

class ParcelNotification {
  const ParcelNotification({
    required this.id,
    required this.sourceLabel,
    required this.text,
    required this.receivedAt,
  });

  final String id;
  final String sourceLabel;
  final String text;
  final DateTime receivedAt;
}

abstract interface class ParcelCaptureBridge {
  bool get isNotificationCaptureSupported;
  Stream<void> get notificationsAvailable;
  Future<bool> isNotificationAccessEnabled();
  Future<bool> openNotificationAccessSettings();
  Future<void> setCaptureEnabled(bool enabled);
  Future<List<ParcelNotification>> drainPendingNotifications();
  Future<void> acknowledgeNotifications(List<String> ids);
}

class PlatformParcelCaptureBridge implements ParcelCaptureBridge {
  const PlatformParcelCaptureBridge();

  static const _channel = MethodChannel('com.linqi.campus_hub/parcel_capture');
  static final StreamController<void> _available =
      StreamController<void>.broadcast(
        onListen: () => _channel.setMethodCallHandler((call) async {
          if (call.method == 'notificationsAvailable') _available.add(null);
        }),
        onCancel: () => _channel.setMethodCallHandler(null),
      );

  @override
  bool get isNotificationCaptureSupported => !kIsWeb && Platform.isAndroid;

  @override
  Stream<void> get notificationsAvailable => isNotificationCaptureSupported
      ? _available.stream
      : const Stream<void>.empty();

  @override
  Future<bool> isNotificationAccessEnabled() async =>
      isNotificationCaptureSupported &&
      (await _channel.invokeMethod<bool>('isNotificationAccessEnabled') ??
          false);

  @override
  Future<bool> openNotificationAccessSettings() async =>
      isNotificationCaptureSupported &&
      (await _channel.invokeMethod<bool>('openNotificationAccessSettings') ??
          false);

  @override
  Future<void> setCaptureEnabled(bool enabled) async {
    if (isNotificationCaptureSupported) {
      await _channel.invokeMethod<void>('setCaptureEnabled', {
        'enabled': enabled,
      });
    }
  }

  @override
  Future<List<ParcelNotification>> drainPendingNotifications() async {
    if (!isNotificationCaptureSupported) return const [];
    final entries = await _channel.invokeListMethod<Map<Object?, Object?>>(
      'drainPendingNotifications',
    );
    return [
      for (final entry in entries ?? const [])
        if (entry case {
          'id': final String id,
          'sourceLabel': final String label,
          'text': final String text,
          'timestampMs': final int timestamp,
        })
          ParcelNotification(
            id: id,
            sourceLabel: label,
            text: text,
            receivedAt: DateTime.fromMillisecondsSinceEpoch(timestamp),
          ),
    ];
  }

  @override
  Future<void> acknowledgeNotifications(List<String> ids) async {
    if (isNotificationCaptureSupported && ids.isNotEmpty) {
      await _channel.invokeMethod<void>('acknowledgeNotifications', {
        'ids': ids,
      });
    }
  }
}

class ParcelCaptureController extends ChangeNotifier
    with WidgetsBindingObserver {
  ParcelCaptureController({
    required this.session,
    required this.bridge,
    required this.now,
  }) {
    if (!supported) return;
    WidgetsBinding.instance.addObserver(this);
    session.addListener(_settingsChanged);
    _subscription = bridge.notificationsAvailable.listen((_) => refresh());
    refresh();
  }

  final CampusSession session;
  final ParcelCaptureBridge bridge;
  final DateTime Function() now;
  StreamSubscription<void>? _subscription;
  bool? _hasAccess;
  bool? _appliedEnabled;
  bool _refreshing = false;
  bool _refreshAgain = false;
  bool _disposed = false;

  bool get supported => bridge.isNotificationCaptureSupported;
  bool? get hasAccess => _hasAccess;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
  }

  void _settingsChanged() {
    if (_appliedEnabled !=
        session.data.parcels.settings.notificationCaptureEnabled) {
      refresh();
    }
  }

  Future<void> refresh() async {
    if (!supported || _disposed) return;
    if (_refreshing) {
      _refreshAgain = true;
      return;
    }
    _refreshing = true;
    try {
      do {
        _refreshAgain = false;
        try {
          await _merge();
        } on Exception {
          // A later resume or native notification retries any unacknowledged batch.
        }
      } while (_refreshAgain && !_disposed);
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _merge() async {
    final enabled = session.data.parcels.settings.notificationCaptureEnabled;
    if (_appliedEnabled != enabled) {
      await bridge.setCaptureEnabled(enabled);
      _appliedEnabled = enabled;
    }
    final access = await bridge.isNotificationAccessEnabled();
    if (_disposed) return;
    if (access != _hasAccess) {
      _hasAccess = access;
      notifyListeners();
    }
    if (!enabled || !access) return;
    final pending = await bridge.drainPendingNotifications();
    if (_disposed || pending.isEmpty) return;
    await session.update((data) {
      final center = data.parcels;
      if (!center.settings.notificationCaptureEnabled) return data;
      final parsed = [
        for (final event in pending)
          ...const ParcelParser().parse(
            event.text,
            source: ParcelSource.notification,
            sourceLabel: event.sourceLabel,
            receivedAt: event.receivedAt,
            rules: center.settings.customRules,
          ),
      ];
      final updated = center.addParsed(parsed, now: now());
      return identical(center, updated)
          ? data
          : data.copyWith(parcels: updated);
    });
    // Leave the batch available on disk until the encrypted save has succeeded.
    await bridge.acknowledgeNotifications(
      pending.map((entry) => entry.id).toList(),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    if (supported) {
      WidgetsBinding.instance.removeObserver(this);
      session.removeListener(_settingsChanged);
      unawaited(_subscription?.cancel());
    }
    super.dispose();
  }
}
