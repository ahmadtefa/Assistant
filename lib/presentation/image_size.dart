import 'dart:io';
import 'dart:typed_data';

/// A picture's own size in pixels.
typedef PictureSize = ({int width, int height});

/// Reads the size of a picture from the first bytes of the file.
///
/// Only the header is looked at, so a phone picture costs a few kilobytes
/// instead of a full decode. The formats are the ones the screen takes: jpg,
/// png, webp, bmp, and gif. Null when the bytes are not one of those, or when
/// the header does not reach far enough to say.
PictureSize? imageSizeFromHeader(List<int> bytes) {
  final PictureSize? png = _png(bytes);
  if (png != null) return png;
  final PictureSize? jpeg = _jpeg(bytes);
  if (jpeg != null) return jpeg;
  final PictureSize? bmp = _bmp(bytes);
  if (bmp != null) return bmp;
  final PictureSize? webp = _webp(bytes);
  if (webp != null) return webp;
  return _gif(bytes);
}

/// The size of a picture on this machine, read from the file itself.
///
/// The first slice of the file is enough for most pictures; a jpeg with a big
/// thumbnail in front of it needs more, and only then is the rest read.
Future<PictureSize?> imageSizeOfFile(String path) async {
  RandomAccessFile? f;
  try {
    f = await File(path).open();
    final int length = await f.length();
    int want = length < 64 * 1024 ? length : 64 * 1024;
    Uint8List head = await f.read(want);
    PictureSize? size = imageSizeFromHeader(head);
    if (size != null) return size;
    // A jpeg keeps its frame header after the thumbnails; the whole file is
    // read only when the header was not in the first slice.
    if (head.length >= 2 && head[0] == 0xFF && head[1] == 0xD8) {
      want = length < 4 * 1024 * 1024 ? length : 4 * 1024 * 1024;
      head = await f.read(want);
      size = imageSizeFromHeader(head);
    }
    return size;
  } catch (_) {
    return null;
  } finally {
    try {
      await f?.close();
    } catch (_) {}
  }
}

int _u16(List<int> b, int at) => (b[at] & 0xFF) | ((b[at + 1] & 0xFF) << 8);

int _u32(List<int> b, int at) =>
    (b[at] & 0xFF) |
    ((b[at + 1] & 0xFF) << 8) |
    ((b[at + 2] & 0xFF) << 16) |
    ((b[at + 3] & 0xFF) << 24);

int _be16(List<int> b, int at) => ((b[at] & 0xFF) << 8) | (b[at + 1] & 0xFF);

int _be32(List<int> b, int at) =>
    ((b[at] & 0xFF) << 24) |
    ((b[at + 1] & 0xFF) << 16) |
    ((b[at + 2] & 0xFF) << 8) |
    (b[at + 3] & 0xFF);

int _u24(List<int> b, int at) =>
    (b[at] & 0xFF) | ((b[at + 1] & 0xFF) << 8) | ((b[at + 2] & 0xFF) << 16);

bool _starts(List<int> b, List<int> want) {
  if (b.length < want.length) return false;
  for (int i = 0; i < want.length; i++) {
    if ((b[i] & 0xFF) != want[i]) return false;
  }
  return true;
}

bool _text(List<int> b, int at, String want) {
  if (b.length < at + want.length) return false;
  for (int i = 0; i < want.length; i++) {
    if (b[at + i] != want.codeUnitAt(i)) return false;
  }
  return true;
}

PictureSize? _png(List<int> b) {
  const List<int> signature = <int>[137, 80, 78, 71, 13, 10, 26, 10];
  if (!_starts(b, signature)) return null;
  if (b.length < 24 || !_text(b, 12, 'IHDR')) return null;
  // Png keeps its numbers big endian.
  final int w = _be32(b, 16);
  final int h = _be32(b, 20);
  if (w <= 0 || h <= 0) return null;
  return (width: w, height: h);
}

/// The start-of-frame markers, where a jpeg keeps its size. The others are
/// arithmetic-coded or lossless variants, and the size sits in the same place.
const Set<int> _jpegFrameMarkers = <int>{
  0xC0, 0xC1, 0xC2, 0xC3, //
  0xC5, 0xC6, 0xC7,
  0xC9, 0xCA, 0xCB,
  0xCD, 0xCE, 0xCF,
};

PictureSize? _jpeg(List<int> b) {
  if (b.length < 4 || b[0] != 0xFF || b[1] != 0xD8) return null;
  int i = 2;
  while (i + 3 < b.length) {
    if (b[i] != 0xFF) {
      i++;
      continue;
    }
    int marker = b[i + 1] & 0xFF;
    // Fill bytes before a marker are allowed.
    while (marker == 0xFF && i + 2 < b.length) {
      i++;
      marker = b[i + 1] & 0xFF;
    }
    i += 2;
    // Standalone markers carry no length.
    if (marker == 0xD8 ||
        marker == 0x01 ||
        (marker >= 0xD0 && marker <= 0xD7)) {
      continue;
    }
    if (i + 1 >= b.length) return null;
    final int length = _be16(b, i);
    if (length < 2) return null;
    if (_jpegFrameMarkers.contains(marker)) {
      if (i + 7 >= b.length) return null;
      final int h = _be16(b, i + 3);
      final int w = _be16(b, i + 5);
      if (w <= 0 || h <= 0) return null;
      return (width: w, height: h);
    }
    i += length;
  }
  return null;
}

PictureSize? _bmp(List<int> b) {
  if (b.length < 26 || b[0] != 0x42 || b[1] != 0x4D) return null;
  final int headerSize = _u32(b, 14);
  if (headerSize < 12) return null;
  final int w = _u32(b, 18);
  final int h = _u32(b, 22).abs();
  if (w <= 0 || h <= 0) return null;
  return (width: w, height: h);
}

PictureSize? _webp(List<int> b) {
  if (b.length < 30 || !_text(b, 0, 'RIFF') || !_text(b, 8, 'WEBP'))
    return null;
  if (_text(b, 12, 'VP8X')) {
    final int w = _u24(b, 24) + 1;
    final int h = _u24(b, 27) + 1;
    return (width: w, height: h);
  }
  if (_text(b, 12, 'VP8 ')) {
    // The lossy frame header starts with the code 9D 01 2A at 20.
    if (b.length < 30 || b[23] != 0x9D || b[24] != 0x01 || b[25] != 0x2A) {
      return null;
    }
    final int w = _u16(b, 26) & 0x3FFF;
    final int h = _u16(b, 28) & 0x3FFF;
    if (w <= 0 || h <= 0) return null;
    return (width: w, height: h);
  }
  if (_text(b, 12, 'VP8L')) {
    if (b.length < 25 || b[20] != 0x2F) return null;
    final int bits = _u32(b, 21);
    final int w = (bits & 0x3FFF) + 1;
    final int h = ((bits >> 14) & 0x3FFF) + 1;
    if (w <= 0 || h <= 0) return null;
    return (width: w, height: h);
  }
  return null;
}

PictureSize? _gif(List<int> b) {
  if (b.length < 10 || !_text(b, 0, 'GIF8')) return null;
  final int w = _u16(b, 6);
  final int h = _u16(b, 8);
  if (w <= 0 || h <= 0) return null;
  return (width: w, height: h);
}
