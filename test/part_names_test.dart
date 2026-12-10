import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/presentation/playlist.dart';

void main() {
  test('a part names a file the way the show names it, not by its path', () {
    // The program keeps its own copy with a number in front, so the name on
    // the disk is not the name the show uses. The screen has to be asked for
    // the same name the file was uploaded under.
    const String shown = 'WhatsApp Image 2026-12-10 at 6.10.01 PM (3).jpeg';
    final Playlist show = Playlist();
    show.items.add(
      MediaItem(
        name: shown,
        path: '/data/media/1796919077912624-$shown',
        kind: MediaKind.image,
        seconds: 8,
      ),
    );
    show.chooseArrangement(PlaylistLayout.single);

    final Map<String, dynamic> wire = jsonDecode(
      jsonEncode(show.toManifest(playlistId: 'p', sentBy: 'أحمد')),
    ) as Map<String, dynamic>;
    final List<dynamic> images = wire['images'] as List<dynamic>;
    final MediaItem only = show.items.first;
    final String sent = (images.first as Map)['file'] as String;
    expect(sent, wireNameFor(only));
    expect(sent, isNot(contains(' ')), reason: 'a plain name travels');
    expect(sent, isNot(contains('(')));
    expect(only.name, shown, reason: 'the list still shows his own name');
    final List<dynamic> slots =
        ((wire['layout'] as Map<String, dynamic>)['slots'] as List<dynamic>);
    expect(
      ((slots.first as Map)['files'] as List<dynamic>).first,
      sent,
      reason: 'the part asks for the name the file went up under',
    );
  });
}
