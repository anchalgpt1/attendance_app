import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:attendance_app/photo.dart';

void main() {
  test('downscales 2000x1000 PNG to 480x240 JPEG', () async {
    final src = img.Image(width: 2000, height: 1000);
    img.fill(src, color: img.ColorRgb8(10, 120, 200));
    final out = await preparePhoto(Uint8List.fromList(img.encodePng(src)));
    final dec = img.decodeJpg(out)!;
    expect([dec.width, dec.height], [480, 240]);
  });

  test('never upscales', () async {
    final src = img.Image(width: 300, height: 200);
    final out = await preparePhoto(Uint8List.fromList(img.encodeJpg(src)));
    final dec = img.decodeJpg(out)!;
    expect([dec.width, dec.height], [300, 200]);
  });

  test('bakes EXIF orientation 6', () async {
    final src = img.Image(width: 1000, height: 500);
    src.exif.imageIfd.orientation = 6;
    final raw = Uint8List.fromList(img.encodeJpg(src));
    // The package writes the tag (big-endian: tag 0x0112, SHORT, count 1, 6).
    const tag = [0x01, 0x12, 0x00, 0x03, 0x00, 0x00, 0x00, 0x01, 0x00, 0x06];
    var found = false;
    for (var i = 0; i + tag.length <= raw.length && !found; i++) {
      found = [for (var j = 0; j < tag.length; j++) raw[i + j] == tag[j]]
          .every((x) => x);
    }
    expect(found, isTrue, reason: 'test JPEG must carry EXIF orientation 6');
    final out = await preparePhoto(raw);
    final dec = img.decodeJpg(out)!;
    expect([dec.width, dec.height], [240, 480]);
  });

  test('noise image output is under 120 KB', () async {
    final rnd = Random(1);
    final src = img.Image(width: 2000, height: 1000);
    for (final p in src) {
      p.setRgb(rnd.nextInt(256), rnd.nextInt(256), rnd.nextInt(256));
    }
    final out = await preparePhoto(Uint8List.fromList(img.encodePng(src)));
    expect(out.length, lessThan(120 * 1024));
  });
}
