import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/presentation/playlist.dart';

MediaItem photo(String name, double aspect) => MediaItem(
  name: name,
  path: '/tmp/$name',
  kind: MediaKind.image,
  seconds: 8,
  aspect: aspect,
);

Map<String, dynamic> slotOf(Playlist list) {
  final Map<String, dynamic> layout =
      list.toManifest(playlistId: 'p', sentBy: 'أحمد')['layout']
          as Map<String, dynamic>;
  return (layout['slots'] as List<Object?>).first as Map<String, dynamic>;
}

/// The fit the screen applies is a property of a part, so the part has to carry
/// it: `contain` shows the whole picture with the colour behind it, `cover`
/// fills the part and cuts. A show with no parts gets the old template, which
/// carries no fit at all, and that is how a portrait photo came out cut.
void main() {
  test('a portrait photo in a single part is sent as contain', () {
    final Playlist list = Playlist(layout: PlaylistLayout.single);
    list.items.add(photo('portrait.jpg', 3 / 4));
    list.slots.add(
      PlaylistSlot(id: 'slot-1', files: <String>['/tmp/portrait.jpg']),
    );

    // The part is 16:9 and the picture is 3:4, so they are not the same shape.
    expect(list.slotAspectAt(0), closeTo(16 / 9, 0.001));
    expect(list.fitFor(0), SlotFit.contain);

    final Map<String, dynamic> slot = slotOf(list);
    expect(slot['id'], 'slot-1');
    expect(slot['kind'], 'images');
    expect(slot['fit'], 'contain');
    expect(slot['files'], <String>[wireNameFor(list.items.first)]);
  });

  test('a picture of the part own shape fills it', () {
    final Playlist list = Playlist(layout: PlaylistLayout.single);
    list.items.add(photo('wide.jpg', 16 / 9));
    list.slots.add(
      PlaylistSlot(id: 'slot-1', files: <String>['/tmp/wide.jpg']),
    );
    expect(list.fitFor(0), SlotFit.cover);
    expect(slotOf(list)['fit'], 'cover');
  });

  test('a show with no parts is given them before it is sent', () {
    final Playlist list = Playlist();
    list.items.add(photo('portrait.jpg', 3 / 4));

    // Before: the old template, and no fit anywhere for the screen to read.
    final Map<String, dynamic> before =
        list.toManifest(playlistId: 'p', sentBy: 'أحمد')['layout']
            as Map<String, dynamic>;
    expect(
      before.containsKey('slots'),
      isFalse,
      reason: 'the old template carries no fit at all',
    );

    list.ensureParts();

    final Map<String, dynamic> layout =
        list.toManifest(playlistId: 'p', sentBy: 'أحمد')['layout']
            as Map<String, dynamic>;
    expect(layout['arrangement'], 'single');
    final Map<String, dynamic> slot =
        (layout['slots'] as List<Object?>).single as Map<String, dynamic>;
    expect(
      slot['fit'],
      'contain',
      reason: 'the portrait photo must reach the screen as contain',
    );
  });

  test('two pictures of different shapes each carry their own fit', () {
    final Playlist list = Playlist();
    list.items.addAll(<MediaItem>[
      photo('portrait.jpg', 3 / 4),
      photo('wide.jpg', 16 / 9),
    ]);
    list.ensureParts();
    final Map<String, dynamic> layout =
        list.toManifest(playlistId: 'p', sentBy: 'أحمد')['layout']
            as Map<String, dynamic>;
    final List<Map<String, dynamic>> slots = <Map<String, dynamic>>[
      for (final Object? one in layout['slots'] as List<Object?>)
        one as Map<String, dynamic>,
    ];
    expect(slots.length, 2);
    expect(slots[0]['fit'], 'contain');
    expect(slots[1]['fit'], 'contain');
  });

  test('a fit picked by hand is sent as it was picked', () {
    final Playlist list = Playlist(layout: PlaylistLayout.single);
    list.items.add(photo('portrait.jpg', 3 / 4));
    list.slots.add(
      PlaylistSlot(
        id: 'slot-1',
        files: <String>['/tmp/portrait.jpg'],
        fit: SlotFit.cover,
        fitAuto: false,
      ),
    );
    expect(slotOf(list)['fit'], 'cover');
  });
}
