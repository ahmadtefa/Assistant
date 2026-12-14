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
  ///
  /// The screen writes its own line in Arabic, with the fix beside it. Its
  /// words are about the thing that was actually refused, so they win over the
  /// general line for the status code.
  String get message {
    final String? c = custom;
    if (c != null) return c;
    final String fromScreen = _screenLine();
    if (fromScreen.isNotEmpty) return fromScreen;
    switch (statusCode) {
      case 401:
        return 'الشاشة عايزة ربط من جديد. اكتب كود الربط اللي بيظهر عليها.';
      case 403:
        return 'كود الـPIN غلط. الكود اللي على الشاشة بيتغير، اقراه تاني.';
      case 404:
        return 'الشاشة مش لاقية $about. التأكد إن برنامج الشاشة شغال.';
      case 409:
        // Two different things answer 409: a call already answered, and a
        // show whose revision the screen has passed. Saying «الاستدعاء» to
        // someone sending a show sends him looking in the wrong place.
        if (about.contains('apply') || about.contains('playlist')) {
          return 'الشاشة عندها عرض أحدث. البرنامج بياخد رقمها ويبعت النسخة '
              'الجديدة برقم أكبر لوحده، فابعت تاني مرة.';
        }
        return 'الاستدعاء ده اترد عليه خلاص.';
      case 429:
        return 'طلبات كتير ورا بعض. الانتظار شوية وإعادة المحاولة.';
      case 0:
        return 'العنوان ده مش على الشبكة الداخلية. البرنامج بيتكلم مع أجهزة '
            'الشبكة الداخلية بس، من غير إنترنت.';
      case 400:
        return 'الشاشة رفضت العرض (400) من غير ما تكتب السبب. ابعت تاني، '
            'ولو رفض تاني ابعت صورة الشاشة للدعم.';
      default:
        return 'الشاشة رفضت الطلب ($statusCode). التأكد إن برنامج الشاشة '
            'شغال على نفس الشبكة الداخلية.';
    }
  }

  /// The words the screen sent back, or an empty line when it sent none.
  String _screenLine() {
    try {
      final Object? decoded = jsonDecode(body);
      if (decoded is! Map) return '';
      final String error = (decoded['error'] as String?)?.trim() ?? '';
      final String fix = (decoded['fix'] as String?)?.trim() ?? '';
      if (error.isEmpty && fix.isEmpty) return '';
      if (error.isEmpty) return fix;
      if (fix.isEmpty) return error;
      return '$error — $fix';
    } catch (_) {
      return '';
    }
  }

  @override
  String toString() => 'TvError($statusCode) $body';
}

/// The revision the screen is on, read out of a refusal that names it.
///
/// The screen answers a send that carries an old number with the number it
/// has, so the office program can send the same show again with a newer one
/// instead of asking the person to understand any of it.
int? revisionFromErrorBody(String body) {
  try {
    final Object? decoded = jsonDecode(body);
    if (decoded is Map) {
      for (final String key in <String>[
        'revision',
        'current',
        'currentRevision',
        'applied',
        'appliedRevision',
      ]) {
        final Object? value = decoded[key];
        if (value is num) return value.toInt();
      }
    }
  } catch (_) {}
  // Some screens put the number in the words: "revision الحالي 2".
  final RegExpMatch? named = RegExp(
    r'revision[^0-9]{0,24}(\d+)',
    caseSensitive: false,
  ).firstMatch(body);
  if (named != null) return int.tryParse(named.group(1)!);
  return null;
}

/// The answer to a room check before a send.
class TvSpace {
  TvSpace({
    required this.ok,
    this.freeBytes = 0,
    this.error = '',
    this.storageMode = '',
  });

  final bool ok;
  final int freeBytes;
  final String error;

  /// Where the screen checked for room: `flash`, `internal`, `none`.
  final String storageMode;
}

/// What is on the screen's stick right now.
class TvMediaList {
  TvMediaList({
    this.usbPresent = false,
    this.freeBytes = 0,
    this.totalBytes = 0,
    this.files = const <String>[],
    this.storageMode = '',
    this.storageReason = '',
  });

  final bool usbPresent;
  final int freeBytes;
  final int totalBytes;
  final List<String> files;

