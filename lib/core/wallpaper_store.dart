import 'dart:io';
import 'dart:typed_data' show BytesBuilder;
import 'dart:ui' show ImageDescriptor, ImmutableBuffer;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

abstract class WallpaperStore extends ChangeNotifier {
  Future<String?> pick();
  Future<ImageProvider?> load(String? path);
  Future<void> clear();
}

class DeviceWallpaperStore extends WallpaperStore {
  DeviceWallpaperStore({
    Future<Directory> Function()? supportDirectory,
    Future<Uint8List?> Function()? imagePicker,
  }) : _supportDirectory = supportDirectory ?? getApplicationSupportDirectory,
       _imagePicker = imagePicker ?? _pickImage;

  static const maxImageBytes = 15 * 1024 * 1024;
  static const _extensions = ['png', 'jpg', 'webp'];
  static const _deviceChannel = MethodChannel(
    'com.linqi.campus_hub/device_store',
  );
  final Future<Directory> Function() _supportDirectory;
  final Future<Uint8List?> Function() _imagePicker;

  static Future<Uint8List?> _pickImage() async {
    final image = await FilePicker.pickFile(type: FileType.image);
    if (image == null) return null;
    if ((image.lengthSync() ?? 0) > maxImageBytes) {
      throw const FormatException('壁纸大小不能超过 15 MiB');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in image.readAsByteStream()) {
      if (bytes.length + chunk.length > maxImageBytes) {
        throw const FormatException('壁纸大小不能超过 15 MiB');
      }
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  }

  Future<Directory> _directory() async {
    final support = await _supportDirectory();
    return Directory('${support.path}${Platform.pathSeparator}appearance');
  }

  File _file(Directory directory, String extension) =>
      File('${directory.path}${Platform.pathSeparator}wallpaper.$extension');

  ResizeImage _provider(File file) => ResizeImage(
    FileImage(file),
    width: 1440,
    height: 2560,
    policy: ResizeImagePolicy.fit,
  );

  @override
  Future<String?> pick() async {
    final bytes = await _imagePicker();
    if (bytes == null) return null;
    if (bytes.length > maxImageBytes) {
      throw const FormatException('壁纸大小不能超过 15 MiB');
    }
    final extension = _imageExtension(bytes);
    final buffer = await ImmutableBuffer.fromUint8List(bytes);
    try {
      final descriptor = await ImageDescriptor.encoded(buffer);
      descriptor.dispose();
    } on Exception {
      throw const FormatException('所选图片无法读取，请换一张图片');
    } finally {
      buffer.dispose();
    }
    final directory = await _directory();
    await directory.create(recursive: true);
    if (Platform.isIOS) {
      await _deviceChannel.invokeMethod<void>(
        'excludeFromBackup',
        directory.path,
      );
    }
    final file = _file(directory, extension);
    final temporary = File('${file.path}.tmp');
    try {
      await temporary.writeAsBytes(bytes, flush: true);
      await temporary.rename(file.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
    await _evict(file);
    await _removeOtherFiles(directory, keep: extension);
    notifyListeners();
    return file.path;
  }

  @override
  Future<ImageProvider?> load(String? path) async {
    if (path == null) return null;
    try {
      final directory = await _directory();
      for (final extension in _extensions) {
        final file = _file(directory, extension);
        if (file.path == path && await file.exists()) return _provider(file);
      }
    } on Exception {
      // A moved or missing app directory falls back to the base color.
    }
    return null;
  }

  @override
  Future<void> clear() async {
    await _removeOtherFiles(await _directory());
    notifyListeners();
  }

  Future<void> _evict(File file) async {
    await FileImage(file).evict();
    await _provider(file).evict();
  }

  Future<void> _removeOtherFiles(Directory directory, {String? keep}) async {
    for (final extension in _extensions) {
      final file = _file(directory, extension);
      if (extension != keep && await file.exists()) {
        await file.delete();
        await _evict(file);
      }
      final temporary = File('${file.path}.tmp');
      if (await temporary.exists()) await temporary.delete();
    }
  }
}

String _imageExtension(Uint8List bytes) {
  bool matches(int offset, List<int> magic) =>
      bytes.length >= offset + magic.length &&
      magic.indexed.every((entry) => bytes[offset + entry.$1] == entry.$2);

  if (matches(0, const [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])) {
    return 'png';
  }
  if (matches(0, const [0xff, 0xd8, 0xff])) return 'jpg';
  if (matches(0, const [0x52, 0x49, 0x46, 0x46]) &&
      matches(8, const [0x57, 0x45, 0x42, 0x50])) {
    return 'webp';
  }
  throw const FormatException('请选择 PNG、JPEG 或 WebP 图片');
}
