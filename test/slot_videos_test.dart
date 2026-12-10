import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/presentation/playlist.dart';

MediaItem _item(String name, MediaKind kind) => MediaItem(
  path: '/tmp/kayan-test/$name',
  name: name,
  kind: kind,
  seconds: 5,
);

void main() {
  test('two parts can each hold a video and the manifest carries both', () {
    final Playlist show = Playlist();
    show.items.addAll(<MediaItem>[
      _item('a.mp4', MediaKind.video),
      _item('b.jpg', MediaKind.image),
    ]);
    show.chooseArrangement(PlaylistLayout.pair);
    // A second video on a show that already has parts gets its own part.
    final MediaItem c = _item('c.mp4', MediaKind.video);
    show.items.add(c);
    show.attachToSlot(c);
    final List<PlaylistSlot> videoSlots = show.slots
        .where((PlaylistSlot s) => s.kind == SlotKind.video)
        .toList();
    expect(videoSlots.length, 2, reason: 'each video gets its own part');
    expect(videoSlots[0].files, <String>['/tmp/kayan-test/a.mp4']);
    expect(videoSlots[1].files, <String>['/tmp/kayan-test/c.mp4']);

    final Map<String, dynamic> wire = jsonDecode(
      jsonEncode(
        show.toManifest(playlistId: 'p1', sentBy: 'test'),
      ),
    ) as Map<String, dynamic>;
    final List<dynamic> slots =
        ((wire['layout'] as Map<String, dynamic>)['slots'] as List<dynamic>);
    final List<Map<String, dynamic>> wireVideos = slots
        .cast<Map<String, dynamic>>()
        .where((Map<String, dynamic> s) => s['kind'] == 'video')
        .toList();
    expect(wireVideos.length, 2, reason: 'the screen gets two video parts');
    expect(wireVideos[0]['files'], <String>[wireNameFor(show.items[0])]);
    expect(wireVideos[1]['files'], <String>[wireNameFor(show.items[2])]);
    final List<dynamic> flat = wire['videos'] as List<dynamic>;
    expect(flat.length, 2);
    expect(
      flat.cast<Map<String, dynamic>>().map((Map<String, dynamic> v) => v['file']),
      containsAll(<String>[
        wireNameFor(show.items[0]),
        wireNameFor(show.items[2]),
      ]),
    );
  });

  test('arranging a show with two videos makes two video parts', () {
    final Playlist show = Playlist();
    show.items.addAll(<MediaItem>[
      _item('a.mp4', MediaKind.video),
      _item('b.mp4', MediaKind.video),
      _item('c.jpg', MediaKind.image),
      _item('d.jpg', MediaKind.image),
    ]);
    show.chooseArrangement(PlaylistLayout.pair);
    expect(
      show.slots.where((PlaylistSlot s) => s.kind == SlotKind.video).length,
      2,
    );
    expect(show.slots.length, lessThanOrEqualTo(6));
    expect(show.videoCount, 2);
  });

  test('turning a part into video takes its pictures out of the show', () {
    final Playlist show = Playlist();
    show.items.addAll(<MediaItem>[
      _item('a.jpg', MediaKind.image),
      _item('b.jpg', MediaKind.image),
      _item('c.mp4', MediaKind.video),
    ]);
    show.chooseArrangement(PlaylistLayout.pair);
    final PlaylistSlot pictures = show.slots.firstWhere(
      (PlaylistSlot s) => s.kind == SlotKind.images,
    );
    final int held = pictures.files.length;
    final int left = show.setSlotKind(pictures, SlotKind.video);
    expect(left, held, reason: 'the pictures in that part left the show');
    expect(pictures.files, isEmpty, reason: 'no picture stays in a video part');
    expect(
      show.items.where((MediaItem i) => i.kind == MediaKind.image).length,
      2 - held,
      reason: 'pictures in other parts stay in the show',
    );
    expect(show.slotProblems, isEmpty, reason: 'the send is not blocked');
  });

  test('the seven-part cap keeps every video in the show', () {
    final Playlist show = Playlist();
    show.items.addAll(<MediaItem>[
      for (int i = 0; i < 8; i++) _item('v$i.mp4', MediaKind.video),
    ]);
    show.chooseArrangement(PlaylistLayout.grid);
    expect(show.slots.length, 6);
    final int inParts = show.slots.fold<int>(
      0,
      (int n, PlaylistSlot s) => n + s.files.length,
    );
    expect(inParts, 8, reason: 'nothing dropped past the six parts');
  });
}