  /// Where the screen keeps its files: `flash`, `internal`, `none`, or empty
  /// when the screen did not say. A screen that plays from its own memory
  /// still answers `usbPresent: false`, so that flag alone is not «no storage».
  final String storageMode;

  /// The screen's own Arabic words for why it has nowhere to keep files, when
  /// it says so. Shown only when [storageMode] is `none`.
  final String storageReason;

  String get line =>
      storageLine(storageMode, freeBytes, totalBytes, reason: storageReason);

  static TvMediaList fromJson(Object? raw) {
    if (raw is! Map) return TvMediaList();
    final Object? media = raw['media'];
    final List<String> names = <String>[];
    if (media is List) {
      for (final Object? one in media) {
        if (one is Map && one['file'] is String)
          names.add(one['file'] as String);
      }
    }
    final bool usb = (raw['usbPresent'] as bool?) ?? false;
    final int free =
        (raw['freeBytes'] as num?)?.toInt() ??
        (raw['usbFreeBytes'] as num?)?.toInt() ??
        0;
    final int total =
        (raw['totalBytes'] as num?)?.toInt() ??
        (raw['usbTotalBytes'] as num?)?.toInt() ??
        0;
    return TvMediaList(
      usbPresent: usb,
      freeBytes: free,
      totalBytes: total,
      files: names,
      storageMode: storageModeFrom(raw, usb: usb, free: free, total: total),
      storageReason: (raw['storageReason'] as String?) ?? '',
    );
  }
}

/// Where a screen keeps its files, in the screen's own words when it says so,
/// and worked out from what it does say when it does not.
///
/// A screen that plays from its own memory answers `usbPresent: false` and
/// still has room, and reading that as «no storage» stopped the office from
/// sending at all.
String storageModeFrom(
  Object? raw, {
  required bool usb,
  required int free,
  required int total,
}) {
  if (raw is Map) {
    final String said =
        ((raw['storageMode'] as String?) ?? '').trim().toLowerCase();
    if (said == 'flash' || said == 'internal' || said == 'none') return said;
  }
  if (usb) return 'flash';
  if (free > 0 || total > 0) return 'internal';
  return '';
}

/// The one line about storage, in every place that shows it.
String storageLine(String mode, int free, int total, {String reason = ''}) {
  final String room = free > 0
      ? '، فاضي ${(free / (1024 * 1024 * 1024)).toStringAsFixed(1)} جيجا'
      : '';
  switch (mode) {
    case 'flash':
      return total <= 0 ? 'الفلاشة راكبة.' : 'الفلاشة راكبة$room.';
    case 'internal':
      return 'الشاشة بتحفظ على الذاكرة الداخلية (مفيش فلاشة)$room.';
    case 'none':
      // The screen's own words when it gave a reason, so the line says what it
      // actually found instead of a guess.
      return reason.isNotEmpty
          ? reason
          : 'الشاشة مش لاقية مكان تحفظ فيه. ركّب فلاشة في الشاشة وبعدها ابعت.';
    default:
      return 'الشاشة مش قالت بتحفظ فين$room. جرّب تبعت؛ لو رفضت هيقول السبب.';
  }
}

/// What the screen is doing right now: what it plays, whether the stick is in,
/// and how much room is left on it.
class TvScreenStatus {
  TvScreenStatus({
    this.playing = '',
    this.usbMounted = false,
    this.freeBytes = 0,
    this.totalBytes = 0,
    this.brightness = 0,
    this.storageMode = '',
    this.storageReason = '',
  });

  final String playing;
  final bool usbMounted;
  final int freeBytes;
  final int totalBytes;

  /// Where the screen keeps its files: `flash`, `internal`, `none`, or empty
  /// when the screen did not say.
  final String storageMode;

  /// The screen's own Arabic words for why it has nowhere to keep files, when
  /// it says so. Shown only when [storageMode] is `none`.
  final String storageReason;

  /// The screen's own brightness, 10..100, or 0 when it does not say.
  final int brightness;

  bool get lowSpace =>
      totalBytes > 0 && freeBytes > 0 && freeBytes < totalBytes * 0.1;

  /// The line under the send button: where the screen keeps its files and how
  /// much room is left there.
  String get line =>
      storageLine(storageMode, freeBytes, totalBytes, reason: storageReason);

