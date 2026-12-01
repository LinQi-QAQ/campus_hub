import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import '../features/schedule/schedule.dart';
import 'campus_data.dart';

abstract interface class CampusStore {
  Future<CampusData?> load();
  Future<void> save(CampusData data);
}

class DeviceStore implements CampusStore {
  static const _keyName = 'campus_hub_data_key_v1';
  static const _deviceChannel = MethodChannel(
    'com.linqi.campus_hub/device_store',
  );
  static const _secure = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
  );
  final _cipher = AesGcm.with256bits();

  Future<File> _file() async {
    final support = await getApplicationSupportDirectory();
    final directory = Directory(
      '${support.path}${Platform.pathSeparator}campus-hub',
    );
    await directory.create(recursive: true);
    if (Platform.isIOS) {
      await _deviceChannel.invokeMethod<void>(
        'excludeFromBackup',
        directory.path,
      );
    }
    return File('${directory.path}${Platform.pathSeparator}campus-hub.v1');
  }

  Future<SecretKey> _key({required bool create}) async {
    final existing = await _secure.read(key: _keyName);
    if (existing != null) return SecretKey(base64Decode(existing));
    if (!create) throw const FormatException('找不到本机数据的加密密钥');
    final key = await _cipher.newSecretKey();
    final encoded = base64Encode(await key.extractBytes());
    await _secure.write(key: _keyName, value: encoded);
    if (await _secure.read(key: _keyName) != encoded) {
      throw const FormatException('无法将密钥保存到系统安全存储');
    }
    return key;
  }

  @override
  Future<CampusData?> load() async {
    final file = await _file();
    if (!await file.exists()) return null;
    final envelope = objectValue(jsonDecode(await file.readAsString()));
    if (envelope['version'] != 1) {
      throw const FormatException('本机数据库版本不受支持');
    }
    final box = SecretBox(
      base64Decode(field<String>(envelope, 'ciphertext')),
      nonce: base64Decode(field<String>(envelope, 'nonce')),
      mac: Mac(base64Decode(field<String>(envelope, 'mac'))),
    );
    final bytes = await _cipher.decrypt(
      box,
      secretKey: await _key(create: false),
    );
    return CampusData.fromJson(jsonDecode(utf8.decode(bytes)));
  }

  @override
  Future<void> save(CampusData data) async {
    final file = await _file();
    final key = await _key(create: !await file.exists());
    final box = await _cipher.encrypt(
      utf8.encode(jsonEncode(data.toJson())),
      secretKey: key,
    );
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(
      jsonEncode({
        'version': 1,
        'ciphertext': base64Encode(box.cipherText),
        'nonce': base64Encode(box.nonce),
        'mac': base64Encode(box.mac.bytes),
      }),
      flush: true,
    );
    await temporary.rename(file.path);
  }
}
