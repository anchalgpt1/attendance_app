import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

const xlsxMime =
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

/// Saves or shares a generated Excel file. Swappable in tests.
abstract class ExcelSaver {
  static ExcelSaver instance = PlatformExcelSaver();

  /// Saving straight to Downloads is only wired up on Android.
  bool get canSaveToDownloads;

  /// Saves into the phone's Downloads folder; returns the saved file name.
  Future<String> saveToDownloads(String fileName, Uint8List bytes);

  /// Opens the system share sheet. [origin] anchors the iPad popover.
  Future<void> share(String fileName, Uint8List bytes, {Rect? origin});
}

class PlatformExcelSaver implements ExcelSaver {
  static const _channel = MethodChannel('attendance/downloads');

  @override
  bool get canSaveToDownloads => Platform.isAndroid;

  @override
  Future<String> saveToDownloads(String fileName, Uint8List bytes) async {
    final saved = await _channel.invokeMethod<String>('saveToDownloads', {
      'name': fileName,
      'bytes': bytes,
      'mime': xlsxMime,
    });
    return saved ?? fileName;
  }

  @override
  Future<void> share(String fileName, Uint8List bytes, {Rect? origin}) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$fileName');
    await file.writeAsBytes(bytes, flush: true);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: xlsxMime)],
        sharePositionOrigin: origin,
      ),
    );
  }
}
