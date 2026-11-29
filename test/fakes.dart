import 'dart:typed_data';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:attendance_app/face/face_matcher.dart';
import 'package:attendance_app/photo.dart';
import 'package:attendance_app/report/excel_saver.dart';
import 'package:attendance_app/repository.dart';

/// Pumps [home] in a MaterialApp backed by a fresh fake Firestore.
Future<FakeFirebaseFirestore> pumpApp(WidgetTester t, Widget home) async {
  final fake = FakeFirebaseFirestore();
  Repository.instance = Repository(fake);
  await t.pumpWidget(MaterialApp(home: home));
  await t.pump();
  return fake;
}

/// Returns queued photos in FIFO order (null = user cancelled).
class FakeCamera implements Camera {
  FakeCamera([List<Uint8List?>? queue]) : queue = queue ?? [];
  final List<Uint8List?> queue;
  int calls = 0;

  @override
  Future<Uint8List?> takePhoto() async {
    calls++;
    return queue.removeAt(0);
  }
}

/// Returns queued results in FIFO order.
class FakeFaceMatcher implements FaceMatcher {
  FakeFaceMatcher([List<FaceResult>? queue]) : queue = queue ?? [];
  final List<FaceResult> queue;
  int calls = 0;

  @override
  String modelId = 'fake-v1';

  @override
  Future<FaceResult> analyze(Uint8List preparedJpeg) async {
    calls++;
    return queue.removeAt(0);
  }
}

/// Records saves/shares instead of touching the platform.
class FakeExcelSaver implements ExcelSaver {
  @override
  bool canSaveToDownloads = true;
  Object? throwError;
  final saved = <(String, Uint8List)>[];
  final shared = <(String, Uint8List)>[];

  @override
  Future<String> saveToDownloads(String fileName, Uint8List bytes) async {
    if (throwError != null) throw throwError!;
    saved.add((fileName, bytes));
    return fileName;
  }

  @override
  Future<void> share(String fileName, Uint8List bytes, {Rect? origin}) async {
    if (throwError != null) throw throwError!;
    shared.add((fileName, bytes));
  }
}
