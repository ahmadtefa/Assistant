import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/presentation/playlist.dart';

void main() {
  test('جزء فيه 3 صور، 5 ثواني لكل واحدة: الترتيب والرجوع للأولى', () {
    final PlaylistSlot slot = PlaylistSlot(
      id: 'slot-1',
      kind: SlotKind.images,
      intervalMs: 5000,
      files: <String>['a.png', 'b.png', 'c.png'],
    );

    expect(slot.imageIndexAt(0), 0);
    expect(slot.imageIndexAt(4999), 0);
    expect(slot.imageIndexAt(5000), 1);
    expect(slot.imageIndexAt(9999), 1);
    expect(slot.imageIndexAt(10000), 2);
    expect(slot.imageIndexAt(14999), 2);
    // آخر واحدة ترجع للأولى.
    expect(slot.imageIndexAt(15000), 0);
    expect(slot.imageIndexAt(20000), 1);
    expect(slot.loopSeconds, 15);
  });

  test('الترتيب بيوصل للشاشة زي ما هو والوقت 5000 لكل صورة', () {
    final Playlist show = Playlist(
      slots: <PlaylistSlot>[
        PlaylistSlot(
          id: 'slot-1',
          kind: SlotKind.images,
          intervalMs: 5000,
          files: <String>['a.png', 'b.png', 'c.png'],
        ),
      ],
    );
    final Map<String, dynamic> manifest = show.toManifest(
      playlistId: 'show-1',
      sentBy: 'المدير',
    );
    final Map<String, dynamic> layout = Map<String, dynamic>.from(
      manifest['layout'] as Map,
    );
    final List<dynamic> slots = layout['slots'] as List<dynamic>;
    final Map<String, dynamic> first = Map<String, dynamic>.from(
      slots.first as Map,
    );
    expect(first['files'], <String>['a.png', 'b.png', 'c.png']);
    expect(first['intervalMs'], 5000);
    expect(first['kind'], 'images');
  });
}
