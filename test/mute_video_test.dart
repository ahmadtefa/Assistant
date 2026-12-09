import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/presentation/playlist.dart';

void main() {
  test('the manifest always says whether the video is muted', () {
    final Playlist show = Playlist();
    expect(show.toManifest(playlistId: 'p', sentBy: 'x')['muteVideo'], isFalse);
    expect(
      show.toManifest(
        playlistId: 'p',
        sentBy: 'x',
        muteVideo: true,
      )['muteVideo'],
      isTrue,
    );
  });

  test('the mute setting is saved with the show and read back', () {
    final Presentation p = Presentation()..muteVideo = true;
    expect(Presentation.fromJson(p.toJson()).muteVideo, isTrue);
    expect(Presentation.fromJson(<String, dynamic>{}).muteVideo, isFalse);
  });
}
