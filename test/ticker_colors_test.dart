import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/app/color_picker.dart';
import 'package:kayan_assistant/presentation/playlist.dart';

void main() {
  test('كود اللون بيتقري بأشكاله', () {
    expect(parseHexColor('#1E3A5F'), 0xFF1E3A5F);
    expect(parseHexColor('1e3a5f'), 0xFF1E3A5F);
    expect(parseHexColor('#FF1E3A5F'), 0xFF1E3A5F);
    expect(parseHexColor('  1E3A5F '), 0xFF1E3A5F);
    expect(parseHexColor('أزرق'), isNull);
    expect(parseHexColor('12345'), isNull);
  });

  test('التباين بيتقاس صح', () {
    expect(contrastRatio(0xFFFFFFFF, 0xFF000000), greaterThan(20));
    expect(weakContrast(0xFFFFFFFF, 0xFFFFFFFF), isTrue);
    expect(weakContrast(0xFFFFFFFF, 0xFF000000), isFalse);
    expect(hexOf(0xFF1E3A5F), '#1E3A5F');
  });

  test('الألوان المستخدمة بتتحفظ وبتتشال منها المكرر', () {
    final Ticker t = Ticker();
    for (int i = 1; i <= 10; i++) {
      t.remember(0xFF000000 | i);
    }
    expect(t.recentColors.length, 8);
    expect(t.recentColors.first, 0xFF00000A);
    t.remember(0xFF00000A);
    expect(t.recentColors.where((int c) => c == 0xFF00000A).length, 1);
    final Ticker back = Ticker.fromJson(t.toJson());
    expect(back.recentColors, t.recentColors);
  });
}
