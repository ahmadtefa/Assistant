import 'dart:convert';
import 'dart:io';

/// A reception screen on this machine: the same HTTP and UDP the real screen
/// program answers on, so the office program is tested against the protocol
/// and not against a stand-in.

class FakeScreen {
  static const String pin = '123456';
  static const String token = 'tok-1';

  late HttpServer _http;
  late RawDatagramSocket _udp;
  final List<WebSocket> _sockets = <WebSocket>[];
  final Set<String> _calls = <String>{};
  int _n = 0;

  /// The screen starts locked in kiosk mode; one command from the office
  /// program takes it out, and a second one has nothing to do.
  bool inKiosk = true;
  int kioskCommands = 0;

  /// The revision the screen has applied. A send that carries an older number
  /// is refused, the way the real screen refuses it.
  int applied = 0;

  /// The real screen also refuses the number it already has, not only an older
  /// one. Off by default so the older tests keep the answer they were written
  /// for; a test about the conflict turns it on.
  bool strictRevision = false;

  /// The token this screen accepts. A screen that was installed again keeps
  /// none of the old tokens, so a test can put another one here.
  String screenToken = token;

  void forgetToken() => screenToken = 'tok-new-after-reinstall';

  /// How this screen keeps an uploaded name when it keeps it differently than
  /// it arrived: one screen version turned a space into a plus, and the show
  /// then pointed at a file it never had.
  String Function(String name)? storeName;

  /// What this screen says about storage. A screen that plays from its own
  /// memory answers `usbPresent: false` and still has room; a newer one also
  /// names its mode.
  bool usbPresent = true;
  int freeBytes = 3435973836;
  int totalBytes = 8589934592;
  String? storageMode;

  /// A refusal the screen writes itself, the way a real one explains a
  /// manifest it could not take.
  String? applyError;

  /// When set, every upload is refused with this line and [fileErrorStatus],
  /// the way a screen with no room or a full stick answers.
  String? fileError;
  int fileErrorStatus = 507;

  /// Drops the event lines the way a screen that restarts, or a Wi-Fi drop,
  /// does. The screen keeps listening, so the program can open a new one.
  Future<void> cutEvents() async {
    for (final WebSocket ws in _sockets) {
      await ws.close();
    }
    _sockets.clear();
  }

  int get port => _http.port;
  int get udpPort => _udp.port;

  Future<void> start() async {
    _http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _udp = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    _udp.listen((RawSocketEvent e) {
      if (e != RawSocketEvent.read) return;
      final Datagram? d = _udp.receive();
      if (d != null) _onUdp(d);
    });
    _http.listen(_onHttp);
  }

  void _onUdp(Datagram d) {
    final Object? j = jsonDecode(utf8.decode(d.data));
    if (j is Map && j['type'] == 'discover') {
      _udp.send(
        utf8.encode(
          jsonEncode(<String, dynamic>{
            'kayan': 'tv',
            'v': 1,
            'type': 'announce',
            'device': <String, dynamic>{
              'id': 'screen-1',
              'name': 'شاشة السيرفر',
              'role': 'screen',
              'protocol': 1,
              'version': '1.0.0',
              'ip': '127.0.0.1',
              'port': _http.port,
            },
          }),
        ),
        d.address,
        d.port,
      );
    }
  }

  /// What reached the screen: the files, and the list it was told to show.
  final List<String> uploaded = <String>[];

  /// The bytes the screen received under each name, last upload wins.
  final Map<String, List<int>> files = <String, List<int>>{};
  Map<String, dynamic>? playlist;

  /// True when the screen answers an apply with success but keeps the show it
  /// already had, the way a screen that cannot write its stick behaves.
  bool ignoreApply = false;

  /// Who the last call on this screen was from, and what happened to it.
  String? lastCallFrom;

  /// The id of the call the screen is ringing right now, null when none.
  String? ringingId;

  /// The screen is away: it takes no call at all, the way a screen that is
  /// switched off or off the network answers nothing.
  bool refuseCalls = false;
  String? lastAnsweredBy;
  String? lastAnsweredRole;
  final List<String> cancelled = <String>[];

