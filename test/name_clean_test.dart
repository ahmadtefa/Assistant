import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/presentation/playlist.dart';

/// The direction marks and joiners a phone or a chat app puts around a Latin
/// file name. They draw nothing and make a different string.
const List<String> _invisible = <String>[
  '\u200B',
  '\u200C',
  '\u200D',
  '\u200E',
  '\u200F',
  '\u202A',
  '\u202B',
  '\u202C',
  '\u202D',
  '\u202E',
  '\u2066',
  '\u2067',
  '\u2068',
  '\u2069',
  '\u061C',
  '\uFEFF',
];

MediaItem _item(String name) =>
    MediaItem(name: name, path: '/media/1796934881496968-$name', kind: MediaKind.video);

void main() {
  test('a name with a direction mark is kept clean', () {
    for (final String mark in _invisible) {
      final MediaItem item = _item('IMG_2221.MOV$mark');
      expect(item.name, 'IMG_2221.MOV', reason: 'the mark ${mark.codeUnits}');
      expect(item.name.contains(mark), isFalse);
    }
  });

  test('the name sent up is ASCII and carries no mark', () {
    for (final String mark in _invisible) {
      final String wire = wireNameFor(_item('IMG_2221${mark}.MOV$mark'));
      expect(
        wire.codeUnits.every((int c) => c >= 0x20 && c < 0x7F),
        isTrue,
        reason: 'wire name for $mark was «$wire»',
      );
      expect(wire, startsWith('kayan-'));
      expect(wire, endsWith('.mov'));
      expect(RegExp(r'^kayan-[0-9a-f]{8}\.mov$').hasMatch(wire), isTrue);
    }
  });

  test('the upload name and the manifest name are one string', () {
    final MediaItem item = _item('IMG_2221\u200F.MOV\u202B');
    final Playlist show = Playlist(items: <MediaItem>[item]);
    final Map<String, dynamic> manifest = show.toManifest(
      playlistId: 'show-1',
      sentBy: 'أحمد',
    );
    final List<dynamic> videos = manifest['videos'] as List<dynamic>;
    final String inManifest = (videos.first as Map)['file'] as String;
    expect(inManifest, wireNameFor(item));
    expect((videos.first as Map)['title'], 'IMG_2221.MOV');
  });

  test('a name made only of invisible characters still has a name', () {
    expect(cleanName('\u200F\u200E'), 'file');
    expect(cleanName('  IMG_1.jpg  '), 'IMG_1.jpg');
    expect(cleanName('صورة القاعة.png'), 'صورة القاعة.png');
  });

  test('an extension that is not letters and digits is dropped', () {
    final MediaItem odd = MediaItem(
      name: 'clip.mov<',
      path: '/media/x',
      kind: MediaKind.video,
    );
    expect(wireNameFor(odd), isNot(contains('<')));
  });
}
