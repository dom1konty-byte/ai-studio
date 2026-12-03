import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Уменьшенная копия картинки в RGBA (для вычисления акцента).
class RgbaImage {
  const RgbaImage(this.rgba, this.width, this.height);
  final Uint8List rgba;
  final int width;
  final int height;
}

typedef AccentDecoder = Future<RgbaImage?> Function(File file);

/// Читает файл и уменьшает до ширины ~32 px средствами Flutter (в фоне, без новых пакетов).
Future<RgbaImage?> decodeForAccent(File file) async {
  try {
    final bytes = await file.readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 32);
    try {
      final frame = await codec.getNextFrame();
      final img = frame.image;
      final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      final res = data == null ? null : RgbaImage(data.buffer.asUint8List(), img.width, img.height);
      img.dispose();
      return res;
    } finally {
      codec.dispose();
    }
  } catch (_) {
    return null;
  }
}
