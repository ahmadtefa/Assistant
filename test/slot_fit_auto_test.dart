import 'package:flutter_test/flutter_test.dart';

import 'package:kayan_assistant/presentation/playlist.dart';

MediaItem picture(String name, double aspect) => MediaItem(
  name: name,
  path: '/pictures/$name',
  kind: MediaKind.image,
  aspect: aspect,
);

void main() {
  test('جزءين جانب بعض على شاشة ١٦:٩ أطول من عرضهم', () {
    final Playlist show = Playlist(
      layout: PlaylistLayout.pair,
      slots: <PlaylistSlot>[
        PlaylistSlot(id: 'slot-1'),
        PlaylistSlot(id: 'slot-2'),
      ],
    );
    expect(show.slotAspectAt(0), closeTo(8 / 9, 0.0001));
  });

  test('صورة مقاسها ١٦:٩ في جزء ٨:٩ بتبان كاملة مش مقصوصة', () {
    final MediaItem photo = picture('wide.jpg', 16 / 9);
    final Playlist show = Playlist(
      layout: PlaylistLayout.pair,
      items: <MediaItem>[photo],
      slots: <PlaylistSlot>[
        PlaylistSlot(id: 'slot-1', files: <String>[photo.path]),
        PlaylistSlot(id: 'slot-2'),
      ],
    );
    expect(show.fitFor(0), SlotFit.contain);
  });

  test('صورة مقاسها زي الجزء بتملاه من غير قص', () {
    final MediaItem photo = picture('tall.jpg', 8 / 9);
    final Playlist show = Playlist(
      layout: PlaylistLayout.pair,
      items: <MediaItem>[photo],
      slots: <PlaylistSlot>[
        PlaylistSlot(id: 'slot-1', files: <String>[photo.path]),
        PlaylistSlot(id: 'slot-2'),
      ],
    );
    expect(show.fitFor(0), SlotFit.cover);
  });

  test('صورة مقاسها مش معروف بتبان كاملة، لأن التخمين بيقص', () {
    final MediaItem photo = picture('unknown.jpg', 0);
    final Playlist show = Playlist(
      layout: PlaylistLayout.single,
      items: <MediaItem>[photo],
      slots: <PlaylistSlot>[
        PlaylistSlot(id: 'slot-1', files: <String>[photo.path]),
      ],
    );
    expect(show.fitFor(0), SlotFit.contain);
  });

  test('اختيار بالإيد بيكسب على المقاس', () {
    final MediaItem photo = picture('tall.jpg', 8 / 9);
    final PlaylistSlot slot =
        PlaylistSlot(id: 'slot-1', files: <String>[photo.path])
          ..fitAuto = false
          ..fit = SlotFit.contain;
    final Playlist show = Playlist(
      layout: PlaylistLayout.pair,
      items: <MediaItem>[photo],
      slots: <PlaylistSlot>[
        slot,
        PlaylistSlot(id: 'slot-2'),
      ],
    );
    expect(show.fitFor(0), SlotFit.contain);
    slot.fit = SlotFit.cover;
    expect(show.fitFor(0), SlotFit.cover);
  });

  test('الفيديو بيبان كامل دايمًا', () {
    final MediaItem video = MediaItem(
      name: 'clip.mp4',
      path: '/videos/clip.mp4',
      kind: MediaKind.video,
    );
    final Playlist show = Playlist(
      layout: PlaylistLayout.single,
      items: <MediaItem>[video],
      slots: <PlaylistSlot>[
        PlaylistSlot(
          id: 'slot-1',
          kind: SlotKind.video,
          files: <String>[video.path],
        ),
      ],
    );
    expect(show.fitFor(0), SlotFit.contain);
  });

  test('العرض بيطلع للشاشة بالمقاس اللي اتقرر لكل جزء', () {
    final MediaItem wide = picture('wide.jpg', 16 / 9);
    final Playlist show = Playlist(
      layout: PlaylistLayout.pair,
      items: <MediaItem>[wide],
      slots: <PlaylistSlot>[
        PlaylistSlot(id: 'slot-1', files: <String>[wide.path]),
        PlaylistSlot(id: 'slot-2'),
      ],
    );
    final Map<String, dynamic> manifest = show.toManifest(
      playlistId: 'show-1',
      sentBy: 'أحمد',
    );
    final Map<String, dynamic> layout = Map<String, dynamic>.from(
      manifest['layout'] as Map,
    );
    final List<dynamic> slots = layout['slots'] as List<dynamic>;
    expect((slots.first as Map)['fit'], 'contain');
    // A part with no files has nothing to cut, so it keeps the plain fit.
    expect((slots.last as Map)['fit'], 'cover');
  });

  test('شيل صورة بيشيلها من الجزء كمان، فمش بتتبعت تاني', () {
    final MediaItem photo = picture('old.jpg', 16 / 9);
    final PlaylistSlot slot = PlaylistSlot(
      id: 'slot-1',
      files: <String>[photo.path],
    );
    final Playlist show = Playlist(
      items: <MediaItem>[photo],
      slots: <PlaylistSlot>[slot],
    );
    show.removeItem(photo);
    expect(show.items, isEmpty);
    expect(slot.files, isEmpty);
  });

  test('ملف جديد بيدخل الجزء اللي من نوعه، والفيديو بيعمل جزء فيديو', () {
    final MediaItem photo = picture('new.jpg', 16 / 9);
    final MediaItem video = MediaItem(
      name: 'new.mp4',
      path: '/videos/new.mp4',
      kind: MediaKind.video,
    );
    final PlaylistSlot images = PlaylistSlot(
      id: 'slot-1',
      files: <String>['/pictures/old.jpg'],
    );
    final Playlist show = Playlist(slots: <PlaylistSlot>[images]);

    expect(show.attachToSlot(photo), same(images));
    expect(images.files, contains(photo.path));

    final PlaylistSlot? made = show.attachToSlot(video);
    expect(made, isNotNull);
    expect(made!.kind, SlotKind.video);
    expect(made.files, <String>[video.path]);
  });

  test('الاختيار بالإيد بيفضل محفوظ، والتلقائي هو الأصل', () {
    final PlaylistSlot auto = PlaylistSlot.fromJson(<String, dynamic>{
      'id': 'slot-1',
      'fit': 'cover',
    })!;
    expect(auto.fitAuto, isTrue);

    final PlaylistSlot chosen = PlaylistSlot.fromJson(<String, dynamic>{
      'id': 'slot-1',
      'fit': 'contain',
      'fitAuto': false,
    })!;
    expect(chosen.fitAuto, isFalse);
    expect(chosen.fit, SlotFit.contain);
  });
}
