import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_timezone/flutter_timezone.dart';

abstract interface class DeviceServices {
  Future<String> localZone();
  Future<Uint8List?> pickBackup();
  Future<bool> saveBackup(Uint8List bytes);
}

class MobileDeviceServices implements DeviceServices {
  const MobileDeviceServices();

  @override
  Future<String> localZone() async =>
      (await FlutterTimezone.getLocalTimezone()).identifier;

  @override
  Future<Uint8List?> pickBackup() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['json'],
      dialogTitle: '选择日记备份',
    );
    return file == null ? null : await file.readAsBytes();
  }

  @override
  Future<bool> saveBackup(Uint8List bytes) async {
    final date = DateTime.now().toIso8601String().split('T').first;
    final destination = await FilePicker.saveFile(
      fileName: '定投日记-$date.json',
      bytes: bytes,
      mimeType: 'application/json',
      dialogTitle: '保存日记备份',
    );
    return destination != null;
  }
}