  /// Whether the screen says it has nowhere to keep a show. Only the screen
  /// saying so counts: a missing stick on a screen that uses its own memory is
  /// still storage.
  bool get hasStorage => storageMode != 'none';

  static TvScreenStatus fromJson(Object? raw) {
    if (raw is! Map) return TvScreenStatus();
    // The screen answers flat: usbPresent, usbFreeBytes, usbTotalBytes, and
    // what it plays now.
    final String playing =
        (raw['nowTitle'] as String?) ?? (raw['status'] as String?) ?? '';
    final bool usb = (raw['usbPresent'] as bool?) ?? false;
    final int free =
        (raw['usbFreeBytes'] as num?)?.toInt() ??
        (raw['freeBytes'] as num?)?.toInt() ??
        0;
    final int total =
        (raw['usbTotalBytes'] as num?)?.toInt() ??
        (raw['totalBytes'] as num?)?.toInt() ??
        0;
    return TvScreenStatus(
      playing: playing,
      usbMounted: usb,
      freeBytes: free,
      totalBytes: total,
      brightness: (raw['brightness'] as num?)?.toInt() ?? 0,
      storageMode: storageModeFrom(raw, usb: usb, free: free, total: total),
      storageReason: (raw['storageReason'] as String?) ?? '',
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
    final Map<String, dynamic> j = await _post(
      '/api/v1/pair',
      <String, dynamic>{'pin': pin, 'client': client, 'name': name},
      withToken: false,
    );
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
    final Map<String, dynamic> j = await _post(
      '/api/v1/call',
      <String, dynamic>{'from': from, 'role': role, 'timeoutSec': timeoutSec},
    );
    final TvCall? c = TvCall.fromJson(j['call'] ?? j);
    if (c == null) throw TvError(0, 'no call id', about: 'الاستدعاء');
    return c;
  }

  /// Ends a call on the screen: the secretary is busy, or the time ran out.
  Future<void> cancel(String callId) async {
    await _post('/api/v1/call/$callId/cancel', <String, dynamic>{
      'callId': callId,
    });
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
  Future<Map<String, dynamic>> liveStart({
    required String sessionId,
    required String title,
    required String from,
    required Map<String, dynamic> offer,
  }) async {
    final Map<String, dynamic> j = await _post(
      '/api/v1/live/start',
      <String, dynamic>{
        'sessionId': sessionId,
        'kind': 'webrtc',
        'title': title,
        'from': from,
        'offer': offer,
      },
    );
    final Object? answer = j['answer'];
    if (answer is! Map || (j['accepted'] as bool?) == false) {
      throw TvError(
        409,
        'live refused',
        custom: (j['error'] as String?)?.isNotEmpty == true
            ? j['error'] as String
            : 'الشاشة ما ردتش على البث. جرب تاني، ولو كرر، اتأكد إن '
                  'برنامج الشاشة شغال على نفس الشبكة الداخلية.',
      );
    }
    return Map<String, dynamic>.from(answer);
  }

  /// Ends the live stream and puts the show back as it was.
  Future<void> liveStop() => _post('/api/v1/live/stop', <String, dynamic>{});

  /// How long one file may take to reach the screen.
  ///
  /// A video crosses the office Wi-Fi and the screen writes it on its own stick
  /// before it answers, which is minutes of work rather than the seconds a
  /// request takes. Waiting six seconds for it is what made a video stop
  /// halfway and never finish.
  static const Duration uploadTimeout = Duration(minutes: 10);

  /// How much of a file goes into the socket at once. A whole video in one
  /// write fills the socket and the screen's buffer, and the screen stops
  /// reading while it writes to the stick, so the write is cut into slices.
  static const int uploadSlice = 256 * 1024;

  /// Sends one file to the screen, which writes it on the stick. The name
  /// travels in the query, the bytes are the body, and [onProgress] says how
  /// much of it has gone so the office can see the send moving.
  Future<void> uploadMedia(
    String name,
    List<int> bytes, {
    void Function(double fraction)? onProgress,
  }) async {
    _requireLocal();
    final HttpClient c = HttpClient()
      ..connectionTimeout = _timeout
      ..idleTimeout = uploadTimeout;
    try {
      final HttpClientRequest r = await c.postUrl(
        // The name goes in the query percent-encoded by hand. A name with a
        // space becomes %20 and not a plus sign, which a screen that does not
        // read a plus as a space would keep as part of the file's name, and
        // then the show would point at a file the screen never got.
        Uri.parse(
          '${screen.baseUrl}/api/v1/upload?file=${Uri.encodeComponent(name)}',
        ),
      );
      r.headers.contentType = ContentType.binary;
      r.headers.contentLength = bytes.length;
      _auth(r);
      int sent = 0;
      while (sent < bytes.length) {
        final int end = sent + uploadSlice < bytes.length
            ? sent + uploadSlice
            : bytes.length;
        r.add(bytes.sublist(sent, end));
        await r.flush();
        sent = end;
        if (onProgress != null && bytes.isNotEmpty) {
          onProgress(sent / bytes.length);
        }
      }
      await _read(r, 'الملف', timeout: uploadTimeout);
    } finally {
      c.close(force: true);
    }
  }

  /// The numbers the screen reads from its own machine: frames, memory, the
  /// stick and what is playing now.
  Future<Map<String, dynamic>> diagnostics() async {
    final Map<String, dynamic> j = await _get('/api/v1/diagnostics');
    final Object? d = j['diagnostics'];
    return d is Map ? Map<String, dynamic>.from(d) : j;
  }

  /// Opens the same numbers on the TV for [seconds] (5 to 600), then the
  /// screen closes them by itself. Only the manager's pairing may ask.
  Future<void> showDiagnostics(int seconds) async {
    await _post('/api/v1/diagnostics/show', <String, dynamic>{
      'seconds': seconds.clamp(5, 600),
    });
  }

  /// The show the screen is playing now, read the same way it is written.
  Future<Map<String, dynamic>?> savedPlaylist() async {
    final Map<String, dynamic> j = await _get('/api/v1/playlist');
    final Object? p = j['playlist'];
    return p is Map ? Map<String, dynamic>.from(p) : null;
  }

  /// Every file on the screen's stick, with its size and kind.
  Future<TvMediaList> mediaList() async =>
      TvMediaList.fromJson(await _get('/api/v1/media'));

  /// Asks the screen whether the stick has room for what is about to be sent,
  /// so a send does not stop halfway through.
  Future<TvSpace> checkSpace(int bytes) async {
    try {
      final Map<String, dynamic> j = await _post(
        '/api/v1/space/check',
        <String, dynamic>{'bytes': bytes},
      );
      return TvSpace(
        ok: (j['ok'] as bool?) ?? true,
        freeBytes: (j['freeBytes'] as num?)?.toInt() ?? 0,
        error: (j['error'] as String?) ?? '',
        storageMode: ((j['storageMode'] as String?) ?? '').trim().toLowerCase(),
      );
    } on TvError catch (e) {
      if (e.statusCode != 409) rethrow;
      Map<String, dynamic> j = <String, dynamic>{};
      try {
        final Object? raw = jsonDecode(e.body);
        if (raw is Map) j = Map<String, dynamic>.from(raw);
      } catch (_) {}
      return TvSpace(
        ok: false,
        freeBytes: (j['freeBytes'] as num?)?.toInt() ?? 0,
        error: (j['error'] as String?)?.isNotEmpty == true
            ? j['error'] as String
            : 'المساحة على الفلاشة مش كافية. قلل عدد الملفات أو ركب فلاشة أكبر '
                  'وبعدها ابعت تاني.',
      );
    }
  }

  /// Sets the screen's brightness and answers with the value it settled on,
  /// which may be different when the request was outside what it allows.
  Future<int> setBrightness(int percent) async {
    final Map<String, dynamic> j = await _post(
      '/api/v1/brightness',
      <String, dynamic>{'percent': percent},
    );
    return (j['brightness'] as num?)?.toInt() ?? percent;
  }

  /// The scrolling line on the screen: on, its words, how fast it moves, which
  /// way, how it looks and where it sits.
  ///
  /// The screen reads this as a part update: a field left out keeps the value
  /// it already has, so a field is only sent when there is a value for it.
  /// Nothing is ever sent empty.
  Future<void> setTicker({
    required bool enabled,
    required String text,
    int? speed,
    String? direction,
    String? background,
    String? color,
    String? fontFamily,
    bool? bold,
    int? fontSize,
    double? x,
    double? y,
    double? width,
  }) {
    final Map<String, dynamic> body = <String, dynamic>{
      'enabled': enabled,
      'text': text,
      if (speed != null) 'speed': speed,
      if (direction != null && direction.isNotEmpty) 'direction': direction,
      if (background != null && background.isNotEmpty) 'background': background,
      if (color != null && color.isNotEmpty) 'color': color,
      if (fontFamily != null && fontFamily.isNotEmpty) 'fontFamily': fontFamily,
      if (bold != null) 'bold': bold,
      if (fontSize != null) 'fontSize': fontSize,
      if (x != null) 'x': x,
      if (y != null) 'y': y,
      if (width != null) 'width': width,
    };
    return _post('/api/v1/ticker', body);
  }

  /// Whether the screen shows its own top bar and status bar over the show.
  Future<bool> headerVisible() async {
    final Map<String, dynamic> j = await _get('/api/v1/display');
    return (j['headerVisible'] as bool?) ?? true;
  }

  /// Shows or hides the screen's own bars, so the show takes the whole screen.
  Future<void> setHeaderVisible(bool visible) =>
      _post('/api/v1/display', <String, dynamic>{'headerVisible': visible});

  /// The company's name and logo as the screen has them.
  Future<({String name, String logoFile})> brand() async {
    final Map<String, dynamic> j = await _get('/api/v1/brand');
    return (
      name: (j['name'] as String?) ?? '',
      logoFile: (j['logoFile'] as String?) ?? '',
    );
  }

  /// Changes the name, and the logo with it when there is a picture.
  Future<void> setBrand({String? name, String? logoFile}) =>
      _post('/api/v1/brand', <String, dynamic>{
        if (name != null) 'name': name,
        if (logoFile != null && logoFile.isNotEmpty) 'logoFile': logoFile,
      });

  /// Sends the picture itself. The name is the one the brand points at.
  Future<void> uploadBrandLogo(String fileName, List<int> bytes) async {
    _requireLocal();
    final HttpClient c = HttpClient()..connectionTimeout = _timeout;
    try {
      final HttpClientRequest r = await c.postUrl(
        Uri.parse('${screen.baseUrl}/api/v1/brand/logo')
            .replace(queryParameters: <String, String>{'file': fileName}),
      );
      r.headers.contentType = ContentType.binary;
      r.headers.contentLength = bytes.length;
      _auth(r);
      r.add(bytes);
      await _read(r, '/api/v1/brand/logo');
    } finally {
      c.close(force: true);
    }
  }

  /// Applies the manifest: what to show, in what shape, and the hours it
  /// plays. The files themselves go first, one by one.
  /// Hands the screen the show. The answer carries what it applied and what
  /// it wants the office to know, so it is returned instead of dropped.
  Future<Map<String, dynamic>> applyManifest(
    Map<String, dynamic> manifest,
  ) async => await _post('/api/v1/apply', manifest);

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
        throw TvError(
          409,
          e.body,
          custom: 'الشاشة مش في وضع الكشك. مفيش حاجة تتقفل.',
        );
      }
      rethrow;
    }
  }

  /// The screen's events: status, call.ringing, call.ended, playlist.applied,
  /// usb.changed.
  ///
  /// The stream closes when the screen drops the connection, so the caller
  /// knows to look for the screen again instead of waiting forever.
  ///
  /// [onOpen] runs once the socket is really open: only then is the screen
  /// reachable, so the caller's status follows the line, not the last send
  /// that happened to work.
  Stream<TvEvent> events({void Function()? onOpen}) {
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
        if (closed) {
          await socket!.close();
          return;
        }
        // A socket that stays quiet is closed by the router or by the screen's
        // own machine, and the program then reads a normal quiet line as a cut
        // one. A ping every twenty seconds keeps it open, the same rhythm the
        // screen keeps on its side.
        socket!.pingInterval = const Duration(seconds: 20);
        onOpen?.call();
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
      final HttpClientRequest r = await c.getUrl(
        Uri.parse('${screen.baseUrl}$path'),
      );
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
      final HttpClientRequest r = await c.postUrl(
        Uri.parse('${screen.baseUrl}$path'),
      );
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
    String path, {
    Duration? timeout,
  }) async {
    final HttpClientResponse res = await r.close().timeout(timeout ?? _timeout);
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
