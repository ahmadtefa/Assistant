import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/presentation/playlist.dart';

void main() {
  test('الخط العريض بيتحفظ ويرجع', () {
    final Ticker t = Ticker(enabled: true, text: 'كيان', bold: true);
    final Map<String, dynamic> j = t.toJson();
    expect(j['bold'], isTrue);
    final Ticker back = Ticker.fromJson(j);
    expect(back.bold, isTrue);
  });

  test('الخط العريض بيوصل للشاشة في بيان العرض', () {
    final Ticker t = Ticker(enabled: true, text: 'كيان', bold: true);
    final Map<String, dynamic> manifest = Playlist().toManifest(
      playlistId: 'show-1',
      sentBy: 'المدير',
      ticker: t,
    );
    final Map<String, dynamic> wire = Map<String, dynamic>.from(
      manifest['ticker'] as Map,
    );
    expect(wire['bold'], isTrue);
  });
}
