import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'tv_screen.dart';

/// A request the screen refused, with the line the office program shows.
class TvError implements Exception {
  TvError(this.statusCode, this.body, {this.about = '', this.custom});

  final int statusCode;
  final String body;
  final String about;

  /// A line written for this one request, when the general line for the
  /// status code would say the wrong thing.
  final String? custom;

  /// What happened and what to do about it, in one line.
  String get message {
    final String? c = custom;
    if (c != null) return c;
    switch (statusCode) {
      case 401:
        return 'الشاشة مش عارفة الجهاز ده. الاقتران بكود الـPIN من جديد.';
      case 403:
        return 'كود الـPIN غلط. الكود اللي على الشاشة بيتغير، اقراه تاني.';
      case 404:
        return 'الشاشة مش لاقية $about. التأكد إن برنامج الشاشة شغال.';
      case 409:
        return 'الاستدعاء ده اترد عليه خلاص.';
      case 429:
        return 'طلبات كتير ورا بعض. الانتظار شوية وإعادة المحاولة.';
      case 0:
        return 'العنوان ده مش على الشبكة الداخلية. البرنامج بيتكلم مع أجهزة '
            'الشبكة الداخلية بس، من غير إنترنت.';
      default:
        return 'الشاشة رفضت الطلب ($statusCode). التأكد إن برنامج الشاشة '
            'شغال على نفس الشبكة الداخلية.';
    }
  }

  @override
  String toString() => 'TvError($statusCode) $body';
}

/// What the screen is doing right now: what it plays, whether the stick is in,
/// and how much room is left on it.
class TvScreenStatus {
  TvScreenStatus({
    this.playing = '',
    this.usbMounted = false,
    this.freeBytes = 0,
    this.totalBytes = 0,
  });

  final String playing;
  final bool usbMounted;
  final int freeBytes;
  final int totalBytes;

  bool get lowSpace =>
      totalBytes > 0 && freeBytes > 0 && freeBytes < totalBytes * 0.1;

  /// The line under the send button: the stick and the room left on it.
  String get line {
    if (!usbMounted) {
      return 'الفلاشة مش راكبة في الشاشة. ركبها وبعدها ابعت.';
    }
    if (totalBytes <= 0) return 'الفلاشة راكبة.';
    return 'الفلاشة راكبة، فاضي ${_gb(freeBytes)} من ${_gb(totalBytes)}.';
  }

  static String _gb(int bytes) =>
      '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} جيجا';

  static TvScreenStatus fromJson(Object? raw) {
    if (raw is! Map) return TvScreenStatus();
    final Object? usb = raw['usb'];
    final Map<dynamic, dynamic> u = usb is Map ? usb : const <dynamic, dynamic>{};
    return TvScreenStatus(
      playing: (raw['status'] as String?) ?? '',
      usbMounted: (u['mounted'] as bool?) ?? false,
      freeBytes: (u['freeBytes'] as num?)?.toInt() ?? 0,
      totalBytes: (u['totalBytes'] as num?)?.toInt() ?? 0,
    );
  }
}

/// One bell call on a reception screen.
class TvCall {
  TvCall({
    required this.id,
    this.from = '',
    this.role = '',
    this.timeoutSec = 45,
    this.answeredBy = '',
  });

  final String id;
  final String from;
  final String role;
  final int timeoutSec;
  final String answeredBy;

  bool get isAnswered => answeredBy.isNotEmpty;

  static TvCall? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final Map<String, dynamic> j = Map<String, dynamic>.from(raw);
    final String id = (j['id'] as String?) ?? '';
    if (id.isEmpty) return null;
    return TvCall(
      id: id,
      from: (j['from'] as String?) ?? '',
      role: (j['role'] as String?) ?? '',
      timeoutSec: (j['timeoutSec'] as num?)?.toInt() ?? 45,
      answeredBy: (j['answeredBy'] as String?) ?? '',
    );
  }
}

/// One event from the screen's WebSocket.
class TvEvent {
  TvEvent(this.type, this.call, this.raw);

