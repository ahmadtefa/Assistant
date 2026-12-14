import 'dart:convert';
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../presentation/playlist.dart';
import 'tv_client.dart';
import 'tv_discovery.dart';
import 'tv_screen.dart';
import 'video_prep.dart';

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
    List<int>? reconnectSeconds,
  }) : discovery = discovery ?? TvDiscovery(),
       reconnectSeconds = reconnectSeconds ?? defaultReconnectSeconds;

  final TvDiscovery discovery;
  final String clientName;
  final String role;

  /// How long the program waits before opening the line again, then longer.
  final List<int> reconnectSeconds;

  static const List<int> defaultReconnectSeconds = <int>[2, 4, 8, 15];

  /// How many tries in a row have failed. One cut line is normal on an office
  /// network: the program opens it again quietly and says «جاري إعادة
  /// الاتصال» instead of telling the person the screen cannot be reached.
  int _failedTries = 0;
  bool _reconnecting = false;
  bool _preparing = false;

  /// True while the line is being opened again after a cut. The page shows
  /// this instead of the red line, so a blink on the network does not look
  /// like a screen that is gone.
  bool get reconnecting => _reconnecting && !_linkUp;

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
  DateTime? _lastOkAt;
  StreamSubscription<TvEvent>? _events;

  /// Whether the screen's event socket is open right now. The status follows
  /// this line, not the last send that happened to work: a program that cannot
  /// hear the screen is not connected to it.
  bool _linkUp = false;
  Timer? _reconnect;
  int _reconnectStep = 0;
  bool _disposed = false;

  List<TvScreen> get screens => discovery.screens.values.toList();

  /// Asks the screen what it is showing now, so a program that just connected
  /// starts from that and not from empty fields.
  Future<Map<String, dynamic>?> fetchSavedShow() async {
    final TvClient? client = _client;
    if (client == null || !isPaired) return null;
    try {
      _savedShow = await client.savedPlaylist();
      notifyListeners();
    } catch (_) {}
    return _savedShow;
  }

  TvScreen? get screen => _client?.screen;

  TvCall? get call => _call;

  TvCallState get callState => _state;

  /// The line shown to the person when something went wrong, with the cause
  /// and the fix in the same sentence.
  String? get problem => _problem;

  /// The last time the screen answered. A screen that has stopped answering
  /// keeps its old time, which is what tells the office since when it is out.
  DateTime? get lastOkAt => _lastOkAt;

  /// Whether the screen answered on the last try.
  bool get reachable => _problem == null && _client != null && _linkUp;

  /// Whether the line to the screen is open now. This is the real connection:
  /// it drops the moment the screen stops answering, before anything is sent.
  bool get connected => _linkUp && _client != null;

  bool get isPaired => (_client?.token ?? '').isNotEmpty;

  /// The token the screen gave back. Stored by the caller, never shown.
  String? get token => _client?.token;

  Future<void> start({InternetAddress? target}) async {
    discovery.onChanged = notifyListeners;
    discovery.onHeard = notifyListeners;
    await discovery.start(target: target);
  }

  /// Asks the network again right now.
  Future<void> rescan() async {
    discovery.rescan();
    notifyListeners();
  }

  /// This machine's own addresses on the office network, for the screen to
  /// show. When there are none, the machine is not on the network at all, and
  /// that is the first thing to fix.
  List<String> get localAddresses => discovery.localAddresses;

  /// How many answers came back on the discovery port, and where the last one
  /// came from. A network that never answers looks exactly like a screen that
  /// is not there, and this is the line that tells the two apart.
  int get heardCount => discovery.received;
  String? get lastHeardFrom => discovery.lastFrom;
  DateTime? get lastHeardAt => discovery.lastAt;

  /// Reads what the person typed into the address box.
  ///
  /// Accepts `192.168.1.20`, `192.168.1.20:47800`, or a full
  /// `http://192.168.1.20:47800/`. Returns null when it is not an address, so
  /// the screen can say so instead of trying something meaningless.
  static ({String ip, int port})? parseAddress(String text) =>
      parseScreenAddress(text);

  /// Talks to a screen at an address the person typed, with no discovery.
  ///
  /// Discovery is what a firewall and a network that isolates its clients both
  /// break, and the address is the answer that always works. The address is
  /// checked with one request to the screen itself, so a wrong address says so
  /// here instead of looking like a screen that is there.
  Future<TvScreen?> connectToAddress(String text) async {
    final ({String ip, int port})? address = parseAddress(text);
    if (address == null) {
      _problem =
          'العنوان مش مظبوط. اكتبه زي 192.168.1.20 أو 192.168.1.20:47800.';
      notifyListeners();
      return null;
    }
    if (!isLocalNetworkAddress(address.ip)) {
      _problem =
          'العنوان ${address.ip} مش على الشبكة الداخلية. البرنامج '
          'بيتكلم مع أجهزة الشبكة الداخلية بس.';
      notifyListeners();
      return null;
    }
    final TvScreen target = TvScreen(
      id: '${address.ip}:${address.port}',
      name: 'شاشة ${address.ip}',
      ip: address.ip,
      port: address.port,
    );
    final TvClient client = TvClient(screen: target);
    try {
      await client.info();
    } catch (_) {
      _problem =
          'مفيش رد من العنوان ده — اتأكد إن الجهاز على نفس الشبكة، '
          'وإن برنامج الشاشة شغال على ${address.ip}:${address.port}.';
      notifyListeners();
      return null;
    }
    discovery.add(target);
    _client = client;
    _problem = null;
    _lastOkAt = DateTime.now();
    // The socket the screen reports on has to be open for a screen reached by
    // its address as well, not only for one found by the search.
    await _watch();
    notifyListeners();
    return target;
  }

  /// The screen's own status: what it plays, the stick, and the room left.
  TvScreenStatus? get screenStatus => _status;

  /// How far the file being sent has gone, 0..1, and which file it is.
  double? get uploadProgress => _uploadProgress;

  /// True while a video is being made into the shape the screen plays, before
  /// anything is sent.
  bool get preparing => _preparing;

  /// One line after a send that carried videos: how many were converted and
  /// how many went as they were, so a refusal can be traced to the path.
  String? sendSummary;

  /// Lines the office should read about this send even when it worked: a video
  /// that had to go as it is because it could not be made lighter, and what
  /// the screen itself warned about.
  List<String> warnings = <String>[];

  /// Set by [cancelPrep] while a video is being made lighter.
  bool _cancelPrep = false;

  /// Stops the conversion that is running and leaves nothing half-written to
  /// send.
  void cancelPrep() {
    _cancelPrep = true;
    notifyListeners();
  }
  String? get uploadingFile => _uploadingFile;

  /// The files on the screen's stick right now.
  TvMediaList? get media => _media;

  /// The show the screen has saved and plays after a power cut too.
  Map<String, dynamic>? get savedShow => _savedShow;

  /// Reads the screen again: what it plays, what is on its stick, and the
  /// show it has saved, so the person sees all of it before sending.
  bool _checking = false;

  /// One quiet check that the screen is still there, for the watch that runs
  /// while the program is open. A second check while one is still in flight is
  /// skipped, so a slow network never piles requests on the screen.
  Future<bool> checkReachable() async {
    if (_checking) return _problem == null;
    final TvClient? client = _client;
    if (client == null || !isPaired) return false;
    _checking = true;
    try {
      // One small answer, not the whole list of files: the watch runs every
      // ten seconds and must not load the screen down.
      await client.info();
      _problem = null;
      _failedTries = 0;
      _lastOkAt = DateTime.now();
      notifyListeners();
      return true;
    } on TvError catch (e) {
      // The screen answered, so this is not a cut line: it is the screen's own
      // answer (a key it does not know, a request it refuses) and it is worth
      // showing as it is.
      _problem = e.message;
      notifyListeners();
      return false;
    } catch (_) {
      // No answer at all. One missed answer on an office network is normal, so
      // the line stays calm until three tries in a row have failed.
      _failedTries++;
      _problem = _failedTries >= 3
          ? 'مش قادر أوصل للشاشة بعد ثلاث محاولات. اتأكد إنها شغالة على نفس '
                'الشبكة، وإن كابل الشبكة أو الواي فاي شغال.'
          : null;
      notifyListeners();
      return false;
    } finally {
      _checking = false;
    }
  }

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
    _lastOkAt = DateTime.now();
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
      _problem =
          'مش قادر أوصل للشاشة. التأكد إن برنامج الشاشة شغال على نفس '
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
    _lastOkAt = DateTime.now();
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
      _problem =
          'مش قادر أوصل للشاشة. التأكد إن برنامج الشاشة شغال على نفس '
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
    TickerDirection direction = TickerDirection.rightToLeft,
    bool noBackground = false,
    int background = Ticker.defaultBackground,
    int textColor = Ticker.defaultTextColor,
    String fontFamily = Ticker.defaultFont,
    bool bold = false,
    int fontSize = 34,
    double x = 0.5,
    double y = 0.9,
    double width = 1.0,
  }) async {
    final TvClient? client = _client;
    if (client == null) {
      _problem = 'الشاشة مش مقترنة. الاقتران بكود الـPIN مرة واحدة.';
      notifyListeners();
      return false;
    }
    _problem = null;
    _lastOkAt = DateTime.now();
    final Ticker strip = Ticker(
      enabled: enabled,
      text: text,
      speed: speed,
      direction: direction,
      background: background,
      noBackground: noBackground,
      textColor: textColor,
      fontFamily: fontFamily,
      // The strip the program keeps has to carry the same weight it sends,
      // or the preview shows light words while the screen shows heavy ones.
      bold: bold,
      fontSize: fontSize,
      x: x,
      y: y,
      width: width,
    );
    try {
      await client.setTicker(
        enabled: enabled,
        text: text,
        speed: speed,
        direction: strip.wireDirection,
        background: strip.wireBackground,
        color: strip.wireColor,
        fontFamily: strip.wireFont,
        bold: bold,
        fontSize: fontSize,
        x: x,
        y: y,
        width: width,
      );
      notifyListeners();
      return true;
    } on TvError catch (e) {
      _problem = e.message;
      notifyListeners();
      return false;
    } catch (_) {
      _problem =
          'مش قادر أوصل للشاشة. التأكد إن برنامج الشاشة شغال على نفس '
          'الشبكة الداخلية، وبعدها إعادة المحاولة.';
      notifyListeners();
      return false;
    }
  }

  /// Shows or hides the screen's own top and status bars.
  Future<bool> setHeaderVisible(bool visible) async {
    final TvClient? client = _client;
    if (client == null) {
      _problem = 'الشاشة مش مقترنة. الاقتران بكود الـPIN مرة واحدة.';
      notifyListeners();
      return false;
    }
    _problem = null;
    _lastOkAt = DateTime.now();
    try {
      await client.setHeaderVisible(visible);
      notifyListeners();
      return true;
    } on TvError catch (e) {
      _problem = e.message;
      notifyListeners();
      return false;
    } catch (_) {
      _problem =
          'مش قادر أوصل للشاشة. التأكد إن برنامج الشاشة شغال على نفس '
          'الشبكة الداخلية، وبعدها إعادة المحاولة.';
      notifyListeners();
      return false;
    }
  }

  /// Puts the company's name and logo on the screen, without sending the show
  /// again: the picture first, then the name that points at it.
  Future<bool> applyBrand(
    CompanyBrand brand, {
    Future<List<int>> Function()? readLogo,
  }) async {
    final TvClient? client = _client;
    if (client == null) {
      _problem = 'الشاشة مش مقترنة. الاقتران بكود الـPIN مرة واحدة.';
      notifyListeners();
      return false;
    }
    _problem = null;
    _lastOkAt = DateTime.now();
    try {
      if (!brand.usesShippedLogo && readLogo != null) {
        await client.uploadBrandLogo(brand.logoFileName, await readLogo());
      }
      await client.setBrand(
        name: brand.name.trim(),
        logoFile: brand.usesShippedLogo ? null : brand.logoFileName,
      );
      notifyListeners();
      return true;
    } on TvError catch (e) {
      _problem = e.message;
      notifyListeners();
      return false;
    } catch (_) {
      _problem =
          'مش قادر أوصل للشاشة. التأكد إن برنامج الشاشة شغال على نفس '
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
    CompanyBrand? brand,
    Future<List<int>> Function()? readLogo,
    bool hideHeader = false,
    bool muteVideo = false,
    int revision = 1,
    void Function(int used)? onRevisionUsed,
    VideoPrep? videoPrep,
    String? converterMissingIn,
  }) async {
    final TvClient? client = _client;
    if (client == null) {
      _problem = 'الشاشة مش مقترنة. الاقتران بكود الـPIN مرة واحدة.';
      notifyListeners();
      return false;
    }
    _problem = null;
    sendSummary = null;
    warnings = <String>[];
    _cancelPrep = false;
    // On Windows a video is never sent without the converter: the screen
    // refuses it with a reason nobody can connect to the file. Say what is
    // missing and where it was looked for.
    if (converterMissingIn != null &&
        videoPrep == null &&
        show.items.any((MediaItem i) => i.kind == MediaKind.video)) {
      _problem =
          'محتاج نسخة المدير 0.1.17 بملف tools\\ffmpeg.exe. دورت عليه '
          'في: $converterMissingIn. ركّب نسخة المدير 0.1.17 كاملة (الـSetup) '
          'وابعت تاني.';
      notifyListeners();
      return false;
    }
    _lastOkAt = DateTime.now();
    _uploadProgress = 0;
    _uploadingFile = null;
    notifyListeners();
    try {
      // The room check first: the screen refuses in the middle of a send when
      // the stick fills up, and half a show is worse than none.
      // Every video becomes the one shape the screen plays before anything is
      // sent. A file that already has it is left alone.
      final Map<String, String> ready = <String, String>{};
      int converted = 0;
      int asIs = 0;
      final List<String> made = <String>[];
      if (videoPrep != null) {
        final List<MediaItem> videos = show.items
            .where((MediaItem i) => i.kind == MediaKind.video)
            .toList();
        for (int i = 0; i < videos.length; i++) {
          final MediaItem v = videos[i];
          _preparing = true;
          _uploadingFile = v.name;
          _uploadProgress = 0;
          notifyListeners();
          double shown = 0;
          try {
            ready[v.path] = await videoPrep.prepare(
              v.path,
              cancelled: () => _cancelPrep,
              onProgress: (double f) {
                final double overall = (i + f) / videos.length;
                if ((overall - shown).abs() >= 0.01) {
                  shown = overall;
                  _uploadProgress = overall;
                  notifyListeners();
                }
              },
            );
          } on VideoPrepCancelled {
            _preparing = false;
            _uploadProgress = null;
            _uploadingFile = null;
            _problem = 'التحويل اتلغى. مفيش حاجة اتبعتت للشاشة.';
            notifyListeners();
            return false;
          } on VideoPrepError catch (e) {
            // A file that cannot be made lighter still goes: the office is
            // better served by a video that may stop than by nothing at all,
            // and the line says what to expect.
            ready[v.path] = v.path;
            String size = '';
            try {
              size = VideoPrep.sizeLine(await videoPrep.infoOf(v.path));
            } catch (_) {
              size = 'مش معروف';
            }
            warnings.add(
              'الفيديو «${v.name}» $size، وممكن يتقطع على الشاشة. '
              '(${e.message.split('(').last.replaceAll(')', '')})',
            );
          }
        }
        _preparing = false;
        _uploadProgress = 0;
        notifyListeners();
      }
      for (final MediaItem i in show.items) {
        if (i.kind != MediaKind.video) continue;
        final String? r = ready[i.path];
        if (r != null && r != i.path) {
          converted++;
          made.add(VideoPrep.describe(await videoPrep!.infoOf(r)));
        } else {
          asIs++;
        }
      }
      int total = 0;
      for (final MediaItem item in show.items) {
        try {
          total += await File(ready[item.path] ?? item.path).length();
        } catch (_) {
          // A file that cannot be read from this machine is not a network
          // problem with the screen, and saying so sends him looking in the
          // wrong place.
          _problem =
              'الملف «${item.name}» مش مقروء من الجهاز. اتأكد إنه لسه موجود '
              'وإن البرنامج مسموح له يقراه، وبعدها ابعت تاني.';
          _uploadProgress = null;
          _uploadingFile = null;
          notifyListeners();
          return false;
        }
      }
      final TvSpace room = await client.checkSpace(total);
      if (!room.ok) {
        _problem = room.error;
        notifyListeners();
        return false;
      }
      // Every file is uploaded with the progress of the whole send, so a long
      // video shows the office that it is moving instead of a bar that sits
      // still while the screen writes to its stick.
      int sentBefore = 0;
      for (final MediaItem item in show.items) {
        final String? converted = ready[item.path];
        final List<int> bytes;
        try {
          bytes = converted != null && converted != item.path
              ? await File(converted).readAsBytes()
              : await read(item);
        } catch (_) {
          _problem =
              'الملف «${item.name}» مش مقروء من الجهاز. اتأكد إنه لسه موجود '
              'وإن البرنامج مسموح له يقراه، وبعدها ابعت تاني.';
          _uploadProgress = null;
          _uploadingFile = null;
          notifyListeners();
          return false;
        }
        _uploadingFile = item.name;
        _uploadProgress = total == 0 ? 0 : sentBefore / total;
        notifyListeners();
        try {
          await _uploadWithRetry(
            client,
            wireNameFor(item),
            bytes,
            onProgress: (double part) {
              final double overall = total == 0
                  ? 0
                  : (sentBefore + part * bytes.length) / total;
              final double? shown = _uploadProgress;
              if (shown == null || (overall - shown).abs() >= 0.01) {
                _uploadProgress = overall;
                notifyListeners();
              }
            },
          );
        } on TvError catch (e) {
          // What the screen refused and why, in its own words and with its own
          // code: the name the file has is ours and is never the reason.
          _problem =
              'الشاشة رفضت الملف «${item.name}» (كود ${e.statusCode}): '
              '${e.message}';
          _uploadProgress = null;
          _uploadingFile = null;
          notifyListeners();
          return false;
        }
        sentBefore += bytes.length;
      }
      // What the screen says it kept is the only proof the file is there. A
      // name with a space or a bracket can arrive on the screen differently
      // than it left, so the list is read back: a file that is not on it goes
      // again under a plain name, and the show points at the name it kept.
      final Map<String, String> fileNames = <String, String>{};
      try {
        TvMediaList kept = await client.mediaList();
        for (int i = 0; i < show.items.length; i++) {
          final MediaItem item = show.items[i];
          if (kept.files.contains(wireNameFor(item))) continue;
          final String plain = _plainName(item.name, i);
          await client.uploadMedia(
            plain,
            await File(ready[item.path] ?? item.path).readAsBytes(),
          );
          fileNames[item.name] = plain;
        }
        if (fileNames.isNotEmpty) {
          kept = await client.mediaList();
          for (final MapEntry<String, String> e in fileNames.entries) {
            if (kept.files.contains(e.value)) continue;
            _problem =
                'الرفع وصل للشاشة، بس الشاشة مش شايفة الملف «${e.key}» في '
                'قايمتها. ابعت تاني؛ ولو فضلت مش شايفاه ابعت صورة السجل ده '
                'للدعم بالاسم الداخلي ${e.value}.';
            _uploadProgress = null;
            _uploadingFile = null;
            notifyListeners();
            return false;
          }
        }
      } catch (_) {
        // A screen that will not say what it has still gets the show; the
        // upload above is the same one every other send makes.
      }
      // The company's own picture goes with the show, under its own name, so
      // the screen has it the moment it applies the manifest.
      if (brand != null && !brand.usesShippedLogo && readLogo != null) {
        await client.uploadMedia(brand.logoFileName, await readLogo());
      }
      final String playlistId = 'show-${DateTime.now().millisecondsSinceEpoch}';
      int used = revision;
      // The screen refuses a revision it has already passed, so the number it
      // keeps is read first and the new one starts above it. Asking first
      // means the ordinary send never has to be refused to learn the number.
      try {
        final Map<String, dynamic>? saved = await client.savedPlaylist();
        final int? kept = saved == null
            ? null
            : revisionFromErrorBody(jsonEncode(saved));
        if (kept != null && kept >= used) used = kept + 1;
      } catch (_) {
        // A screen that does not answer this question still gets the show;
        // the 409 below is the second way to learn the number.
      }
      Map<String, dynamic> applied = <String, dynamic>{};
      try {
        applied = await client.applyManifest(
          show.toManifest(
            playlistId: playlistId,
            sentBy: clientName,
            revision: used,
            windows: windows,
            ticker: ticker,
            power: power,
            brand: brand,
            hideHeader: hideHeader,
            muteVideo: muteVideo,
            fileNames: fileNames,
          ),
        );
      } on TvError catch (e) {
        // The screen is further ahead than this program knew. It says which
        // number it has, so the same show goes out once more with a newer one.
        if (e.statusCode != 409) rethrow;
        final int? screenHas = revisionFromErrorBody(e.body);
        used = (screenHas ?? used) + 1;
        if (screenHas != null && screenHas < used - 1) used = screenHas + 1;
        applied = await client.applyManifest(
          show.toManifest(
            playlistId: playlistId,
            sentBy: clientName,
            revision: used,
            windows: windows,
            ticker: ticker,
            power: power,
            brand: brand,
            hideHeader: hideHeader,
            muteVideo: muteVideo,
            fileNames: fileNames,
          ),
        );
      }
      // The screen names the videos it thinks are too heavy for it. Its words
      // go to the office as they are.
      final Object? said = applied['warnings'];
      if (said is List) {
        for (final Object? one in said) {
          final String line = one is String ? one.trim() : '';
          if (line.isNotEmpty && !warnings.contains(line)) warnings.add(line);
        }
      } else if (said is String && said.trim().isNotEmpty) {
        warnings.add(said.trim());
      }
      onRevisionUsed?.call(used);
      _status = await client.screenStatus();
      _media = await client.mediaList();
      _savedShow = await client.savedPlaylist();
      // The screen answers with the show it kept. When that is still an older
      // one, the files went and the manifest did not take, and the office sees
      // the reason instead of a screen that never changed.
      final Object? kept = _savedShow?['playlistId'];
      if (kept is String && kept.isNotEmpty && kept != playlistId) {
        _problem =
            'الشاشة لسه محفوظة عندها عرض قديم. الملفات وصلت والعرض '
            'الجديد ماتسجلش. اقرأ من الشاشة وشوف اللي عليها، وبعدها ابعت تاني.';
        _uploadProgress = null;
        _uploadingFile = null;
        notifyListeners();
        return false;
      }
      // The strip the screen kept has to be the strip that was sent. When it
      // is not, the screen went back to its own default, and the office says
      // so instead of leaving the person to notice it on the screen.
      if (ticker != null && ticker.enabled) {
        final Ticker keptTicker = Ticker.fromJson(
          (_savedShow ?? <String, dynamic>{})['ticker'],
        );
        final bool sameStrip =
            keptTicker.enabled &&
            keptTicker.text.trim() == ticker.text.trim() &&
            keptTicker.speed == ticker.speed;
        if (!sameStrip) {
          _problem =
              'العرض وصل، بس الشاشة رجّعت شريط الكلام لإعداداته الأصلية. '
              'ابعت الشريط تاني من تبويب العرض، وبعدها شوفه على الشاشة.';
          _uploadProgress = null;
          _uploadingFile = null;
          notifyListeners();
        }
      }
      _uploadProgress = null;
      _uploadingFile = null;
      sendSummary = converted + asIs == 0
          ? null
          : 'الفيديو: اتحوّل $converted${made.isEmpty ? '' : ' (${made.join('، ')})'}، '
                'واتبعت زي ما هو $asIs.';
      notifyListeners();
      return true;
    } on VideoPrepError catch (e) {
      _preparing = false;
      _uploadProgress = null;
      _uploadingFile = null;
      _problem = e.message;
      notifyListeners();
      return false;
    } on TvError catch (e) {
      _problem = e.message;
      notifyListeners();
      return false;
    } catch (_) {
      _problem =
          'مش قادر أوصل للشاشة. التأكد إن برنامج الشاشة شغال على نفس '
          'الشبكة الداخلية، وبعدها إعادة المحاولة.';
      notifyListeners();
      return false;
    }
  }

  /// A plain name for a file the screen would not keep under its own: letters,
  /// a number, and the same extension, so the screen still knows what it is.
  String _plainName(String name, int index) {
    final int dot = name.lastIndexOf('.');
    final String ext = dot > 0 ? name.substring(dot + 1).toLowerCase() : '';
    final String safe = ext.isEmpty ? '' : '.$ext';
    return 'kayan-${index + 1}$safe';
  }

  /// One file, tried twice. A long upload can be cut by a Wi-Fi drop halfway
  /// through; the second try starts the file again rather than leaving half of
  /// it on the screen.
  Future<void> _uploadWithRetry(
    TvClient client,
    String name,
    List<int> bytes, {
    void Function(double fraction)? onProgress,
  }) async {
    try {
      await client.uploadMedia(name, bytes, onProgress: onProgress);
    } on TvError {
      await client.uploadMedia(name, bytes, onProgress: onProgress);
    } catch (_) {
      await client.uploadMedia(name, bytes, onProgress: onProgress);
    }
  }

  /// What the screen last said about itself, and why a diagnostics call
  /// failed. These stay apart from [problem] so a refused diagnostics call
  /// does not turn the connection red.
  Map<String, dynamic>? diagnostics;
  String? diagnosticsError;
  String? diagnosticsNote;

  Future<void> readDiagnostics() async {
    final TvClient? client = _client;
    diagnosticsError = null;
    diagnosticsNote = null;
    if (client == null) {
      diagnosticsError = 'الشاشة مش مقترنة. الاقتران بكود الـPIN مرة واحدة.';
      notifyListeners();
      return;
    }
    try {
      diagnostics = await client.diagnostics();
      diagnosticsNote =
          'اتقرا ${DateTime.now().toIso8601String().substring(11, 19)}';
    } on TvError catch (e) {
      diagnosticsError = e.message;
    } catch (_) {
      diagnosticsError =
          'مش قادر أوصل للشاشة. التأكد إن برنامج الشاشة شغال '
          'على نفس الشبكة الداخلية، وبعدها إعادة المحاولة.';
    }
    notifyListeners();
  }

  Future<void> showDiagnosticsOnScreen({int seconds = 60}) async {
    final TvClient? client = _client;
    diagnosticsError = null;
    diagnosticsNote = null;
    if (client == null) {
      diagnosticsError = 'الشاشة مش مقترنة. الاقتران بكود الـPIN مرة واحدة.';
      notifyListeners();
      return;
    }
    try {
      await client.showDiagnostics(seconds);
      diagnosticsNote =
          'الأرقام ظهرت على التلفزيون وهتقفل لوحدها بعد $seconds ثانية.';
    } on TvError catch (e) {
      diagnosticsError = e.message;
    } catch (_) {
      diagnosticsError =
          'مش قادر أوصل للشاشة. التأكد إن برنامج الشاشة شغال '
          'على نفس الشبكة الداخلية، وبعدها إعادة المحاولة.';
    }
    notifyListeners();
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
    _lastOkAt = DateTime.now();
    try {
      await client.exitKiosk();
      notifyListeners();
      return true;
    } on TvError catch (e) {
      _problem = e.message;
      notifyListeners();
      return false;
    } catch (_) {
      _problem =
          'مش قادر أوصل للشاشة. التأكد إن برنامج الشاشة شغال على نفس '
          'الشبكة الداخلية، وبعدها إعادة المحاولة.';
      notifyListeners();
      return false;
    }
  }

  /// The screens this device already tried to reach by the address it kept.
  final Set<String> _restoreTried = <String>{};

  /// Takes a pairing this device already has back up.
  ///
  /// The saved identity is the screen's own id when the search found it, and
  /// the address when it was typed by hand. A screen the search cannot see (a
  /// firewall, another subnet) is still reached by its address, so the program
  /// never asks for the PIN a second time.
  Future<bool> restorePairing({
    required String savedId,
    required String token,
    String? savedName,
  }) async {
    if (isPaired) return true;
    for (final TvScreen x in screens) {
      if (sameScreen(x, savedId)) {
        try {
          await pair(x, '', token: token);
          return true;
        } catch (_) {
          return false;
        }
      }
    }
    final ({String ip, int port})? typed = parseScreenAddress(savedId);
    if (typed == null) return false;
    if (!_restoreTried.add(savedId)) return false;
    bool landed = false;
    try {
      landed = await _restoreByAddress(savedId, typed, savedName, token);
    } finally {
      // A screen that was off this time is tried again next time.
      if (!landed) _restoreTried.remove(savedId);
    }
    return landed;
  }

  Future<bool> _restoreByAddress(
    String savedId,
    ({String ip, int port}) typed,
    String? savedName,
    String token,
  ) async {
    final TvScreen target = TvScreen(
      id: savedId,
      name: savedName ?? 'شاشة ${typed.ip}',
      ip: typed.ip,
      port: typed.port,
    );
    // The screen has to answer before this counts as a pairing: a screen that
    // is off must not look paired and then fail silently later.
    try {
      await TvClient(screen: target, token: token).info();
    } catch (_) {
      return false;
    }
    try {
      await pair(target, '', token: token);
      discovery.add(target);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Pairs with one screen once: the PIN is on the screen, and the token it
  /// returns is kept by the caller (never printed, never logged).
  Future<void> pair(
    TvScreen target,
    String pin, {
    String? token,
    String clientRole = '',
  }) async {
    _problem = null;
    _lastOkAt = DateTime.now();
    final TvClient client = TvClient(screen: target, token: token);
    // The screen tells its clients apart by what they are: the program that
    // drives the show pairs as a display, the bell as a manager.
    final String as = clientRole.isEmpty ? role : clientRole;
    try {
      final String t =
          token ?? await client.pair(pin: pin, client: as, name: clientName);
      client.token = t;
      _client = client;
      await _watch();
      notifyListeners();
    } on TvError catch (e) {
      _problem = e.message;
      notifyListeners();
      rethrow;
    } catch (e) {
      _problem =
          'مش قادر أوصل للشاشة. التأكد إن برنامج الشاشة شغال على نفس '
          'الشبكة الداخلية، وبعدها إعادة المحاولة.';
      notifyListeners();
      rethrow;
    }
  }

  /// Lets go of the screen: the token it gave is dropped and the link is
  /// closed. The next six digits typed are a new pairing, not the old one the
  /// screen has forgotten.
  Future<void> unpair() async {
    await _events?.cancel();
    _events = null;
    _client = null;
    _call = null;
    _state = TvCallState.idle;
    _problem = null;
    _linkUp = false;
    _reconnectStep = 0;
    _savedShow = null;
    notifyListeners();
  }

  /// Rings the bell on the screen. The screen shows the red circle and stops
  /// the show until somebody answers or the timeout runs out.
  /// True only when the screen itself took this call. A call that failed
  /// leaves the old state alone, so the caller must not read the state to know
  /// whether this one landed.
  Future<bool> ring({required String from, int timeoutSec = 45}) async {
    final TvClient? client = _client;
    if (client == null) {
      _problem = 'الشاشة مش مقترنة. الاقتران بكود الـPIN مرة واحدة.';
      notifyListeners();
      return false;
    }
    _problem = null;
    final bool ok = await _onceMore(() async {
      _call = await client.call(from: from, role: role, timeoutSec: timeoutSec);
    });
    if (ok) {
      _lastOkAt = DateTime.now();
      _state = TvCallState.ringing;
    }
    notifyListeners();
    return ok;
  }

  /// The id of the call the screen is ringing right now, read from the screen
  /// itself, because the id this program remembers can be one the screen has
  /// already replaced and the screen then answers 200 and clears nothing. Null
  /// means the screen says nothing is ringing. When the screen cannot be asked,
  /// the id this program remembers is the best there is.
  Future<String?> _ringingId(TvClient client, TvCall? remembered) async {
    try {
      final Map<String, dynamic> s = await client.status();
      final Object? id = s['callId'];
      if (id == null) return null;
      final String text = id.toString();
      return text.isEmpty ? null : text;
    } catch (_) {
      return remembered?.id;
    }
  }

  /// Answers the call from this program, whichever program that is.
  /// Tells the screen somebody is coming. The secretary answering the bell is
  /// what the screen has to show, so the caller can name who answered.
  Future<bool> answer({String by = ''}) async {
    final TvClient? client = _client;
    final TvCall? c = _call;
    if (client == null) return false;
    final String? id = await _ringingId(client, c);
    if (id == null) {
      // The screen says nothing is ringing, so there is nothing left to end.
      if (c != null) {
        _state = TvCallState.answered;
        notifyListeners();
      }
      return true;
    }
    final bool ok = await _onceMore(() async {
      await client.answer(id, by: by.isEmpty ? role : by);
    });
    if (ok) _state = TvCallState.answered;
    notifyListeners();
    return ok;
  }

  /// Tells the screen the call is over with nobody coming, so it stops ringing
  /// instead of staying lit until the time runs out.
  Future<bool> cancelCall() async {
    final TvClient? client = _client;
    final TvCall? c = _call;
    if (client == null) return false;
    final String? id = await _ringingId(client, c);
    if (id == null) {
      _state = TvCallState.idle;
      notifyListeners();
      return true;
    }
    final bool ok = await _onceMore(() async {
      await client.cancel(id);
    });
    if (ok) _state = TvCallState.idle;
    notifyListeners();
    return ok;
  }

  Future<void> _watch() async {
    final TvClient? client = _client;
    if (client == null) return;
    await _events?.cancel();
    _events = client
        .events(
          onOpen: () {
            // Only a socket that is really open counts: the line is back, the wait
            // starts from the beginning, and nothing red is left on the page.
            _linkUp = true;
            _reconnectStep = 0;
            _failedTries = 0;
            _reconnecting = false;
            _problem = null;
            _lastOkAt = DateTime.now();
            notifyListeners();
          },
        )
        .listen(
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
                  _state = c.isAnswered
                      ? TvCallState.answered
                      : TvCallState.missed;
                  notifyListeners();
                }
                break;
              default:
                break;
            }
          },
          onError: (Object _) => _onLinkLost(),
          onDone: () => _onLinkLost(),
          cancelOnError: true,
        );
  }

  /// The line to the screen was cut. On an office network that happens on its
  /// own: the router closes a socket that has been quiet, the screen restarts,
  /// a laptop changes from cable to Wi-Fi. The program opens the line again
  /// quietly, and only says the screen cannot be reached after three tries in
  /// a row have failed.
  void _onLinkLost() {
    if (_disposed) return;
    final bool was = _linkUp;
    _linkUp = false;
    _reconnecting = true;
    _problem = null;
    notifyListeners();
    if (was || _reconnect == null || !_reconnect!.isActive) {
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    _reconnect?.cancel();
    final int wait =
        reconnectSeconds[_reconnectStep.clamp(0, reconnectSeconds.length - 1)];
    if (_reconnectStep < reconnectSeconds.length - 1) _reconnectStep++;
    _reconnect = Timer(Duration(seconds: wait), () async {
      if (_disposed) return;
      await _watch();
      if (_disposed) return;
      // The socket alone is not proof: one small question says whether the
      // screen is really there.
      await checkReachable();
      if (_disposed) return;
      if (!_linkUp) {
        _failedTries++;
        _problem = _failedTries >= 3
            ? 'مش قادر أوصل للشاشة بعد ثلاث محاولات. اتأكد إنها شغالة على نفس '
                  'الشبكة، وإن كابل الشبكة أو الواي فاي شغال، وبعدها البرنامج '
                  'هيجرّب لوحده تاني.'
            : null;
        notifyListeners();
        _scheduleReconnect();
      }
    });
    notifyListeners();
  }

  /// A request that failed because the line was down is sent once more after
  /// the line comes back. Once, so a bell is never rung twice for one press.
  Future<bool> _onceMore(Future<void> Function() send) async {
    try {
      await send();
      return true;
    } catch (_) {
      if (_disposed) return false;
      await _watch();
      await Future<void>.delayed(const Duration(milliseconds: 400));
      try {
        await send();
        return true;
      } catch (e) {
        _problem = e is TvError
            ? e.message
            : 'الشاشة مش بتستجيب. اتأكد إنها شغالة على نفس الشبكة، '
                  'وبعدها جرب تاني.';
        notifyListeners();
        return false;
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _reconnect?.cancel();
    _reconnect = null;
    _events?.cancel();
    discovery.stop();
    super.dispose();
  }
}
