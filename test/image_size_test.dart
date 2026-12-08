import 'package:flutter_test/flutter_test.dart';

import 'package:kayan_assistant/presentation/image_size.dart';

List<int> png(int w, int h) => <int>[
      137, 80, 78, 71, 13, 10, 26, 10, // signature
      0, 0, 0, 13, 73, 72, 68, 82, // IHDR
      (w >> 24) & 0xFF, (w >> 16) & 0xFF, (w >> 8) & 0xFF, w & 0xFF,
      (h >> 24) & 0xFF, (h >> 16) & 0xFF, (h >> 8) & 0xFF, h & 0xFF,
      8, 2, 0, 0, 0, 0, 0, 0, 0,
    ];

List<int> jpeg(int w, int h) => <int>[
      0xFF, 0xD8, // start of image
      // A thumbnail in front of the frame header, the way a phone writes it.
      0xFF, 0xE1, 0x00, 0x08, 1, 2, 3, 4, 5, 6,
      0xFF, 0xC0, 0x00, 0x11, 0x08, // frame, length, precision
      (h >> 8) & 0xFF, h & 0xFF,
      (w >> 8) & 0xFF, w & 0xFF,
      3, 1, 0x22, 0, 2, 0x11, 1, 3, 0x11, 1,
    ];

List<int> bmp(int w, int h) => <int>[
      0x42, 0x4D, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
      40, 0, 0, 0,
      w & 0xFF, (w >> 8) & 0xFF, (w >> 16) & 0xFF, (w >> 24) & 0xFF,
      h & 0xFF, (h >> 8) & 0xFF, (h >> 16) & 0xFF, (h >> 24) & 0xFF,
    ];

List<int> webp(int w, int h) => <int>[
      82, 73, 70, 70, 0, 0, 0, 0, 87, 69, 66, 80, // RIFF, WEBP
      86, 80, 56, 88, // VP8X
      10, 0, 0, 0, 0, 0, 0, 0,
      (w - 1) & 0xFF, ((w - 1) >> 8) & 0xFF, ((w - 1) >> 16) & 0xFF,
      (h - 1) & 0xFF, ((h - 1) >> 8) & 0xFF, ((h - 1) >> 16) & 0xFF,
    ];

List<int> gif(int w, int h) => <int>[
      71, 73, 70, 56, 57, 97, // GIF89a
      w & 0xFF, (w >> 8) & 0xFF,
      h & 0xFF, (h >> 8) & 0xFF,
    ];

void main() {
  test('حجم صورة png من أول بايتات الملف', () {
    expect(imageSizeFromHeader(png(1920, 1080)), (width: 1920, height: 1080));
  });

  test('حجم صورة jpeg حتى لو فيه صورة مصغرة قدامها', () {
    expect(imageSizeFromHeader(jpeg(4000, 3000)), (width: 4000, height: 3000));
  });

  test('حجم صورة bmp', () {
    expect(imageSizeFromHeader(bmp(800, 600)), (width: 800, height: 600));
  });

  test('حجم صورة webp', () {
    expect(imageSizeFromHeader(webp(1024, 768)), (width: 1024, height: 768));
  });

  test('حجم صورة gif', () {
    expect(imageSizeFromHeader(gif(320, 240)), (width: 320, height: 240));
  });

  test('ملف مش صورة معروفة بيرجع null بدل تخمين', () {
    expect(imageSizeFromHeader(<int>[1, 2, 3, 4, 5]), isNull);
    expect(imageSizeFromHeader(<int>[]), isNull);
  });
}
