import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'app_settings.dart';
import 'open_source_meta.dart';

class AppRuntimeInfo {
  const AppRuntimeInfo({
    required this.version,
    required this.buildNumber,
    required this.packageName,
    required this.platform,
  });

  final String version;
  final String buildNumber;
  final String packageName;
  final String platform;

  String get versionLabel => '$version（构建 $buildNumber）';
}

abstract interface class AppInfo {
  Future<AppRuntimeInfo> read();
}

class SystemAppInfo implements AppInfo {
  const SystemAppInfo();

  @override
  Future<AppRuntimeInfo> read() async {
    final info = await PackageInfo.fromPlatform();
    final platform = kIsWeb
        ? 'Web'
        : switch (defaultTargetPlatform) {
            TargetPlatform.android => 'Android',
            TargetPlatform.iOS => 'iOS',
            TargetPlatform.macOS => 'macOS',
            TargetPlatform.windows => 'Windows',
            TargetPlatform.linux => 'Linux',
            TargetPlatform.fuchsia => 'Fuchsia',
          };
    return AppRuntimeInfo(
      version: info.version,
      buildNumber: info.buildNumber,
      packageName: info.packageName,
      platform: platform,
    );
  }
}

// Only runtime metadata and the selected display mode and count reach this formatter.
String formatDiagnostics(
  AppRuntimeInfo info, {
  required AppThemeMode themeMode,
  required int courseCount,
}) => [
  OpenSourceMeta.appDisplayName,
  '版本：${info.version}',
  '构建号：${info.buildNumber}',
  '包名：${info.packageName}',
  '平台：${info.platform}',
  '主题模式：${themeMode.label}',
  '课程条数：$courseCount',
].join('\n');
