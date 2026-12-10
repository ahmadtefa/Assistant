import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/app/picture_convert.dart';
import 'package:kayan_assistant/presentation/playlist.dart';

void main() {
  test('every picture is taken; the ones a screen cannot draw become JPEG', () {
    // As they are.
    for (final String f in <String>['a.jpg', 'a.JPEG', 'a.png']) {
      expect(PictureConvert.needsCopy(f), isFalse, reason: f);
    }
    // Turned into a JPEG copy.
    for (final String f in <String>[
      'a.heic',
      'a.heif',
      'a.webp',
      'a.bmp',
      'a.tif',
      'a.tiff',
      'a.gif',
      'a.avif',
    ]) {
      expect(PictureConvert.needsCopy(f), isTrue, reason: f);
      expect(kindOf(f), MediaKind.image, reason: '$f is a picture');
    }
  });

  test('the picker offers every picture format', () {
    for (final String ext in <String>[
      'jpg',
      'jpeg',
      'png',
      'webp',
      'bmp',
      'gif',
      'tif',
      'tiff',
      'avif',
      'heic',
      'heif',
    ]) {
      expect(imageExtensions, contains(ext), reason: ext);
    }
  });
}
