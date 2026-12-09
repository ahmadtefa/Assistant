import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/tv/tv_controller.dart';
import 'package:kayan_assistant/tv/tv_discovery.dart';

import 'fake_screen.dart';

/// The bell is one press for the whole office: the secretary's program and the
/// reception screen are both told, and the screen is told again when the
/// secretary answers or when nobody is coming.
void main() {
  test(
    'the bell reaches the reception screen, and the screen hears the end',
    () async {
      final FakeScreen screen = FakeScreen();
      await screen.start();
      final TvController tv = TvController(
        discovery: TvDiscovery(
          port: screen.udpPort,
          listenPort: 0,
          interval: const Duration(seconds: 30),
        ),
        clientName: 'مدير كيان',
      );
      final bool paired = await tv.restorePairing(
        savedId: '127.0.0.1:${screen.port}',
        token: FakeScreen.token,
      );
      expect(paired, isTrue);

      await tv.ring(from: 'أحمد');
      expect(screen.lastCallFrom, 'أحمد');
      expect(tv.callState, TvCallState.ringing);

      // The secretary says he is on his way: the screen stops ringing and shows
      // who answered.
      await tv.answer(by: 'secretary');
      expect(screen.lastAnsweredBy, isNotNull);
      expect(screen.lastAnsweredRole, 'secretary');
      expect(tv.callState, TvCallState.answered);

      tv.dispose();
      await screen.stop();
    },
  );

  test('a call nobody answers is cancelled on the screen', () async {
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
    );
    await tv.ring(from: 'أحمد');
    await tv.cancelCall();
    expect(screen.cancelled, isNotEmpty);
    tv.dispose();
    await screen.stop();
  });

  test(
    'a screen that is not paired says so instead of ringing nothing',
    () async {
      final TvController tv = TvController(
        discovery: TvDiscovery(
          port: 47801,
          listenPort: 0,
          interval: const Duration(seconds: 30),
        ),
      );
      await tv.ring(from: 'أحمد');
      expect(tv.problem, contains('مش مقترنة'));
      expect(tv.callState, TvCallState.idle);
      tv.dispose();
    },
  );
}