  final String type;
  final TvCall? call;
  final Map<String, dynamic> raw;

  static TvEvent? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final Map<String, dynamic> j = Map<String, dynamic>.from(raw);
    final String type = (j['type'] as String?) ?? '';
    if (type.isEmpty) return null;
    return TvEvent(type, TvCall.fromJson(j['call']), j);
  }
}

/// Talks to one reception screen: pair once, then call and answer.
class TvClient {
  TvClient({
    required this.screen,
    this.token,
    Duration timeout = const Duration(seconds: 6),
  }) : _timeout = timeout;

  final TvScreen screen;
  String? token;
  final Duration _timeout;

  /// The single pairing step: the screen shows a six digit PIN, this trades it
  /// for a token that every later request carries.
  Future<String> pair({
    required String pin,
    required String client,
    required String name,
  }) async {
    final Map<String, dynamic> j = await _post('/api/v1/pair', <String, dynamic>{
      'pin': pin,
      'client': client,
      'name': name,
    }, withToken: false);
    final String t = (j['token'] as String?) ?? '';
    if (t.isEmpty) {
      throw TvError(0, 'no token', about: 'الاقتران');
    }
    token = t;
    return t;
  }

  Future<Map<String, dynamic>> info() => _get('/api/v1/info');

  Future<Map<String, dynamic>> status() => _get('/api/v1/status');

  Future<TvCall> call({
    required String from,
    required String role,
    int timeoutSec = 45,
  }) async {
    final Map<String, dynamic> j =
        await _post('/api/v1/call', <String, dynamic>{
      'from': from,
      'role': role,
      'timeoutSec': timeoutSec,
    });
    final TvCall? c = TvCall.fromJson(j['call'] ?? j);
    if (c == null) throw TvError(0, 'no call id', about: 'الاستدعاء');
    return c;
  }

  Future<void> answer(String callId, {String by = ''}) async {
    await _post('/api/v1/call/$callId/answer', <String, dynamic>{
      if (by.isNotEmpty) 'by': by,
    });
  }

  /// Starts a live stream to the screen: this side makes the offer, the screen
  /// answers with its own, and the picture travels between them on the office
  /// network with a small delay. The screen shows it in the video part of its
  /// show, under the layout named `live`.
  Future<String> liveStart({
    required String sessionId,
    required String kind,
    required String title,
    required String from,
    required String offer,
  }) async {
    final Map<String, dynamic> j =
        await _post('/api/v1/live/start', <String, dynamic>{
      'sessionId': sessionId,
      'kind': kind,
      'title': title,
      'from': from,
      'offer': offer,
    });
    final String answer = (j['answer'] as String?) ?? '';
    if (answer.isEmpty) {
      throw TvError(0, 'no answer',
          custom: 'الشاشة ما ردتش على البث. جرب تاني، ولو كرر، اتأكد إن '
              'برنامج الشاشة شغال على نفس الشبكة الداخلية.');
    }
    return answer;
  }

  /// Ends the live stream and puts the show back as it was.
  Future<void> liveStop(String sessionId) =>
      _post('/api/v1/live/stop', <String, dynamic>{'sessionId': sessionId});

  /// Sends one file to the screen, which writes it on the stick.
  Future<void> uploadMedia(String name, List<int> bytes) async {
    _requireLocal();
    final HttpClient c = HttpClient()..connectionTimeout = _timeout;
    try {
      final HttpClientRequest r =
          await c.postUrl(Uri.parse('${screen.baseUrl}/api/v1/media'));
      r.headers.set('X-Kayan-Name', name);
      r.headers.contentType = ContentType.binary;
      _auth(r);
      r.add(bytes);
      await _read(r, 'الملف');
    } finally {
      c.close(force: true);
    }
  }

  /// Tells the screen what to show and in what shape. The files themselves go
  /// first, one by one.
  Future<void> sendPlaylist(String layout, List<Map<String, dynamic>> items) async {
    await _post('/api/v1/playlist', <String, dynamic>{
      'layout': layout,
      'items': items,
    });
  }

