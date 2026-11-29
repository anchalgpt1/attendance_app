import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:attendance_app/repository.dart';

/// Pumps [home] in a MaterialApp backed by a fresh fake Firestore.
Future<FakeFirebaseFirestore> pumpApp(WidgetTester t, Widget home) async {
  final fake = FakeFirebaseFirestore();
  Repository.instance = Repository(fake);
  await t.pumpWidget(MaterialApp(home: home));
  await t.pump();
  return fake;
}
