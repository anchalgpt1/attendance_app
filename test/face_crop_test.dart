import 'dart:ui' show Rect;

import 'package:attendance_app/face/tflite_face_matcher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('faceCropSquare: centred box gets a 1.4x square around its centre', () {
    final sq = faceCropSquare(const Rect.fromLTWH(100, 100, 100, 100));
    expect(sq.side, 140);
    expect(sq.left, 80);
    expect(sq.top, 80);
  });

  test('faceCropSquare: box near an edge extends past it, not clamped', () {
    final sq = faceCropSquare(const Rect.fromLTWH(5, 10, 100, 100));
    expect(sq.side, 140);
    expect(sq.left, -15);
    expect(sq.top, -10);
  });

  test('faceCropSquare: tall box takes its side from the height', () {
    final sq = faceCropSquare(const Rect.fromLTWH(100, 100, 60, 100));
    expect(sq.side, 140);
    // Centre (130, 150) stays the centre of the square.
    expect(sq.left, 60);
    expect(sq.top, 80);
  });

  test('modelId is versioned for the square crop', () {
    expect(TfliteFaceMatcher().modelId, 'mobilefacenet-v1-sq20');
  });

  test('l2NormaliseEmbedding normalises a usable vector', () {
    expect(l2NormaliseEmbedding([3, 4]), [0.6, 0.8]);
  });

  test('l2NormaliseEmbedding rejects zero and non-finite vectors', () {
    expect(() => l2NormaliseEmbedding([0, 0]), throwsStateError);
    expect(() => l2NormaliseEmbedding([double.nan, 1]), throwsStateError);
    expect(() => l2NormaliseEmbedding([double.infinity, 1]), throwsStateError);
  });
}
