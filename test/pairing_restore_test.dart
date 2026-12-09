import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/tv/tv_controller.dart';
import 'package:kayan_assistant/tv/tv_discovery.dart';
import 'package:kayan_assistant/tv/tv_screen.dart';

import 'fake_screen.dart';

void main() {
  group('a saved screen is the same screen', () {
    final TvScreen announced = TvScreen(
      id: 'screen-1',
      name: 'شاشة الريسبشن',
      ip: '192.168.1.20',
      port: 47800,
    );

    test('by the id it announces', () {
      expect(sameScreen(announced, 'screen-1'), isTrue);
    });

    test('by the address it was typed at', () {
      expect(sameScreen(announced, '192.168.1.20:47800'), isTrue);
      expect(sameScreen(announced, '192.168.1.20'), isTrue);
    });

    test('and not by another address', () {
      expect(sameScreen(announced, '192.168.1.21:47800'), isFalse);
      expect(sameScreen(announced, '192.168.1.20:47900'), isFalse);
      expect(sameScreen(announced, ''), isFalse);
    });
  });

  test(
    'a pairing made by typing the address comes back after a restart',
    () async {
      final FakeScreen screen = FakeScreen();
      await screen.start();
      final TvController tv = TvController(
        discovery: TvDiscovery(
          port: screen.udpPort,
          listenPort: 0,
          interval: const Duration(seconds: 30),
        ),
      );
      // The address is what the program kept, because the pairing was made by
      // typing it: the search never named this screen.
      final String savedId = '127.0.0.1:${screen.port}';
      final bool restored = await tv.restorePairing(
        savedId: savedId,
        token: FakeScreen.token,
        savedName: 'شاشة الريسبشن',
      );
      expect(restored, isTrue);
      expect(tv.isPaired, isTrue);
      expect(tv.screen?.ip, '127.0.0.1');
      expect(tv.screen?.port, screen.port);
      tv.dispose();
      await screen.stop();
    },
  );

  test('a screen that is not there is tried once and does not throw', () async {
    final TvController tv = TvController(
      discovery: TvDiscovery(
        port: 47801,
        listenPort: 0,
        interval: const Duration(seconds: 30),
      ),
    );
    final bool first = await tv.restorePairing(
      savedId: '127.0.0.1:1',
      token: 'tok-1',
    );
    expect(first, isFalse);
    // Asking again on every packet from the network would be noise.
    final bool second = await tv.restorePairing(
      savedId: '127.0.0.1:1',
      token: 'tok-1',
    );
    expect(second, isFalse);
    expect(tv.isPaired, isFalse);
    tv.dispose();
  });
}
