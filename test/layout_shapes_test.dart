import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/presentation/playlist.dart';

MediaItem image(String name) => MediaItem(
  name: name,
  path: '/tmp/$name',
  kind: MediaKind.image,
  seconds: 8,
  aspect: 1.0,
);

MediaItem video(String name) => MediaItem(
  name: name,
  path: '/tmp/$name',
  kind: MediaKind.video,
  seconds: 0,
  aspect: 16 / 9,
);

Playlist withParts(PlaylistLayout layout, int count) {
  final Playlist list = Playlist(layout: layout);
  for (int i = 0; i < count; i++) {
    list.slots.add(PlaylistSlot(id: 'slot-${i + 1}'));
  }
  return list;
}

/// The four arrangements, as the screen cuts the screen: one equal column per
/// part, one part per row, two per row, and one part over the whole screen.
/// The preview and the shape used to decide the fit come from the same rule,
/// so a picture is never sent a shape that is not its box.
void main() {
  test('«واحد كبير» is one part over the whole screen', () {
    final Playlist list = withParts(PlaylistLayout.single, 1);
    expect(list.slotColumns, 1);
    expect(list.slotRows, 1);
    expect(list.slotAspectAt(0), closeTo(16 / 9, 0.001));
    expect(list.arrangement, 'single');
  });

  test('«أعمدة» is one equal column per part, full height', () {
    final Playlist list = withParts(PlaylistLayout.pair, 3);
    expect(list.slotColumns, 3);
    expect(list.slotRows, 1);
    // A third of the width, the whole height: taller than it is wide.
    expect(list.slotAspectAt(0), closeTo((16 / 3) / 9, 0.001));
    expect(list.arrangement, 'columns');
  });

  test('«صفوف» is one part per row, the whole width', () {
    final Playlist list = withParts(PlaylistLayout.wall, 3);
    expect(list.slotColumns, 1);
    expect(list.slotRows, 3);
    // A third of the height, the whole width: a wide strip.
    expect(list.slotAspectAt(0), closeTo(16 * 3 / 9, 0.001));
    expect(list.arrangement, 'rows');
  });

  test(
    '«شبكة» is two per row, and an odd last row is one part at half width',
    () {
      final Playlist five = withParts(PlaylistLayout.grid, 5);
      expect(five.slotColumns, 2);
      expect(five.slotRows, 3);
      expect(five.slotAspectAt(0), closeTo(8 * 3 / 9, 0.001));
      expect(five.arrangement, 'grid');

      final Playlist three = withParts(PlaylistLayout.grid, 3);
      expect(three.slotColumns, 2);
      expect(three.slotRows, 2);
      expect(three.slotAspectAt(0), closeTo(8 * 2 / 9, 0.001));
    },
  );

  test('choosing an arrangement on a show with no parts makes the parts', () {
    final Playlist list = Playlist();
    list.items.addAll(<MediaItem>[
      image('a.png'),
      image('b.png'),
      image('c.png'),
      image('d.png'),
      video('v.mp4'),
    ]);

    list.chooseArrangement(PlaylistLayout.grid);

    expect(list.layout, PlaylistLayout.grid);
    expect(list.slots.length, 5);
    expect(
      list.slots.take(4).every((PlaylistSlot s) => s.kind == SlotKind.images),
      isTrue,
    );
    expect(list.slots.take(4).map((PlaylistSlot s) => s.files.length), <int>[
      1,
      1,
      1,
      1,
    ]);
    expect(list.slots.last.kind, SlotKind.video);
    expect(list.slots.last.files, <String>['/tmp/v.mp4']);

    // And the screen is told the arrangement, not the old fixed template.
    final Map<String, dynamic> layout =
        list.toManifest(playlistId: 'p', sentBy: 'أحمد')['layout']
            as Map<String, dynamic>;
    expect(layout['arrangement'], 'grid');
    expect((layout['slots'] as List<Object?>).length, 5);
  });

  test('«واحد كبير» keeps every picture in the one part', () {
    final Playlist list = Playlist();
    list.items.addAll(<MediaItem>[
      image('a.png'),
      image('b.png'),
      image('c.png'),
    ]);
    list.chooseArrangement(PlaylistLayout.single);
    expect(list.slots.length, 1);
    expect(list.slots.single.files.length, 3);
    expect(list.arrangement, 'single');
  });

  test(
    'pictures over the six parts join the last one instead of being dropped',
    () {
      final Playlist list = Playlist();
      list.items.addAll(<MediaItem>[
        for (int i = 0; i < 8; i++) image('p$i.png'),
      ]);
      list.chooseArrangement(PlaylistLayout.grid);
      expect(list.slots.length, 6);
      expect(list.slots.last.files.length, 3);
      final int files = list.slots.fold<int>(
        0,
        (int sum, PlaylistSlot s) => sum + s.files.length,
      );
      expect(files, 8, reason: 'no picture is dropped');
    },
  );

  test('a show that already has parts only changes how they sit', () {
    final Playlist list = withParts(PlaylistLayout.pair, 2);
    list.slots[0].files.add('/tmp/a.png');
    list.chooseArrangement(PlaylistLayout.wall);
    expect(list.slots.length, 2);
    expect(list.slots[0].files, <String>['/tmp/a.png']);
    expect(list.arrangement, 'rows');
  });

  test('every part an arrangement makes has its own id', () {
    final Playlist list = Playlist();
    list.items.addAll(<MediaItem>[
      for (int i = 0; i < 6; i++) image('p$i.png'),
    ]);
    list.chooseArrangement(PlaylistLayout.grid);
    final List<String> ids = list.slots.map((PlaylistSlot s) => s.id).toList();
    expect(ids, <String>[
      'slot-1',
      'slot-2',
      'slot-3',
      'slot-4',
      'slot-5',
      'slot-6',
    ]);
    expect(ids.toSet().length, ids.length, reason: 'no two parts share a name');
    expect(
      list.slotProblems,
      isEmpty,
      reason: 'the warning must not fire on a show the program made itself',
    );
  });

  test('a part added after one was removed takes the free number', () {
    final Playlist list = withParts(PlaylistLayout.grid, 3);
    list.slots.removeAt(1);
    list.slots.add(PlaylistSlot(id: list.nextSlotId()));
    final List<String> ids = list.slots.map((PlaylistSlot s) => s.id).toList();
    expect(ids, <String>['slot-1', 'slot-3', 'slot-2']);
    expect(ids.toSet().length, ids.length);
  });

  test(
    'ids read back from a screen are made unique instead of stopping the send',
    () {
      final Playlist? back = Playlist.fromManifest(<String, dynamic>{
        'layout': <String, dynamic>{
          'arrangement': 'grid',
          'slots': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'slot-1',
              'kind': 'images',
              'files': <String>[],
            },
            <String, dynamic>{
              'id': 'slot-1',
              'kind': 'images',
              'files': <String>[],
            },
            <String, dynamic>{'id': '', 'kind': 'images', 'files': <String>[]},
          ],
        },
      });
      expect(back, isNotNull);
      final List<String> ids = back!.slots
          .map((PlaylistSlot s) => s.id)
          .toList();
      expect(ids.toSet().length, ids.length);
      expect(ids.every((String id) => id.isNotEmpty), isTrue);
    },
  );

  test('the wire never carries two parts with the same name', () {
    final Playlist list = Playlist(layout: PlaylistLayout.grid);
    list.slots.addAll(<PlaylistSlot>[
      PlaylistSlot(id: 'slot-1'),
      PlaylistSlot(id: 'slot-1'),
      PlaylistSlot(id: ''),
    ]);
    final Map<String, dynamic> layout =
        list.toManifest(playlistId: 'p', sentBy: 'أحمد')['layout']
            as Map<String, dynamic>;
    final List<String> ids = <String>[
      for (final Object? one in layout['slots'] as List<Object?>)
        (one as Map<String, dynamic>)['id'] as String,
    ];
    expect(ids.toSet().length, ids.length);
    expect(ids.every((String id) => id.isNotEmpty), isTrue);
    expect(
      list.problems.where((String p) => p.contains('معرّف')),
      isEmpty,
      reason: 'an id is never his to fix',
    );
  });

  test('a show with no files gets no parts from an arrangement', () {
    final Playlist list = Playlist();
    list.chooseArrangement(PlaylistLayout.grid);
    expect(list.slots, isEmpty);
    // With nothing to show, the manifest still carries a template the screen
    // knows, so a send is never a 400.
    final Map<String, dynamic> layout =
        list.toManifest(playlistId: 'p', sentBy: 'أحمد')['layout']
            as Map<String, dynamic>;
    expect(layout['id'], isNotNull);
  });
}