  /// What the screen is doing and what is on its stick.
  Future<TvScreenStatus> screenStatus() async =>
      TvScreenStatus.fromJson(await _get('/api/v1/status'));

  /// Lets the screen out of kiosk mode.
  ///
  /// The exit password was already checked in the office program, so the
  /// screen runs the command without asking anybody: no PIN, no prompt on the
  /// screen, no local setting on the screen either.
  Future<void> exitKiosk() async {
    try {
      await _post('/api/v1/kiosk/exit', <String, dynamic>{});
    } on TvError catch (e) {
      if (e.statusCode == 409) {
        throw TvError(409, e.body,
            custom: 'الشاشة مش في وضع الكشك. مفيش حاجة تتقفل.');
      }
      rethrow;
    }
  }

  /// The screen's events: status, call.ringing, call.ended, playlist.applied,
  /// usb.changed.
  ///
  /// The stream closes when the screen drops the connection, so the caller
  /// knows to look for the screen again instead of waiting forever.
  Stream<TvEvent> events() {
    final StreamController<TvEvent> out = StreamController<TvEvent>();
    WebSocket? socket;
    bool closed = false;
    Future<void> open() async {
      try {
        _requireLocal();
        final String? t = token;
        socket = await WebSocket.connect(
          screen.wsUrl,
          headers: t == null || t.isEmpty
              ? null
              : <String, dynamic>{'Authorization': 'Bearer $t'},
        ).timeout(_timeout);
        socket!.listen(
          (Object? data) {
            try {
              final TvEvent? e = TvEvent.fromJson(jsonDecode('$data'));
              if (e != null && !closed) out.add(e);
            } catch (_) {
              // A packet this version does not know is skipped, not fatal.
            }
          },
          onDone: () {
            if (!closed) out.close();
          },
          onError: (Object _) {
            if (!closed) out.close();
          },
        );
      } catch (e) {
        if (!closed) {
          out.addError(e);
          await out.close();
        }
      }
    }

    out.onCancel = () async {
      closed = true;
      await socket?.close();
    };
    unawaited(open());
    return out.stream;
  }

  /// Refuses anything that is not on the office network, before it is sent.
  void _requireLocal() {
    if (!screen.isLocal) {
      throw TvError(0, 'not local: ${screen.ip}', about: 'عنوان الشاشة');
    }
  }

  Future<Map<String, dynamic>> _get(String path) async {
    _requireLocal();
    final HttpClient c = HttpClient()..connectionTimeout = _timeout;
    try {
      final HttpClientRequest r = await c.getUrl(Uri.parse('${screen.baseUrl}$path'));
      _auth(r);
      return await _read(r, path);
    } finally {
      c.close(force: true);
    }
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body, {
    bool withToken = true,
  }) async {
    _requireLocal();
    final HttpClient c = HttpClient()..connectionTimeout = _timeout;
    try {
      final HttpClientRequest r =
          await c.postUrl(Uri.parse('${screen.baseUrl}$path'));
      r.headers.contentType = ContentType.json;
      if (withToken) _auth(r);
      r.write(jsonEncode(body));
      return await _read(r, path);
    } finally {
      c.close(force: true);
    }
  }

  void _auth(HttpClientRequest r) {
    final String? t = token;
    if (t != null && t.isNotEmpty) r.headers.set('Authorization', 'Bearer $t');
  }

  Future<Map<String, dynamic>> _read(
    HttpClientRequest r,
    String path,
  ) async {
    final HttpClientResponse res = await r.close().timeout(_timeout);
    final String text = await res.transform(utf8.decoder).join();
    if (res.statusCode >= 400) {
      throw TvError(res.statusCode, text, about: path);
    }
    if (text.isEmpty) return <String, dynamic>{};
    final Object? decoded = jsonDecode(text);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    return <String, dynamic>{'value': decoded};
  }
}
