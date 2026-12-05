import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

import 'face_matcher.dart';

const String _modelAsset = 'assets/models/mobilefacenet.tflite';

/// On-device face matcher: ML Kit finds the face, MobileFaceNet embeds it.
///
/// Nothing native is loaded until the first [analyze] call; the detector and
/// interpreter are then created once and reused.
class TfliteFaceMatcher implements FaceMatcher {
  TfliteFaceMatcher();

  FaceDetector? _detector;
  Future<_Model>? _model;

  @override
  /// Bump the suffix whenever the crop or model changes: embeddings made
  /// differently are then reported as IncompatibleModel and the worker has
  /// to be re-registered (Register user, their code, Update).
  String get modelId => 'mobilefacenet-v1-sq20';

  @override
  Future<FaceResult> analyze(Uint8List preparedJpeg) async {
    final faces = await _detect(preparedJpeg);
    if (faces.isEmpty) return const NoFace();
    if (faces.length > 1) return const MultipleFaces();

    final model = await (_model ??= _loadModel());
    final input = await compute(
      _faceToInput,
      _CropRequest(
        jpeg: preparedJpeg,
        box: faces.single.boundingBox,
        batch: model.batch,
        height: model.height,
        width: model.width,
      ),
    );
    final output = Float32List(model.batch * model.embeddingLength);
    model.interpreter.run(input.buffer.asUint8List(), output.buffer);
    // Every batch slot holds the same face; use the first row.
    return FaceFound(
      l2NormaliseEmbedding(output.sublist(0, model.embeddingLength)),
    );
  }

  Future<List<Face>> _detect(Uint8List jpeg) async {
    final detector = _detector ??= FaceDetector(
      options: FaceDetectorOptions(performanceMode: FaceDetectorMode.accurate),
    );
    final dir = await Directory.systemTemp.createTemp('face_');
    try {
      final file = File('${dir.path}/probe.jpg');
      await file.writeAsBytes(jpeg, flush: true);
      return await detector.processImage(InputImage.fromFilePath(file.path));
    } finally {
      try {
        await dir.delete(recursive: true);
      } catch (_) {
        // Best effort: a leftover temp file must not hide the real result.
      }
    }
  }

  Future<_Model> _loadModel() async {
    try {
      final interpreter = await Interpreter.fromAsset(_modelAsset);
      final inShape = interpreter.getInputTensor(0).shape;
      final outShape = interpreter.getOutputTensor(0).shape;
      if (inShape.length != 4 || inShape[3] != 3 || outShape.length != 2) {
        interpreter.close();
        throw StateError(
          'Unexpected face model shapes: input $inShape, output $outShape',
        );
      }
      return _Model(
        interpreter: interpreter,
        batch: inShape[0],
        height: inShape[1],
        width: inShape[2],
        embeddingLength: outShape[1],
      );
    } catch (_) {
      _model = null; // allow a retry on the next call
      rethrow;
    }
  }

  /// Releases the native detector and interpreter.
  Future<void> close() async {
    final model = _model;
    _model = null;
    final detector = _detector;
    _detector = null;
    await detector?.close();
    if (model != null) (await model).interpreter.close();
  }
}

class _Model {
  _Model({
    required this.interpreter,
    required this.batch,
    required this.height,
    required this.width,
    required this.embeddingLength,
  });

  final Interpreter interpreter;
  final int batch;
  final int height;
  final int width;
  final int embeddingLength;
}

class _CropRequest {
  _CropRequest({
    required this.jpeg,
    required this.box,
    required this.batch,
    required this.height,
    required this.width,
  });

  final Uint8List jpeg;
  final Rect box;
  final int batch;
  final int height;
  final int width;
}

/// The square crop around a face box: centred on the box, side =
/// max(width, height) x 1.4 (a 20% margin each side). Not clamped to the
/// image; the caller pads anything outside the photo with black.
({int left, int top, int side}) faceCropSquare(Rect box) {
  final side = math.max(1, (math.max(box.width, box.height) * 1.4).round());
  final cx = box.left + box.width / 2;
  final cy = box.top + box.height / 2;
  return (
    left: (cx - side / 2).round(),
    top: (cy - side / 2).round(),
    side: side,
  );
}

/// Crops a square around the face box (see [faceCropSquare]), padding with
/// black outside the photo, resizes to the model input and normalises to
/// (v - 127.5) / 128, NHWC RGB. Head tilt is not corrected. The face is
/// repeated for every batch slot the model expects.
Float32List _faceToInput(_CropRequest r) {
  var image = img.decodeJpg(r.jpeg);
  if (image == null) throw const FormatException('Unreadable photo');
  if (image.numChannels != 3) image = image.convert(numChannels: 3);

  final sq = faceCropSquare(r.box);
  final x0 = math.max(0, sq.left);
  final y0 = math.max(0, sq.top);
  final x1 = math.min(image.width, sq.left + sq.side);
  final y1 = math.min(image.height, sq.top + sq.side);
  if (x1 <= x0 || y1 <= y0) throw StateError('Face box outside the photo');

  // New images are zero-filled, i.e. black.
  final square = img.Image(width: sq.side, height: sq.side, numChannels: 3);
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      square.setPixel(x - sq.left, y - sq.top, image.getPixel(x, y));
    }
  }
  final face = img.copyResize(
    square,
    width: r.width,
    height: r.height,
    interpolation: img.Interpolation.linear,
  );

  final perImage = r.height * r.width * 3;
  final input = Float32List(r.batch * perImage);
  var i = 0;
  for (var y = 0; y < r.height; y++) {
    for (var x = 0; x < r.width; x++) {
      final p = face.getPixel(x, y);
      input[i++] = (p.r - 127.5) / 128;
      input[i++] = (p.g - 127.5) / 128;
      input[i++] = (p.b - 127.5) / 128;
    }
  }
  for (var b = 1; b < r.batch; b++) {
    input.setRange(b * perImage, (b + 1) * perImage, input);
  }
  return input;
}

/// Unit-length copy of [v]; throws [StateError] for a zero or non-finite
/// vector so a broken embedding can never be stored or matched.
@visibleForTesting
List<double> l2NormaliseEmbedding(List<double> v) {
  var sum = 0.0;
  for (final x in v) {
    sum += x * x;
  }
  final norm = math.sqrt(sum);
  if (norm == 0 || !norm.isFinite) {
    throw StateError('Face model returned an unusable embedding');
  }
  final out = [for (final x in v) x / norm];
  if (out.any((x) => !x.isFinite)) {
    throw StateError('Face model returned an unusable embedding');
  }
  return out;
}
