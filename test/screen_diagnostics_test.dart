import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/tv/tv_client.dart';
import 'package:kayan_assistant/tv/tv_screen.dart';

/// The screen's diagnostics, and its named refusal of a video it cannot play.
void main() {
  late HttpServer http;
  final List<String> seen = <String>[];
  Object? lastBody;

  setUp(() async {
    seen.clear();
    http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    http.listen((HttpRequest r) async {
      seen.add('${r.method} ${r.uri.path} ${r.headers.value('authorization')}');
      final String raw = await utf8.decoder.bind(r).join();
      lastBody = r.uri.path.contains('diagnostics') && raw.isNotEmpty
          ? jsonDecode(raw)
          : null;
      r.response.headers.contentType = ContentType.json;
      if (r.uri.path == '/api/v1/diagnostics') {
        r.response.write(
          jsonEncode(<String, dynamic>{
            'screen': <String, dynamic>{},
            'diagnostics': <String, dynamic>{'fps': 30, 'memoryMb': 812},
          }),
        );
      } else if (r.uri.path == '/api/v1/diagnostics/show') {
        r.response.write(jsonEncode(<String, dynamic>{'ok': true}));
      } else if (r.uri.path == '/api/v1/upload') {
        r.response.statusCode = 422;
        r.response.write(
          jsonEncode(<String, dynamic>{
            'ok': false,
            'code': 'codec',
            'file': 'a.mp4',
            'error': 'الفيديو a.mp4 بكودك HEVC',
            'fix': 'حوّله إلى H.264',
          }),
        );
      }
      await r.response.close();
    });
  });
  tearDown(() => http.close(force: true));

  TvClient client() => TvClient(
    screen: TvScreen(id: 's', name: 'n', ip: '127.0.0.1', port: http.port),
    token: 'tok',
  );

  test('diagnostics are read with the pairing token', () async {
    final Map<String, dynamic> d = await client().diagnostics();
    expect(d['fps'], 30);
    expect(seen.single, 'GET /api/v1/diagnostics Bearer tok');
  });

  test('show on the TV sends the seconds inside 5 to 600', () async {
    await client().showDiagnostics(60);
    expect((lastBody as Map)['seconds'], 60);
    await client().showDiagnostics(9999);
    expect((lastBody as Map)['seconds'], 600);
  });

  test('a 422 shows the screen\'s error and fix as they are', () async {
    try {
      await client().uploadMedia('a.mp4', <int>[1, 2, 3]);
      fail('should have been refused');
    } on TvError catch (e) {
      expect(e.statusCode, 422);
      expect(e.message, 'الفيديو a.mp4 بكودك HEVC — حوّله إلى H.264');
    }
  });
}
