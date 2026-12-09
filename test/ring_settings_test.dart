import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/presentation/playlist.dart';

/// The bell on the screen can be turned off, or made quiet, from the manager's
/// program: the show carries it as ring {enabled, volume, seconds}.
void main() {
  test('the bell is on and full volume unless someone changes it', () {
    final Map<String, dynamic> wire = Playlist().toManifest(
      playlistId: 'show-1',
      sentBy: 'أحمد',
    );
    final Map<String, dynamic> ring = Map<String, dynamic>.from(
      wire['ring'] as Map,
    );
    expect(ring['enabled'], isTrue);
    expect(ring['volume'], 100);
    expect(ring['seconds'], 45);
  });

  test('turning the bell off and lowering the volume reaches the screen', () {
    final Playlist show = Playlist()
      ..ringEnabled = false
      ..ringVolume = 40;
    final Map<String, dynamic> wire = show.toManifest(
      playlistId: 'show-1',
      sentBy: 'أحمد',
    );
    final Map<String, dynamic> ring = Map<String, dynamic>.from(
      wire['ring'] as Map,
    );
    expect(ring['enabled'], isFalse);
    expect(ring['volume'], 40);
  });

  test('a manager opening the screen starts from the ring it already has', () {
    final Map<String, dynamic> wire = <String, dynamic>{
      'ring': <String, dynamic>{'enabled': false, 'volume': 30, 'seconds': 30},
    };
    final Playlist? show = Playlist.fromManifest(wire);
    expect(show, isNotNull);
    expect(show!.ringEnabled, isFalse);
    expect(show.ringVolume, 30);
    expect(show.ringSeconds, 30);
  });
}
