import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/tv/tv_controller.dart';
import 'package:kayan_assistant/tv/tv_discovery.dart';

import 'fake_screen.dart';

void main() {
  test('the watch sees a screen that answers, and records the time', () async {
    final FakeScreen screen = FakeScreen();
    await screen.start();
    final TvController tv = TvController(
      discovery: TvDiscovery(
        port: screen.udpPort,
        listenPort: 0,
        interval: const Duration(seconds: 30),
      ),
    );
    await tv.restorePairing(
      savedId: '127.0.0.1:${screen.port}',
      token: FakeScreen.token,
      savedName: 'شاشة الريسبشن',
    );
    final bool up = await tv.checkReachable();
    expect(up, isTrue);
    expect(tv.problem, isNull);
    expect(tv.lastOkAt, isNotNull);
    tv.dispose();
    await screen.stop();
  });

  test('the watch sees a screen that stopped answering', () async {
    final FakeScreen screen = FakeScreen();
    await screen.start();
    final TvController tv = TvController(
      discovery: TvDiscovery(
        port: screen.udpPort,
        listenPort: 0,
        interval: const Duration(seconds: 30),
      ),
    );
    await tv.restorePairing(
      savedId: '127.0.0.1:${screen.port}',
      token: FakeScreen.token,
      savedName: 'شاشة الريسبشن',
    );
    expect(await tv.checkReachable(), isTrue);
    final DateTime? last = tv.lastOkAt;
    await screen.stop();
    // One miss is a quiet socket on an office network, not a lost screen.
    expect(await tv.checkReachable(), isFalse);
    expect(tv.problem, isNull);
    await tv.checkReachable();
    expect(tv.problem, isNull);
    // Three misses in a row is a screen that is gone.
    await tv.checkReachable();
    expect(tv.problem, isNotNull);
    // The old time stays: it is what says since when the screen is out.
    expect(tv.lastOkAt, last);
    tv.dispose();
  });

  test('a program that is not paired asks nothing', () async {
    final TvController tv = TvController(
      discovery: TvDiscovery(
        port: 47801,
        listenPort: 0,
        interval: const Duration(seconds: 30),
      ),
    );
    expect(await tv.checkReachable(), isFalse);
    tv.dispose();
  });
}
