import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/presentation/playlist.dart';

void main() {
  test('the strip always carries a solid background colour', () {
    final Ticker t = Ticker();
    expect(t.toWire()['tickerBackgroundColor'], '#333333');
    t.background = 0xFF0000FF;
    expect(t.toWire()['tickerBackgroundColor'], '#0000FF');
    t.noBackground = true;
    expect(t.toWire()['tickerBackgroundColor'], '#333333');
  });
}
