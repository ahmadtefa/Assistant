import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/tv/tv_controller.dart';
import 'package:kayan_assistant/tv/tv_screen.dart';

import 'fake_screen.dart';

/// A cut line is not a screen that is gone.
///
/// The router closes a socket that has been quiet, a laptop changes from cable
/// to Wi-Fi, the screen restarts. The program opens the line again on its own
/// and keeps the page calm: the red line only appears after three tries in a
/// row have failed.
void main() {
  Future<TvController> paired(FakeScreen screen) async {
    final TvController tv = TvController(reconnectSeconds: <int>[1, 1, 1]);
    await tv.pair(
      TvScreen(
        id: 'screen-1',
        name: 'شاشة الريسبشن',
        ip: '127.0.0.1',
        port: screen.port,
      ),
      FakeScreen.pin,
    );
    return tv;
  }

  test(
    'a screen that answers is connected and has nothing red on it',
    () async {
      final FakeScreen screen = FakeScreen();
      await screen.start();
      final TvController tv = await paired(screen);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(tv.connected, isTrue);
      expect(tv.problem, isNull);
      expect(tv.reconnecting, isFalse);
      tv.dispose();
      await screen.stop();
    },
  );

  test('a quiet line is not a lost screen', () async {
    final FakeScreen screen = FakeScreen();
    await screen.start();
    final TvController tv = await paired(screen);
    // Nothing is sent to the screen for a while: the line stays up.
    await Future<void>.delayed(const Duration(seconds: 3));
    expect(tv.connected, isTrue);
    expect(tv.problem, isNull);
    tv.dispose();
    await screen.stop();
  });

  test(
    'the first cut says reconnecting, not that the screen is gone',
    () async {
      final FakeScreen screen = FakeScreen();
      await screen.start();
      final TvController tv = await paired(screen);
      await screen.stop();
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(tv.connected, isFalse);
      expect(tv.reconnecting, isTrue);
      expect(
        tv.problem,
        isNull,
        reason: 'one cut must not put a red line on the page',
      );
      tv.dispose();
    },
  );

  test('the red line comes after three tries in a row', () async {
    final FakeScreen screen = FakeScreen();
    await screen.start();
    final TvController tv = await paired(screen);
    await screen.stop();
    await Future<void>.delayed(const Duration(seconds: 5));
    expect(tv.problem, isNotNull);
    expect(tv.problem, contains('ثلاث محاولات'));
    tv.dispose();
  });
}
