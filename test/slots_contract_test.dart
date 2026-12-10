import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/presentation/playlist.dart';

/// The parts of the show, as the screen's second protocol reads them.
void main() {
  Playlist withSlots({
    PlaylistLayout layout = PlaylistLayout.pair,
    List<PlaylistSlot>? slots,
  }) {
    final Playlist list = Playlist(layout: layout, slots: slots);
    list.items.addAll(<MediaItem>[
      MediaItem(name: 'a.jpg', path: '/tmp/a.jpg', kind: MediaKind.image),
      MediaItem(name: 'b.jpg', path: '/tmp/b.jpg', kind: MediaKind.image),
      MediaItem(name: 'v1.mp4', path: '/tmp/v1.mp4', kind: MediaKind.video),
    ]);
    return list;
  }

  test('the parts go out with their own kind, play, fit and timing', () {
    final Playlist list = withSlots(
      slots: <PlaylistSlot>[
        PlaylistSlot(
          id: 'slot-1',
          intervalMs: 5000,
          files: <String>['/tmp/a.jpg', '/tmp/b.jpg'],
        ),
        PlaylistSlot(
          id: 'slot-2',
          kind: SlotKind.video,
          play: SlotPlay.repeat,
          files: <String>['/tmp/v1.mp4'],
        ),
      ],
    );
    final Map<String, dynamic> manifest = list.toManifest(
      playlistId: 'show-1',
      sentBy: 'أحمد',
    );
    final Map<String, dynamic> layout = Map<String, dynamic>.from(
      manifest['layout'] as Map,
    );
    expect(layout['arrangement'], 'columns');
    expect(layout['gap'], 12);
    final List<Map<String, dynamic>> slots = <Map<String, dynamic>>[
      for (final Object? one in layout['slots'] as List)
        Map<String, dynamic>.from(one as Map),
    ];
    expect(slots.length, 2);
    expect(slots[0]['id'], 'slot-1');
    expect(slots[0]['kind'], 'images');
    expect(slots[0]['play'], 'next');
    // The fit follows the pictures: a shape that was never read is shown whole.
    expect(slots[0]['fit'], 'contain');
    expect(slots[0]['intervalMs'], 5000);
    // Names only: the screen knows the files by the name it was given.
    expect(slots[0]['files'], <String>[
      wireNameFor(list.items[0]),
      wireNameFor(list.items[1]),
    ]);
    expect(slots[1]['kind'], 'video');
    expect(slots[1]['play'], 'repeat');
    // A video plays for its own length; an interval there is not sent at all.
    expect(slots[1].containsKey('intervalMs'), isFalse);
  });

  test('one picture means one part with one file, and nothing else', () {
    final Playlist list = withSlots(
      layout: PlaylistLayout.single,
      slots: <PlaylistSlot>[
        PlaylistSlot(id: 'slot-1', files: <String>['/tmp/a.jpg']),
      ],
    );
    final Map<String, dynamic> layout = Map<String, dynamic>.from(
      list.toManifest(playlistId: 'show-2', sentBy: 'أحمد')['layout'] as Map,
    );
    expect(layout['arrangement'], 'single');
    final List<Object?> slots = layout['slots'] as List;
    expect(slots.length, 1);
    expect((slots.first as Map)['files'], <String>[
      wireNameFor(list.items.first),
    ]);
  });

  test('the parts the screen would refuse are refused here first', () {
    final Playlist single = withSlots(
      layout: PlaylistLayout.single,
      slots: <PlaylistSlot>[
        PlaylistSlot(id: 'slot-1', files: <String>['/tmp/a.jpg']),
        PlaylistSlot(id: 'slot-2', files: <String>['/tmp/b.jpg']),
      ],
    );
    expect(single.problems.join(' '), contains('جزء واحد'));

    // A repeated id is the program's own mistake, never his: it is made unique
    // on the way out instead of stopping the send with a line he cannot fix.
    final Playlist repeated = withSlots(
      slots: <PlaylistSlot>[
        PlaylistSlot(id: 'slot-1', files: <String>['/tmp/a.jpg']),
        PlaylistSlot(id: 'slot-1', files: <String>['/tmp/b.jpg']),
      ],
    );
    expect(repeated.problems.where((String p) => p.contains('مكرر')), isEmpty);
    final List<String> ids = <String>[
      for (final Object? one
          in (repeated.toManifest(playlistId: 'p', sentBy: 'أحمد')['layout']
                  as Map<String, dynamic>)['slots']
              as List<Object?>)
        (one as Map<String, dynamic>)['id'] as String,
    ];
    expect(ids.toSet().length, ids.length);

    final Playlist wrongKind = withSlots(
      slots: <PlaylistSlot>[
        PlaylistSlot(id: 'slot-1', files: <String>['/tmp/v1.mp4']),
      ],
    );
    expect(wrongKind.problems.join(' '), contains('v1.mp4'));

    final Playlist tooMany = withSlots(
      slots: <PlaylistSlot>[
        for (int i = 1; i <= 7; i++)
          PlaylistSlot(id: 'slot-$i', files: <String>['/tmp/a.jpg']),
      ],
    );
    expect(tooMany.problems.join(' '), contains('١ لـ٦'));
  });

  test('a show with no parts still goes out the old way', () {
    final Playlist list = withSlots();
    final Map<String, dynamic> layout = Map<String, dynamic>.from(
      list.toManifest(playlistId: 'show-3', sentBy: 'أحمد')['layout'] as Map,
    );
    expect(layout.containsKey('id'), isTrue);
    expect(layout.containsKey('slots'), isFalse);
  });

  test('the parts survive being written and read back', () {
    final Playlist list = withSlots(
      layout: PlaylistLayout.grid,
      slots: <PlaylistSlot>[
        PlaylistSlot(
          id: 'slot-1',
          play: SlotPlay.repeat,
          intervalMs: 15000,
          fit: SlotFit.contain,
          files: <String>['/tmp/a.jpg'],
        ),
      ],
    );
    list.gap = 20;
    final Playlist back = Playlist.fromJson(list.toJson());
    expect(back.slots.length, 1);
    expect(back.slots.first.id, 'slot-1');
    expect(back.slots.first.play, SlotPlay.repeat);
    expect(back.slots.first.intervalMs, 15000);
    expect(back.slots.first.fit, SlotFit.contain);
    expect(back.slots.first.files, <String>['/tmp/a.jpg']);
    expect(back.gap, 20);
  });
}
