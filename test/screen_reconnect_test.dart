import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/tv/tv_controller.dart';
import 'package:kayan_assistant/tv/tv_discovery.dart';

import 'fake_screen.dart';

/// The line between the program and the screen is cut on its own: the program
/// says so at once and opens it again without anybody pairing again.
void main() {
  test('the line to the screen comes back after it is cut', () async {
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
    expect(
      await tv.restorePairing(
        savedId: '127.0.0.1:${screen.port}',
        token: FakeScreen.token,
      ),
      isTrue,
    );
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(tv.connected, isTrue);

    await screen.cutEvents();
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(tv.connected, isFalse,
        reason: 'the status must follow the line, not the last send');
    expect(tv.problem, isNotNull);

    // The first try comes back after two seconds, on its own.
    await Future<void>.delayed(const Duration(seconds: 3));
    expect(tv.connected, isTrue);
    expect(tv.problem, isNull);

    tv.dispose();
    await screen.stop();
  });
}
