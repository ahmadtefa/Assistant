import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../presentation/playlist.dart';
import 'tv_client.dart';
import 'tv_discovery.dart';
import 'tv_screen.dart';

/// What the office program knows about the bell on one reception screen.
enum TvCallState { idle, ringing, answered, missed }

/// Holds the reception screens this program found, the one it talks to, and
/// the state of the bell call on it.
///
/// The screen is a server on the office network; this is the client side that
/// the manager program and the secretary program both use.
class TvController extends ChangeNotifier {
  TvController({
    TvDiscovery? discovery,
    this.clientName = 'برنامج المكتب',
    this.role = 'manager',
  }) : discovery = discovery ?? TvDiscovery();

  final TvDiscovery discovery;
  final String clientName;
  final String role;

  TvClient? _client;
  TvCall? _call;
  TvScreenStatus? _status;
  String? _live;
  double? _uploadProgress;
  String? _uploadingFile;
  TvMediaList? _media;
  Map<String, dynamic>? _savedShow;
  TvCallState _state = TvCallState.idle;
  String? _problem;
  StreamSubscription<TvEvent>? _events;

  List<TvScreen> get screens => discovery.screens.values.toList();

  TvScreen? get screen => _client?.screen;

  TvCall? get call => _call;

  TvCallState get callState => _state;

  /// The line shown to the person when something went wrong, with the cause
  /// and the fix in the same sentence.
  String? get problem => _problem;

  bool get isPaired => (_client?.token ?? '').isNotEmpty;

  /// The token the screen gave back. Stored by the caller, never shown.
  String? get token => _client?.token;

  Future<void> start({InternetAddress? target}) async {
    discovery.onChanged = notifyListeners;
    await discovery.start(target: target);
  }

  /// The screen's own status: what it plays, the stick, and the room left.
  TvScreenStatus? get screenStatus => _status;

  /// How far the file being sent has gone, 0..1, and which file it is.
  double? get uploadProgress => _uploadProgress;
  String? get uploadingFile => _uploadingFile;

  /// The files on the screen's stick right now.
  TvMediaList? get media => _media;

  /// The show the screen has saved and plays after a power cut too.
  Map<String, dynamic>? get savedShow => _savedShow;

  /// Reads the screen again: what it plays, what is on its stick, and the
  /// show it has saved, so the person sees all of it before sending.
  Future<void> refreshStatus() async {
    final TvClient? client = _client;
    if (client == null) return;
    try {
      _status = await client.screenStatus();
      _media = await client.mediaList();
      _savedShow = await client.savedPlaylist();
      notifyListeners();
    } catch (_) {
      // The card already says the screen is not answering; a status line is
      // not worth a second error.
    }
  }

  /// The live stream that is running, if one is.
  String? get liveSession => _live;

  /// Starts the live stream with an offer made here, and keeps the session so
  /// it can be stopped from the same tab.
  Future<Map<String, dynamic>?> startLive({
    required String sessionId,
    required String title,
    required Map<String, dynamic> offer,
  }) async {
    final TvClient? client = _client;
    if (client == null) {
      _problem = 'الشاشة مش مقترنة. الاقتران بكود الـPIN مرة واحدة.';
      notifyListeners();
      return null;
    }
    _problem = null;
    try {
      final Map<String, dynamic> answer = await client.liveStart(
        sessionId: sessionId,
        title: title,
        from: clientName,
        offer: offer,
      );
      _live = sessionId;
      notifyListeners();
      return answer;
    } on TvError catch (e) {
      _problem = e.message;
      notifyListeners();
      return null;
    } catch (_) {
      _problem = 'مش قادر أوصل للشاشة. التأكد إن برنامج الشاشة شغال على نفس '
          'الشبكة الداخلية، وبعدها إعادة المحاولة.';
      notifyListeners();
      return null;
    }
  }

  /// Ends the live stream.
  Future<void> stopLive() async {
    final TvClient? client = _client;
    final String? id = _live;
    if (client == null || id == null) return;
    _live = null;
    notifyListeners();
    try {
      await client.liveStop();
    } catch (_) {
      // The screen drops the stream by itself when the connection goes; the
      // line about the screen already tells the person.
    }
  }

