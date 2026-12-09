import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/tv/tv_controller.dart';
import 'package:kayan_assistant/tv/tv_screen.dart';

import 'fake_screen.dart';

/// Letting the screen go.
///
/// The token the screen gave is a key this program keeps. A screen that was
/// reset, or a stick that was swapped, answers with a new code and the old key
/// is worth nothing: the program has to be able to drop it and pair again.
void main() {
  late FakeScreen screen;
  late TvController tv;

  setUp(() async {
    screen = FakeScreen();
    await screen.start();
    tv = TvController(clientName: 'أحمد', role: 'manager');
  });

  tearDown(() async {
    tv.dispose();
    await screen.stop();
  });

  test('letting the screen go drops the token and the link', () async {
    await tv.pair(
      TvScreen(
        id: 'screen-1',
        name: 'شاشة الريسبشن',
        ip: '127.0.0.1',
        port: screen.port,
      ),
      FakeScreen.pin,
    );
    expect(tv.isPaired, isTrue);

    await tv.unpair();
    expect(tv.isPaired, isFalse);
    expect(tv.connected, isFalse);
  });

  test('after letting it go the bell says the screen is not paired', () async {
    await tv.pair(
      TvScreen(
        id: 'screen-1',
        name: 'شاشة الريسبشن',
        ip: '127.0.0.1',
        port: screen.port,
      ),
      FakeScreen.pin,
    );
    await tv.unpair();
    await tv.ring(from: 'أحمد');
    expect(tv.problem, contains('مش مقترنة'));
  });

  test('a new code pairs the screen again', () async {
    final TvScreen target = TvScreen(
      id: 'screen-1',
      name: 'شاشة الريسبشن',
      ip: '127.0.0.1',
      port: screen.port,
    );
    await tv.pair(target, FakeScreen.pin);
    await tv.unpair();
    await tv.pair(target, FakeScreen.pin);
    expect(tv.isPaired, isTrue);
  });
}
