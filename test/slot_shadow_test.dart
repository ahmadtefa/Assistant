import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/presentation/playlist.dart';

void main() {
  test('الظل مفعّل افتراضيًا وبيتبعت للشاشة', () {
    final Playlist show = Playlist(
      slots: <PlaylistSlot>[PlaylistSlot(id: 'slot-1')],
    );
    final Map<String, dynamic> manifest = show.toManifest(
      playlistId: 'show-1',
      sentBy: 'المدير',
    );
    final Map<String, dynamic> layout = Map<String, dynamic>.from(
      manifest['layout'] as Map,
    );
    expect(layout['shadow'], isTrue);
    expect(layout['background'], '#000000');
  });

  test('لما يتقفل، الشاشة بتاخد false', () {
    final Playlist show = Playlist(
      slots: <PlaylistSlot>[PlaylistSlot(id: 'slot-1')],
    )..slotShadow = false;
    final Map<String, dynamic> manifest = show.toManifest(
      playlistId: 'show-1',
      sentBy: 'المدير',
    );
    final Map<String, dynamic> layout = Map<String, dynamic>.from(
      manifest['layout'] as Map,
    );
    expect(layout['shadow'], isFalse);
  });

  test('الظل ولون الخلفية بيتحفظوا ويرجعوا', () {
    final Playlist show = Playlist()
      ..slotShadow = false
      ..background = 0xFF102030;
    final Playlist back = Playlist.fromJson(show.toJson());
    expect(back.slotShadow, isFalse);
    expect(back.background, 0xFF102030);
  });
}
