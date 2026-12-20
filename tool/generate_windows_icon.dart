import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Generates a multi-resolution Windows .ico from the single brand asset.
///
/// flutter_launcher_icons writes a single-frame .ico, which makes Explorer,
/// shortcuts and the taskbar scale or fall back to stale cached icons. This
/// tool embeds every shell size (16-128 as 32-bit DIBs, 256 as PNG) so Windows
/// shell surfaces pick a native frame.
const List<int> _dibSizes = [16, 20, 24, 32, 40, 48, 64, 128];
const int _pngSize = 256;

void main() {
  final sourceFile = File('assets/logo_light.png');
  final source = img.decodePng(sourceFile.readAsBytesSync());
  if (source == null) {
    stderr.writeln('Could not decode ${sourceFile.path}');
    exit(1);
  }

  final frames = <_IcoFrame>[];
  for (final size in _dibSizes) {
    frames.add(_IcoFrame(size, _encodeDib(_resize(source, size))));
  }
  frames.add(_IcoFrame(_pngSize, img.encodePng(_resize(source, _pngSize))));

  final out = BytesBuilder();
  void u16(int value) => out.add([value & 0xFF, (value >> 8) & 0xFF]);
  void u32(int value) => out.add([
        value & 0xFF,
        (value >> 8) & 0xFF,
        (value >> 16) & 0xFF,
        (value >> 24) & 0xFF,
      ]);

  u16(0); // reserved
  u16(1); // icon type
  u16(frames.length);
  var offset = 6 + frames.length * 16;
  for (final frame in frames) {
    out.addByte(frame.size == 256 ? 0 : frame.size);
    out.addByte(frame.size == 256 ? 0 : frame.size);
    out.addByte(0); // colour count
    out.addByte(0); // reserved
    u16(1); // planes
    u16(32); // bits per pixel
    u32(frame.data.length);
    u32(offset);
    offset += frame.data.length;
  }
  for (final frame in frames) {
    out.add(frame.data);
  }

  final output = File('windows/runner/resources/app_icon.ico');
  output.writeAsBytesSync(out.takeBytes());
  stdout.writeln(
    'Wrote ${output.path}: ${frames.length} frames '
    '(${_dibSizes.join(', ')}, $_pngSize), ${output.lengthSync()} bytes',
  );
}

img.Image _resize(img.Image source, int size) => img.copyResize(
      source,
      width: size,
      height: size,
      interpolation: img.Interpolation.cubic,
    );

Uint8List _encodeDib(img.Image image) {
  final size = image.width;
  final xor = BytesBuilder();
  for (var y = size - 1; y >= 0; y--) {
    for (var x = 0; x < size; x++) {
      final pixel = image.getPixel(x, y);
      xor.addByte(pixel.b.toInt());
      xor.addByte(pixel.g.toInt());
      xor.addByte(pixel.r.toInt());
      xor.addByte(pixel.a.toInt());
    }
  }

  final maskRowBytes = ((size + 31) ~/ 32) * 4;
  final andMask = Uint8List(maskRowBytes * size);
  for (var y = 0; y < size; y++) {
    final row = (size - 1 - y) * maskRowBytes;
    for (var x = 0; x < size; x++) {
      if (image.getPixel(x, y).a < 128) {
        andMask[row + (x >> 3)] |= 0x80 >> (x & 7);
      }
    }
  }

  final header = ByteData(40);
  header.setUint32(0, 40, Endian.little); // BITMAPINFOHEADER size
  header.setInt32(4, size, Endian.little);
  header.setInt32(8, size * 2, Endian.little); // XOR + AND masks
  header.setUint16(12, 1, Endian.little); // planes
  header.setUint16(14, 32, Endian.little); // bit depth
  header.setUint32(16, 0, Endian.little); // BI_RGB
  header.setUint32(
    20,
    size * size * 4 + andMask.length,
    Endian.little,
  );

  final out = BytesBuilder();
  out.add(header.buffer.asUint8List());
  out.add(xor.takeBytes());
  out.add(andMask);
  return out.takeBytes();
}

class _IcoFrame {
  _IcoFrame(this.size, this.data);

  final int size;
  final Uint8List data;
}