  /// Sets the screen's brightness and keeps the value it settled on.
  Future<int?> setBrightness(int percent) async {
    final TvClient? client = _client;
    if (client == null) {
      _problem = 'الشاشة مش مقترنة. الاقتران بكود الـPIN مرة واحدة.';
      notifyListeners();
      return null;
    }
    _problem = null;
    try {
      final int settled = await client.setBrightness(percent);
      final TvScreenStatus? now = _status;
      if (now != null) {
        _status = TvScreenStatus(
          playing: now.playing,
          usbMounted: now.usbMounted,
          freeBytes: now.freeBytes,
          totalBytes: now.totalBytes,
          brightness: settled,
        );
      }
      notifyListeners();
      return settled;
    } on TvError catch (e) {
      _problem = e.message;
      notifyListeners();
      return null;
    } catch (_) {
      _problem = 'مش قادر أوصل للشاشة. التأكد إن برنامج الشاشة شغال على نفس '
          'الشبكة الداخلية، وبعدها إعادة المحاولة.';
      notifyListeners();
      return null;
    }
  }

  /// Puts the scrolling line on the screen right now, without sending the
  /// files again.
  Future<bool> setTicker({
    required bool enabled,
    required String text,
    int speed = 60,
  }) async {
    final TvClient? client = _client;
    if (client == null) {
      _problem = 'الشاشة مش مقترنة. الاقتران بكود الـPIN مرة واحدة.';
      notifyListeners();
      return false;
    }
    _problem = null;
    try {
      await client.setTicker(enabled: enabled, text: text, speed: speed);
      notifyListeners();
      return true;
    } on TvError catch (e) {
      _problem = e.message;
      notifyListeners();
      return false;
    } catch (_) {
      _problem = 'مش قادر أوصل للشاشة. التأكد إن برنامج الشاشة شغال على نفس '
          'الشبكة الداخلية، وبعدها إعادة المحاولة.';
      notifyListeners();
      return false;
    }
  }

  /// Sends the whole show: every file first, then the list and its shape.
  Future<bool> sendShow(
    Playlist show,
    Future<List<int>> Function(MediaItem) read, {
    List<ShowWindow> windows = const <ShowWindow>[],
    Ticker? ticker,
    Power? power,
  }) async {
    final TvClient? client = _client;
    if (client == null) {
      _problem = 'الشاشة مش مقترنة. الاقتران بكود الـPIN مرة واحدة.';
      notifyListeners();
      return false;
    }
    _problem = null;
    _uploadProgress = 0;
    _uploadingFile = null;
    notifyListeners();
    try {
      // The room check first: the screen refuses in the middle of a send when
      // the stick fills up, and half a show is worse than none.
      int total = 0;
      for (final MediaItem item in show.items) {
        total += await File(item.path).length();
      }
      final TvSpace room = await client.checkSpace(total);
      if (!room.ok) {
        _problem = room.error;
        notifyListeners();
        return false;
      }
      for (final MediaItem item in show.items) {
        await client.uploadMedia(item.name, await read(item));
      }
      await client.applyManifest(show.toManifest(
        playlistId: 'show-${DateTime.now().millisecondsSinceEpoch}',
        sentBy: clientName,
        windows: windows,
        ticker: ticker,
        power: power,
      ));
      _status = await client.screenStatus();
      _media = await client.mediaList();
      _savedShow = await client.savedPlaylist();
      _uploadProgress = null;
      _uploadingFile = null;
      notifyListeners();
      return true;
    } on TvError catch (e) {
      _problem = e.message;
      notifyListeners();
      return false;
    } catch (_) {
      _problem = 'مش قادر أوصل للشاشة. التأكد إن برنامج الشاشة شغال على نفس '
          'الشبكة الداخلية، وبعدها إعادة المحاولة.';
      notifyListeners();
      return false;
    }
  }