  /// The live stream the screen was asked to carry, and what kind it is.
  String? liveSession;
  String? liveKind;

  /// How many bytes reached the screen in total, so a test can see the file
  /// itself arrived and not only its name.
  int uploadedBytes = 0;

  /// The scrolling line the screen was last told to show.
  Map<String, dynamic>? ticker;

  /// The screen's brightness, 10..100.
  int brightness = 70;

  /// The company's name and logo, the way the screen keeps them.
  /// Whether the screen shows its own bars over the show.
  bool headerVisible = true;
  String brandName = '';
  String brandLogoFile = '';
  int brandLogoBytes = 0;

  Future<void> _onHttp(HttpRequest r) async {
    final String path = r.uri.path;
    if (path == '/api/v1/brand/logo') {
      if (r.headers.value('authorization') != 'Bearer $token') {
        r.response.statusCode = 401;
        await r.response.close();
        return;
      }
      brandLogoFile = r.uri.queryParameters['file'] ?? '';
      final List<int> bytes = await r.fold<List<int>>(
        <int>[],
        (List<int> a, List<int> b) => a..addAll(b),
      );
      brandLogoBytes = bytes.length;
      r.response.headers.contentType = ContentType.json;
      r.response.write(jsonEncode(<String, dynamic>{'ok': true}));
      await r.response.close();
      return;
    }
    if (path == '/api/v1/brand') {
      if (r.method == 'GET') {
        r.response.headers.contentType = ContentType.json;
        r.response.write(
          jsonEncode(<String, dynamic>{
            'name': brandName,
            'logoFile': brandLogoFile,
          }),
        );
        await r.response.close();
        return;
      }
    }
    if (path == '/api/v1/upload') {
      if (r.headers.value('authorization') != 'Bearer $token') {
        r.response.statusCode = 401;
        await r.response.close();
        return;
      }
      final String? refused = fileError;
      if (refused != null) {
        await r.fold<List<int>>(<int>[], (List<int> a, List<int> b) => a);
        r.response.statusCode = fileErrorStatus;
        r.response.headers.contentType = ContentType.json;
        r.response.write(jsonEncode(<String, dynamic>{'error': refused}));
        await r.response.close();
        return;
      }
      final String asked = r.uri.queryParameters['file'] ?? '';
      final String name = storeName?.call(asked) ?? asked;
      final List<int> bytes = await r.fold<List<int>>(
        <int>[],
        (List<int> a, List<int> b) => a..addAll(b),
      );
      uploaded.add(name);
      files[name] = bytes;
      uploadedBytes += bytes.length;
      _broadcast(<String, dynamic>{
        'type': 'upload.progress',
        'file': name,
        'received': bytes.length,
        'total': bytes.length,
        'done': true,
      });
      r.response.headers.contentType = ContentType.json;
      r.response.write(jsonEncode(<String, dynamic>{'ok': true, 'file': name}));
      await r.response.close();
      return;
    }
    final String body = await utf8.decoder.bind(r).join();
    final Map<String, dynamic> j = body.isEmpty
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(jsonDecode(body) as Map);
    final bool authed =
        r.headers.value('authorization') == 'Bearer $screenToken';

    if (path == '/ws') {
      _sockets.add(await WebSocketTransformer.upgrade(r));
      return;
    }
    if (path == '/api/v1/pair') {
      if (j['pin'] != pin) {
        r.response.statusCode = 403;
      } else {
        r.response.headers.contentType = ContentType.json;
        r.response.write(jsonEncode(<String, dynamic>{'token': token}));
      }
      await r.response.close();
      return;
    }
    if (!authed) {
      r.response.statusCode = 401;
      await r.response.close();
      return;
    }
    if (path == '/api/v1/display' && r.method == 'GET') {
      r.response.headers.contentType = ContentType.json;
      r.response.write(
        jsonEncode(<String, dynamic>{'headerVisible': headerVisible}),
      );
      await r.response.close();
      return;
    }
    if (path == '/api/v1/info') {
      r.response.headers.contentType = ContentType.json;
      r.response.write(
        jsonEncode(<String, dynamic>{
          'device': <String, dynamic>{'id': 'screen-1', 'name': 'شاشة السيرفر'},
          'protocol': 1,
        }),
      );
    } else if (path == '/api/v1/kiosk/exit') {
      kioskCommands++;
      if (!inKiosk) {
        r.response.statusCode = 409;
      } else {
        inKiosk = false;
        r.response.headers.contentType = ContentType.json;
        r.response.write(jsonEncode(<String, dynamic>{'exited': true}));
      }
    } else if (path == '/api/v1/live/start') {
      liveSession = j['sessionId'] as String?;
      liveKind = j['kind'] as String?;
      r.response.headers.contentType = ContentType.json;
      r.response.write(
        jsonEncode(<String, dynamic>{
          'sessionId': liveSession,
          'accepted': true,
          'answer': <String, dynamic>{
            'type': 'answer',
            'sdp': 'v=0\r\no=- 0 0 IN IP4 127.0.0.1\r\ns=-\r\n',
          },
        }),
      );
      _broadcast(<String, dynamic>{
        'type': 'live.started',
        'sessionId': liveSession,
      });
    } else if (path == '/api/v1/live/stop') {
      liveSession = null;
      r.response.headers.contentType = ContentType.json;
      r.response.write(jsonEncode(<String, dynamic>{'stopped': true}));
      _broadcast(<String, dynamic>{'type': 'live.stopped'});
    } else if (path == '/api/v1/brightness') {
      brightness = ((j['percent'] as num?)?.toInt() ?? 60).clamp(10, 100);
      r.response.headers.contentType = ContentType.json;
      r.response.write(jsonEncode(<String, dynamic>{'brightness': brightness}));
    } else if (path == '/api/v1/display') {
      headerVisible = (j['headerVisible'] as bool?) ?? headerVisible;
      r.response.headers.contentType = ContentType.json;
      r.response.write(
        jsonEncode(<String, dynamic>{'headerVisible': headerVisible}),
      );
    } else if (path == '/api/v1/brand') {
      brandName = (j['name'] as String?) ?? brandName;
      final String? logo = j['logoFile'] as String?;
      if (logo != null && logo.isNotEmpty) brandLogoFile = logo;
      r.response.headers.contentType = ContentType.json;
      r.response.write(jsonEncode(<String, dynamic>{'ok': true}));
    } else if (path == '/api/v1/ticker') {
      ticker = j;
      r.response.headers.contentType = ContentType.json;
      r.response.write(jsonEncode(<String, dynamic>{'ok': true}));
    } else if (path == '/api/v1/space/check') {
      final int bytes = (j['bytes'] as num?)?.toInt() ?? 0;
      final bool room = bytes < freeBytes;
      r.response.statusCode = room ? 200 : 409;
      r.response.headers.contentType = ContentType.json;
      r.response.write(
        jsonEncode(<String, dynamic>{
          'ok': room,
          'freeBytes': room ? 3435973836 : 1000,
          'error': room ? '' : 'المساحة على الفلاشة مش كافية للمحتوى الجديد.',
        }),
      );
    } else if (path == '/api/v1/playlist' && r.method == 'GET') {
      r.response.headers.contentType = ContentType.json;
      r.response.write(jsonEncode(<String, dynamic>{'playlist': playlist}));
    } else if (path == '/api/v1/media' && r.method == 'GET') {
      r.response.headers.contentType = ContentType.json;
      r.response.write(
        jsonEncode(<String, dynamic>{
          'usbPresent': usbPresent,
          'freeBytes': freeBytes,
          'totalBytes': totalBytes,
          if (storageMode != null) 'storageMode': storageMode,
          'media': uploaded
              .map(
                (String n) => <String, dynamic>{
                  'file': n,
                  'bytes': 10,
                  'kind': n.endsWith('.mp4') ? 'video' : 'image',
                },
              )
              .toList(),
        }),
      );
    } else if (path == '/api/v1/apply') {
      final int revision = (j['revision'] as num?)?.toInt() ?? 0;
      r.response.headers.contentType = ContentType.json;
      final String? own = applyError;
      if (own != null) {
        r.response.statusCode = 400;
        r.response.write(jsonEncode(<String, dynamic>{'error': own}));
      } else if (revision < applied ||
          (strictRevision && revision == applied)) {
        r.response.statusCode = 409;
        r.response.write(
          jsonEncode(<String, dynamic>{
            'error': 'نسخة مش أحدث من اللي على الشاشة',
            'fix': 'ابعت نسخة برقم revision أكبر من $applied',
            'revision': applied,
          }),
        );
      } else {
        applied = revision;
        if (!ignoreApply) playlist = j;
        r.response.write(
          jsonEncode(<String, dynamic>{
            'playlistId': j['playlistId'],
            'applied': (j['images'] as List?)?.length ?? 0,
          }),
        );
      }
    } else if (path == '/api/v1/status') {
      r.response.headers.contentType = ContentType.json;
      r.response.write(
        jsonEncode(<String, dynamic>{
          'mode': 'both',
          'playing': true,
          'nowTitle': 'منتج-1.png',
          'usbPresent': usbPresent,
          'usbFreeBytes': freeBytes,
          'usbTotalBytes': totalBytes,
          if (storageMode != null) 'storageMode': storageMode,
          'brightness': brightness,
          'callId': ringingId,
        }),
      );
    } else if (path == '/api/v1/call') {
      if (refuseCalls) {
        r.response.statusCode = 503;
        r.response.headers.contentType = ContentType.json;
        r.response.write(
          jsonEncode(<String, dynamic>{'error': 'الشاشة مش متوصلة'}),
        );
        await r.response.close();
        return;
      }
      _n++;
      final Map<String, dynamic> call = <String, dynamic>{
        'id': 'call-$_n',
        'from': j['from'],
        'role': j['role'],
        'timeoutSec': j['timeoutSec'],
        'answeredBy': '',
      };
      _calls.add('call-$_n');
      ringingId = 'call-$_n';
      lastCallFrom = j['from'] as String?;
      _broadcast(<String, dynamic>{'type': 'call.ringing', 'call': call});
      r.response.headers.contentType = ContentType.json;
      r.response.write(jsonEncode(<String, dynamic>{'call': call}));
    } else {
      final RegExpMatch? m = RegExp(r'^/api/v1/call/([^/]+)/answer$')
          .firstMatch(path);
      final RegExpMatch? stop = RegExp(r'^/api/v1/call/([^/]+)/cancel$')
          .firstMatch(path);
      if (stop != null && _calls.contains(stop.group(1))) {
        cancelled.add(stop.group(1)!);
        if (ringingId == stop.group(1)) ringingId = null;
        _broadcast(<String, dynamic>{
          'type': 'call.ended',
          'call': <String, dynamic>{
            'id': stop.group(1),
            'from': 'أحمد',
            'role': 'manager',
            'timeoutSec': 45,
            'answeredBy': '',
          },
        });
        r.response.headers.contentType = ContentType.json;
        r.response.write(jsonEncode(<String, dynamic>{'ok': true}));
      } else if (m == null || !_calls.contains(m.group(1))) {
        r.response.statusCode = 404;
      } else {
        lastAnsweredBy = m.group(1);
        if (ringingId == m.group(1)) ringingId = null;
        lastAnsweredRole = j['by'] as String?;
        _broadcast(<String, dynamic>{
          'type': 'call.ended',
          'call': <String, dynamic>{
            'id': m.group(1),
            'from': 'أحمد',
            'role': 'manager',
            'timeoutSec': 45,
            'answeredBy': 'manager',
          },
        });
        r.response.headers.contentType = ContentType.json;
        r.response.write(jsonEncode(<String, dynamic>{'ok': true}));
      }
    }
    await r.response.close();
  }

  void _broadcast(Map<String, dynamic> j) {
    for (final WebSocket ws in _sockets) {
      ws.add(jsonEncode(j));
    }
  }

  Future<void> stop() async {
    for (final WebSocket ws in _sockets) {
      await ws.close();
    }
    await _http.close(force: true);
    _udp.close();
  }
}
