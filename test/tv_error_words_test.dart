import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/tv/tv_client.dart';

void main() {
  test('الشاشة اللي بتبعت سبب وإصلاح بيظهر كلامها هي', () {
    final TvError error = TvError(
      400,
      jsonEncode(<String, String>{
        'error': 'عدد الأجزاء لازم يكون من 1 لـ6',
        'fix': 'شيل جزء أو ضيف لحد 6 أجزاء',
      }),
    );
    expect(error.message, contains('عدد الأجزاء لازم يكون من 1 لـ6'));
    expect(error.message, contains('شيل جزء أو ضيف لحد 6 أجزاء'));
  });

  test('سبب من غير إصلاح بيتعرض لوحده', () {
    final TvError error = TvError(
      409,
      jsonEncode(<String, String>{
        'error': 'النسخة دي أقدم من اللي على الشاشة',
      }),
    );
    expect(error.message, 'النسخة دي أقدم من اللي على الشاشة');
  });

  test('رد مش JSON بيرجع للسطر العام', () {
    final TvError error = TvError(500, '<html>error</html>', about: 'الجدول');
    expect(error.message, contains('500'));
    expect(error.message, isNot(contains('html')));
  });

  test('السطر المكتوب للطلب الواحد بيفضل هو الأول', () {
    final TvError error = TvError(
      400,
      jsonEncode(<String, String>{'error': 'حاجة من الشاشة'}),
      custom: 'الملف أكبر من مساحة الشاشة',
    );
    expect(error.message, 'الملف أكبر من مساحة الشاشة');
  });
}