  /// Lets the screen out of kiosk mode. The password was checked by the
  /// caller, here in the office program; the screen runs it without asking.
  Future<bool> exitKiosk() async {
    final TvClient? client = _client;
    if (client == null) {
      _problem = 'الشاشة مش مقترنة. الاقتران بكود الـPIN مرة واحدة.';
      notifyListeners();
      return false;
    }
    _problem = null;
    try {
      await client.exitKiosk();
      notifyListeners();
      return true;
    } on TvError catch (e) {
      _problem = e.message;
      notifyListeners();
      return false;
    } catch (_) {
      _problem = 'مش قادر أوصل للشاشة. التأكد إن برنامج الشاشة شغال على نفس '
          'الشبكة الداخلية، وبعدها إعادة المحاولة.';
      notifyListeners();
      return false;
    }
  }

  /// Pairs with one screen once: the PIN is on the screen, and the token it
  /// returns is kept by the caller (never printed, never logged).
  Future<void> pair(TvScreen target, String pin, {String? token}) async {
    _problem = null;
    final TvClient client = TvClient(screen: target, token: token);
    try {
      final String t =
          token ?? await client.pair(pin: pin, client: role, name: clientName);
      client.token = t;
      _client = client;
      await _watch();
      notifyListeners();
    } on TvError catch (e) {
      _problem = e.message;
      notifyListeners();
      rethrow;
    } catch (e) {
      _problem = 'مش قادر أوصل للشاشة. التأكد إن برنامج الشاشة شغال على نفس '
          'الشبكة الداخلية، وبعدها إعادة المحاولة.';
      notifyListeners();
      rethrow;
    }
  }

  /// Rings the bell on the screen. The screen shows the red circle and stops
  /// the show until somebody answers or the timeout runs out.
  Future<void> ring({required String from, int timeoutSec = 45}) async {
    final TvClient? client = _client;
    if (client == null) {
      _problem = 'الشاشة مش مقترنة. الاقتران بكود الـPIN مرة واحدة.';
      notifyListeners();
      return;
    }
    _problem = null;
    try {
      _call = await client.call(from: from, role: role, timeoutSec: timeoutSec);
      _state = TvCallState.ringing;
      notifyListeners();
    } on TvError catch (e) {
      _problem = e.message;
      notifyListeners();
    }
  }

  /// Answers the call from this program, whichever program that is.
  Future<void> answer() async {
    final TvClient? client = _client;
    final TvCall? c = _call;
    if (client == null || c == null) return;
    try {
      await client.answer(c.id, by: role);
      _state = TvCallState.answered;
      notifyListeners();
    } on TvError catch (e) {
      _problem = e.message;
      notifyListeners();
    }
  }

  Future<void> _watch() async {
    final TvClient? client = _client;
    if (client == null) return;
    await _events?.cancel();
    _events = client.events().listen(
      (TvEvent e) {
        switch (e.type) {
          case 'call.ringing':
            final TvCall? c = e.call;
            if (c != null) {
              _call = c;
              _state = TvCallState.ringing;
              notifyListeners();
            }
            break;
          case 'upload.progress':
            final double? total = (e.raw['total'] as num?)?.toDouble();
            final double? got = (e.raw['received'] as num?)?.toDouble();
            _uploadingFile = e.raw['file'] as String?;
            if (total != null && total > 0 && got != null) {
              _uploadProgress = (got / total).clamp(0.0, 1.0);
              if (e.raw['done'] == true) _uploadProgress = 1;
            }
            notifyListeners();
            break;
          case 'playlist.applied':
            unawaited(refreshStatus());
            break;
          case 'call.ended':
            final TvCall? c = e.call;
            if (c != null) {
              _call = c;
              _state = c.isAnswered ? TvCallState.answered : TvCallState.missed;
              notifyListeners();
            }
            break;
          default:
            break;
        }
      },
      onError: (Object _) {
        _problem = 'الاتصال بالشاشة اتقطع. التأكد إن الشاشة شغالة على نفس '
            'الشبكة الداخلية.';
        notifyListeners();
      },
    );
  }

  @override
  void dispose() {
    _events?.cancel();
    discovery.stop();
    super.dispose();
  }
}
