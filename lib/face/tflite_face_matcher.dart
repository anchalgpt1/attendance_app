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
  String get modelId => 'mobilefacenet-v1';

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
    return FaceFound(_l2Normalise(output.sublist(0, model.embeddingLength)));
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
      await dir.delete(recursive: true);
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

/// Crops the face box (expanded 20% each side, clamped to the image), resizes
/// to the model input and normalises to (v - 127.5) / 128, NHWC RGB. The face
/// is repeated for every batch slot the model expects.
Float32List _faceToInput(_CropRequest r) {
  var image = img.decodeJpg(r.jpeg);
  if (image == null) throw const FormatException('Unreadable photo');
  if (image.numChannels != 3) image = image.convert(numChannels: 3);

  final box = r.box;
  final left = math.max(0, (box.left - box.width * 0.2).floor());
  final top = math.max(0, (box.top - box.height * 0.2).floor());
  final right = math.min(image.width, (box.right + box.width * 0.2).ceil());
  final bottom = math.min(image.height, (box.bottom + box.height * 0.2).ceil());
  if (right - left < 1 || bottom - top < 1) {
    throw StateError('Face box outside the photo');
  }

  final face = img.copyResize(
    img.copyCrop(
      image,
      x: left,
      y: top,
      width: right - left,
      height: bottom - top,
    ),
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

List<double> _l2Normalise(List<double> v) {
  var sum = 0.0;
  for (final x in v) {
    sum += x * x;
  }
  final norm = math.sqrt(sum);
  if (norm == 0) return List<double>.of(v);
  return [for (final x in v) x / norm];
}
