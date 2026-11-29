import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

/// Source of worker photos. Camera only, never the gallery.
abstract class Camera {
  static Camera instance = ImagePickerCamera();

  /// Returns null when the user cancels.
  Future<Uint8List?> takePhoto();
}

class ImagePickerCamera implements Camera {
  @override
  Future<Uint8List?> takePhoto() async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.camera,
      preferredCameraDevice: CameraDevice.rear,
    );
    if (file == null) return null;
    return file.readAsBytes();
  }
}

const int _maxLongSide = 480;

/// Decodes, bakes EXIF orientation, downscales (long side <= 480, never
/// upscales) and re-encodes as JPEG quality 80, off the UI isolate.
Future<Uint8List> preparePhoto(Uint8List raw) => compute(_prepare, raw);

Uint8List _prepare(Uint8List raw) {
  final decoded = img.decodeImage(raw);
  if (decoded == null) throw const FormatException('Unreadable photo');
  var image = img.bakeOrientation(decoded);
  final long = image.width > image.height ? image.width : image.height;
  if (long > _maxLongSide) {
    final scale = _maxLongSide / long;
    image = img.copyResize(
      image,
      width: (image.width * scale).round(),
      height: (image.height * scale).round(),
      interpolation: img.Interpolation.average,
    );
  }
  return Uint8List.fromList(img.encodeJpg(image, quality: 80));
}
