import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/presentation/live_capture.dart';

void main() {
  test('the line carries what the system said', () {
    final String line = liveFailureLine(
      'Unable to getDisplayMedia: source not found!',
    );
    expect(line, contains('source not found!'));
    expect(line, startsWith('مش قادر أبدأ البث.'));
  });

  test('the line never blames a permission Windows does not have', () {
    for (final String reason in <String>[
      'source not found!',
      'CreateDesktopCapturer failed!',
      'Failed to create a GraphicsCaptureItem: 0x80070005',
    ]) {
      final String line = liveFailureLine(Exception(reason));
      expect(line, contains(reason.replaceFirst('Exception: ', '')));
      expect(line, isNot(contains('تسجيل الشاشة')));
      expect(line, isNot(contains('صلاحية')));
    }
  });

  test('an empty failure still says something useful', () {
    expect(liveFailureLine(''), contains('مفيش تفاصيل'));
  });
}
