import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'discovery.dart';
import 'format.dart';
import 'models.dart';
import 'protocol.dart';
import 'store.dart';
import '../tv/tv_controller.dart';

/// The hub of the office: the secretary program runs this.
///
/// It owns the data, answers the manager programs over the local network, and
/// carries their messages, bell calls and tasks. It never talks to the
/// internet.
class AssistantServer {
  AssistantServer(this.store, {required this.selfId, required this.selfName});

  final Store store;

  /// The device this program runs on: the secretary's own machine. It is one
  /// device among the others in the list, and it talks to the managers the
  /// same way they talk to it.
  final String selfId;
  final String selfName;

  HttpServer? _http;
  DiscoveryResponder? _discovery;
  final Map<String, WebSocket> _sockets = <String, WebSocket>{};
  final Map<String, String> _socketDevice = <String, String>{};
  int port = Protocol.tcpPort;
  String? lastError;

  /// Called for every change so the secretary's own screen can redraw.
  void Function(String event, Map<String, dynamic> data)? onEvent;

  ServerState get state => store.state;
  bool get running => _http != null;
  int get connectedDevices => _socketDevice.length;

  // ------------------------------------------------------------- the screen

  /// The reception screen this office rings.
  ///
  /// The server owns it, not the programs: a bell rings the screen even when
  /// nobody's program is open, and a call placed while the screen was away
  /// goes out the moment it comes back.
  TvController? _screen;
  bool _screenWasUp = false;

  TvController? get screen => _screen;

  /// Takes the screen over, and rings whatever is still waiting the moment the
  /// line comes back.
  void attachScreen(TvController? tv) {
    _screen?.removeListener(_onScreenChanged);
    _screen = tv;
    if (tv == null) {
      // No screen is attached any more, so nothing is left to ring: a retry
      // that kept going would talk to a controller the program already let go
      // of.
      _screenRetry?.cancel();
      _screenRetry = null;
    }
    _screenWasUp = tv?.connected ?? false;
    tv?.addListener(_onScreenChanged);
    _onScreenChanged();
  }

  /// What the programs show about the screen: paired, reachable, and the call
  /// that is ringing on it right now.
  Map<String, dynamic> screenJson() {
    final TvController? tv = _screen;
    if (tv == null) {
      return <String, dynamic>{'paired': false, 'reachable': false};
    }
    return <String, dynamic>{
      'paired': tv.isPaired,
      'reachable': tv.connected,
      'name': tv.screen?.name ?? '',
      'problem': tv.problem,
      'callState': tv.callState.name,
      'callId': tv.call?.id,
      'from': tv.call?.from,
    };
  }

  void _onScreenChanged() {
    final TvController? tv = _screen;
    if (tv == null) return;
    final bool up = tv.connected;
    if (up && !_screenWasUp) {
      // The screen is back: whatever nobody answered yet is shown now.
      unawaited(_flushScreenQueue());
    }
    _screenWasUp = up;
    _broadcast('screen.changed', <String, dynamic>{'screen': screenJson()});
    onEvent?.call('screen.changed', <String, dynamic>{'screen': screenJson()});
  }

  /// Rings the screen for a call that is still waiting, so a call placed while
  /// the screen was off is not lost.
  Future<void> _flushScreenQueue() async {
    final TvController? tv = _screen;
    if (tv == null || !tv.isPaired) return;
    CallRequest? waiting;
    for (final CallRequest c in state.calls.reversed) {
      if (c.isOpen) {
        waiting = c;
        break;
      }
    }
    if (waiting == null) return;
    await _ringSafely(tv, waiting.managerName);
  }

  /// A call that did not land is tried again every few seconds until the
  /// screen takes it, so a screen that is off at the wrong moment still shows
  /// the call when it comes back. It stops as soon as the screen has it.
  Timer? _screenRetry;

  /// Rings the screen, and says nothing when the program has already let the
  /// screen go: a retry can land after the window is closed, and that must not
  /// come out as an error on the way out.
  Future<bool> _ringSafely(TvController tv, String from) async {
    try {
      return await tv.ring(from: from);
    } catch (_) {
      return false;
    }
  }

  /// Rings the screen for a call and says what happened, in words the person
  /// who pressed the bell can read. An empty reason means the screen rang.
  Future<String> _ringScreen(CallRequest call) async {
    final TvController? tv = _screen;
    if (tv == null) {
      return 'الشاشة مش مربوطة ببرنامج السكرتاريا اللي شغال كمكتب. افتح '
          'تاب الشاشة في برنامج السكرتاريا واقترن بالكود.';
    }
    if (!tv.isPaired) {
      return 'الشاشة مش مقترنة ببرنامج السكرتاريا. اقترن بالكود من تاب '
          'الشاشة في برنامج السكرتاريا.';
    }
    // The call stays in the state either way, so a screen that is away gets it
    // when it comes back instead of losing it.
    final bool sent = await _ringSafely(tv, call.managerName);
    if (sent) {
      _screenRetry?.cancel();
      _screenRetry = null;
      return '';
    }
    _startScreenRetry();
    return 'الشاشة مش بترد دلوقتي. السكرتاريا هتحاول تاني كل ٥ ثواني لحد ما '
        'الشاشة ترجع.';
  }

  /// Tells the manager who pressed the bell whether the screen rang.
  Future<void> _tellManagerScreen(
    String managerId,
    CallRequest call,
    String reason,
  ) async {
    await _changedFor(managerId, 'call.screen', <String, dynamic>{
      'callId': call.id,
      'rung': reason.isEmpty,
      'reason': reason,
    });
  }

  void _startScreenRetry() {
    if (_screenRetry?.isActive ?? false) return;
    _screenRetry = Timer.periodic(const Duration(seconds: 5), (Timer _) async {
      final TvController? tv = _screen;
      if (tv == null || !tv.isPaired) return;
      CallRequest? waiting;
      for (final CallRequest c in state.calls.reversed) {
        if (c.isOpen) {
          waiting = c;
          break;
        }
      }
      if (waiting == null) {
        _screenRetry?.cancel();
        _screenRetry = null;
        return;
      }
      if (!await _ringSafely(tv, waiting.managerName)) return;
      _screenRetry?.cancel();
      _screenRetry = null;
    });
  }

  /// Ends the call on the reception screen, and keeps trying for a little
  /// while when the screen does not take it the first time: the call is over
  /// for everybody, so the screen must not keep ringing it. Returns whether the
  /// screen took it. A screen that is not there has nothing to end.
  Future<bool> _tellScreenAck(CallRequest call) async {
    for (int attempt = 0; attempt < 4; attempt++) {
      final TvController? tv = _screen;
      if (tv == null || !tv.isPaired) return true;
      bool ok = false;
      try {
        ok = call.ack == CallAck.coming
            ? await tv.answer(by: 'secretary')
            : await tv.cancelCall();
      } catch (_) {
        ok = false;
      }
      if (ok) return true;
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    return false;
  }

  /// What one device may see: its own private conversations, the general
  /// announcements, its own tasks and its own bell calls. Never another pair's
  /// private messages, and the visitors and the log only on the secretary's
  /// own screen.
  Map<String, dynamic> snapshotFor(String deviceId) {
    final Device? me = state.deviceById(deviceId);
    final bool isSecretary = me?.isSecretary ?? (deviceId == selfId);
    return <String, dynamic>{
      'serverId': state.serverId,
      'secretaryName': state.secretaryName,
      'status': state.status.name,
      'statusAt': state.statusAt,
      'devices': state.devices
          .where((Device d) => !d.blocked || d.id == deviceId)
          .map((Device d) => d.toJson())
          .toList(),
      'online': _onlineIds(),
      'screen': screenJson(),
      'messages': state.messages
          .where((ChatMessage m) => conversationHas(m.conversationId, deviceId))
          .map((ChatMessage m) => m.toJson())
          .toList(),
      'calls': state.calls
          .where((CallRequest c) => isSecretary || c.managerId == deviceId)
          .map((CallRequest c) => c.toJson())
          .toList(),
      'tasks': state.tasks
          .where((WorkTask t) => isSecretary || t.managerId == deviceId)
          .map((WorkTask t) => t.toJson())
          .toList(),
      'visitors': isSecretary
          ? state.visitors.map((Visitor v) => v.toJson()).toList()
          : <Object>[],
      'appointments': isSecretary
          ? state.appointments.map((Appointment a) => a.toJson()).toList()
          : <Object>[],
      'log': isSecretary
          ? state.log.map((LogEntry e) => e.toJson()).toList()
          : <Object>[],
    };
  }

  Map<String, dynamic> discoveryInfo() => <String, dynamic>{
    'app': Protocol.appId,
    'version': Protocol.version,
    'id': state.serverId,
    'name': state.secretaryName,
    'secretary': state.secretaryName,
    'status': state.status.name,
    'port': port,
  };

  /// The secretary's own machine is a device in the list from the first
  /// second, so every manager sees it by name before anything else happens.
  Future<void> _ensureSelfDevice() async {
    final int i = state.devices.indexWhere((Device d) => d.id == selfId);
    if (i >= 0) {
      state.devices[i] = state.devices[i].copyWith(
        name: selfName,
        role: Device.roleSecretary,
        lastSeen: nowIso(),
      );
    } else {
      state.devices.insert(
        0,
        Device(
          id: selfId,
          name: selfName,
          role: Device.roleSecretary,
          addedAt: nowIso(),
          lastSeen: nowIso(),
        ),
      );
    }
    await store.save();
  }

  Future<void> start({int? preferredPort}) async {
    await _ensureSelfDevice();
    final int first = preferredPort ?? Protocol.tcpPort;
    final int last = preferredPort == 0 ? 1 : first + 10;
    for (int p = first; p < last; p++) {
      try {
        _http = await HttpServer.bind(InternetAddress.anyIPv4, p);
        port = _http!.port;
        break;
      } on SocketException {
        continue;
      }
    }
    if (_http == null) {
      lastError =
          'البرنامج مش قادر يفتح منفذ الشبكة ($first). ممكن يكون في '
          'برنامج تاني شغال على نفس المنفذ. المطلوب قفل البرنامج التاني، '
          'وبعدها فتح البرنامج ده تاني.';
      return;
    }
    lastError = null;
    _http!.listen(_handleRequest, onError: (Object _) {}, cancelOnError: false);
    _discovery = DiscoveryResponder();
    final bool listening = await _discovery!.start(info: discoveryInfo);
    if (!listening) {
      lastError =
          'التعارف التلقائي مش شغال: منفذ UDP '
          '${Protocol.udpPort} مشغول ببرنامج تاني.';
    }
  }

  Future<void> stop() async {
    _screenRetry?.cancel();
    _screenRetry = null;
    _discovery?.stop();
    for (final WebSocket ws in _sockets.values.toList()) {
      try {
        await ws.close();
      } catch (_) {}
    }
    _sockets.clear();
    _socketDevice.clear();
    await _http?.close(force: true);
    _http = null;
  }

  // ---------------------------------------------------------------- HTTP

  Future<void> _handleRequest(HttpRequest req) async {
    try {
      final String path = req.uri.path;
      if (path == '/health') {
        await _json(req.response, discoveryInfo());
        return;
      }
      if (path == '/ws' && WebSocketTransformer.isUpgradeRequest(req)) {
        final WebSocket ws = await WebSocketTransformer.upgrade(req);
        _attach(ws);
        return;
      }
      if (path == '/files' && req.method == 'POST') {
        await _receiveFile(req);
        return;
      }
      if (path.startsWith('/files/')) {
        final String id = path.substring('/files/'.length);
        // A stored file is looked up by its own id only, never by a path.
        if (id.isEmpty || id.contains('/') || id.contains('..')) {
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
          return;
        }
        final File f = store.fileFor(id);
        if (!await f.exists()) {
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
          return;
        }
        req.response.headers.contentType = ContentType.binary;
        req.response.headers.contentLength = await f.length();
        await req.response.addStream(f.openRead());
        await req.response.close();
        return;
      }
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
    } catch (_) {
      try {
        req.response.statusCode = HttpStatus.internalServerError;
        await req.response.close();
      } catch (_) {}
    }
  }

  Future<void> _json(HttpResponse res, Object body) async {
    res.headers.contentType = ContentType.json;
    res.write(jsonEncode(body));
    await res.close();
  }

  /// Refuses a request with the reason and what the person can do about it.
  ///
  /// The program that asks reads these two lines and shows them; a refusal
  /// with no words in it is what leaves somebody guessing.
  Future<void> _refuse(
    HttpResponse res,
    int status,
    String why,
    String fix,
  ) async {
    res.statusCode = status;
    await _json(res, <String, dynamic>{'error': why, 'fix': fix});
  }

  /// Takes one file and puts it on this machine's disk.
  ///
  /// The file is written as it arrives instead of being held in memory: a
  /// video from a phone is hundreds of megabytes, and this program also holds
  /// the office, so it must not be killed for lack of memory. There is no size
  /// the office refuses; the only real wall is the room left on the disk, and
  /// that is said in words the person can act on.
  Future<void> _receiveFile(HttpRequest req) async {
    final String name = req.uri.queryParameters['name'] ?? 'file';
    final String mime =
        req.uri.queryParameters['mime'] ?? 'application/octet-stream';
    final String id = newId('f');
    final File target = store.fileFor(id);
    final File partial = File('${target.path}.part');
    try {
      await store.filesDir.create(recursive: true);
      final IOSink sink = partial.openWrite();
      try {
        await sink.addStream(req);
      } finally {
        await sink.close();
      }
      final int size = await partial.length();
      await partial.rename(target.path);
      await _json(req.response, <String, dynamic>{
        'id': id,
        'name': name,
        'mime': mime,
        'size': size,
      });
    } catch (e) {
      try {
        if (await partial.exists()) await partial.delete();
      } catch (_) {}
      final int? want = req.contentLength > 0 ? req.contentLength : null;
      await _refuse(
        req.response,
        HttpStatus.insufficientStorage,
        'الملف مش اتحفظ على جهاز السكرتارية.',
        'اتأكد إن فيه مساحة فاضية على قرص الجهاز'
            '${want == null ? '' : ' (الملف ${fmtSize(want)})'}، '
            'وبعدها ابعت الملف تاني. لو المساحة فاضية، شوف صلاحية الكتابة '
            'في مجلد بيانات البرنامج.',
      );
    }
  }

  // ------------------------------------------------------------ WebSocket

  void _attach(WebSocket ws) {
    final String connId = newId('conn');
    _sockets[connId] = ws;
    ws.listen(
      (Object? raw) => _onSocketData(connId, raw),
      onDone: () => _dropSocket(connId),
      onError: (Object _) => _dropSocket(connId),
      cancelOnError: true,
    );
  }

  void _dropSocket(String connId) {
    _sockets.remove(connId);
    final String? managerId = _socketDevice.remove(connId);
    if (managerId != null) {
      _touchDevice(managerId);
    }
  }

  void _touchDevice(String managerId) {
    final int i = state.devices.indexWhere((Device m) => m.id == managerId);
    if (i >= 0) {
      state.devices[i] = state.devices[i].copyWith(lastSeen: nowIso());
    }
    _changed('devices.changed', <String, dynamic>{
      'devices': _devicesJson(),
      'online': _onlineIds(),
    });
  }

  List<Map<String, dynamic>> _devicesJson() =>
      state.devices.map((Device m) => m.toJson()).toList();

  List<String> _onlineIds() => _socketDevice.values.toList();

  /// The devices connected right now.
  List<String> get onlineIds => _onlineIds();

  Future<void> _onSocketData(String connId, Object? raw) async {
    if (raw is! String) return;
    Map<String, dynamic> j;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      j = Map<String, dynamic>.from(decoded);
    } catch (_) {
      return;
    }
    final String type = (j['t'] as String?) ?? '';
    if (type == 'hello') {
      _enqueue(() => _onHello(connId, j));
      return;
    }
    if (type == 'cmd') {
      final String op = (j['op'] as String?) ?? '';
      final Map<String, dynamic> data = j['data'] is Map
          ? Map<String, dynamic>.from(j['data'] as Map)
          : <String, dynamic>{};
      _enqueue(() => _onCommand(connId, op, data));
    }
  }

  Future<void> _queue = Future<void>.value();

  /// Commands are handled one at a time, in the order they arrived, so two
  /// messages from the same manager can never swap places.
  void _enqueue(Future<void> Function() task) {
    _queue = _queue.then((_) => task()).catchError((Object _) {});
  }

  Future<void> _onHello(String connId, Map<String, dynamic> j) async {
    final WebSocket? ws = _sockets[connId];
    if (ws == null) return;
    final String deviceId = (j['deviceId'] as String?) ?? '';
    if (deviceId.isEmpty) {
      _send(ws, <String, dynamic>{'t': 'denied', 'reason': 'no-device'});
      await ws.close();
      return;
    }
    if (j['v'] != Protocol.version) {
      // A program from another release is turned away with a clear reason
      // instead of half-working.
      _send(ws, <String, dynamic>{
        't': 'denied',
        'reason': 'version',
        'v': Protocol.version,
      });
      await ws.close();
      return;
    }
    final String wantedName = ((j['name'] as String?) ?? '').trim();
    final String device = ((j['device'] as String?) ?? '').trim();
    final String role = (j['role'] as String?) == Device.roleSecretary
        ? Device.roleSecretary
        : Device.roleManager;
    final int index = state.devices.indexWhere((Device m) => m.id == deviceId);
    if (index < 0) {
      // A device that has never been here needs the code the secretary reads
      // out. A known device comes back without asking again.
      final String code = ((j['code'] as String?) ?? '').trim();
      if (code != state.pairingCode) {
        _send(ws, <String, dynamic>{
          't': 'pairing.required',
          'name': state.secretaryName,
        });
        await ws.close();
        return;
      }
    }
    Device manager;
    if (index >= 0) {
      manager = state.devices[index].copyWith(
        name: wantedName.isEmpty ? state.devices[index].name : wantedName,
        role: role,
        lastSeen: nowIso(),
      );
      state.devices[index] = manager;
    } else {
      // A blocked machine stays blocked even if the program is reinstalled
      // and shows up with a new id.
      final bool sameMachineBlocked =
          device.isNotEmpty &&
          state.devices.any((Device m) => m.blocked && m.device == device);
      manager = Device(
        id: deviceId,
        name: wantedName.isEmpty ? 'جهاز' : wantedName,
        role: role,
        device: device,
        blocked: sameMachineBlocked,
        addedAt: nowIso(),
        lastSeen: nowIso(),
      );
      state.devices.add(manager);
      store.log('manager', manager.name, 'اتوصل بالشبكة');
    }
    if (manager.blocked) {
      await store.save();
      _send(ws, <String, dynamic>{'t': 'denied', 'reason': 'blocked'});
      await ws.close();
      return;
    }
    // Register the connection before anything is written to disk: a message
    // sent right behind the hello must not be dropped while the save runs.
    _socketDevice[connId] = deviceId;
    await store.save();
    _send(ws, <String, dynamic>{
      't': 'hello.ok',
      'v': Protocol.version,
      'server': discoveryInfo(),
      'self': <String, dynamic>{'deviceId': deviceId, 'role': role},
      'snapshot': snapshotFor(deviceId),
    });
    _changed('devices.changed', <String, dynamic>{
      'devices': _devicesJson(),
      'online': _onlineIds(),
    });
  }

  /// At most this many commands from one device in one minute: a broken
  /// program or someone hammering the line cannot freeze the office.
  static const int commandsPerMinute = 20;
  final Map<String, List<DateTime>> _recentCommands =
      <String, List<DateTime>>{};

  bool _tooFast(String deviceId) {
    final DateTime now = DateTime.now();
    final List<DateTime> times = _recentCommands.putIfAbsent(
      deviceId,
      () => <DateTime>[],
    );
    times.removeWhere(
      (DateTime t) => now.difference(t) > const Duration(minutes: 1),
    );
    if (times.length >= commandsPerMinute) return true;
    times.add(now);
    return false;
  }

  /// Whether this device is the secretary's own program: some actions are the
  /// desk's alone, and a manager's program may never take them.
  bool _isSecretary(String? deviceId) {
    if (deviceId == null) return false;
    return deviceId == selfId ||
        (state.deviceById(deviceId)?.isSecretary ?? false);
  }

  Future<void> _onCommand(
    String connId,
    String op,
    Map<String, dynamic> d,
  ) async {
    final String? managerId = _socketDevice[connId];
    if (managerId != null && _tooFast(managerId)) {
      final WebSocket? ws = _sockets[connId];
      if (ws != null) {
        _send(ws, <String, dynamic>{'t': 'denied', 'reason': 'slow'});
      }
      return;
    }
    switch (op) {
      case 'message.send':
        if (managerId == null) return;
        await sendMessageFrom(
          managerId,
          (d['toId'] as String?) ?? '',
          text: (d['text'] as String?) ?? '',
          fileId: d['fileId'] as String?,
          fileName: d['fileName'] as String?,
          fileMime: d['fileMime'] as String?,
          fileSize: (d['fileSize'] as num?)?.toInt(),
          queuedAt: d['queuedAt'] as String?,
          clientId: d['clientId'] as String?,
        );
        return;
      case 'announce.send':
        if (managerId == null) return;
        await sendMessageFrom(
          managerId,
          '',
          text: (d['text'] as String?) ?? '',
          fileId: d['fileId'] as String?,
          fileName: d['fileName'] as String?,
          fileMime: d['fileMime'] as String?,
          fileSize: (d['fileSize'] as num?)?.toInt(),
          queuedAt: d['queuedAt'] as String?,
          clientId: d['clientId'] as String?,
          announcement: true,
        );
        return;
      case 'call.place':
        if (managerId == null) return;
        await placeCall(managerId);
        return;
      case 'call.ack':
        // Only the secretary's own program answers the bell.
        if (!_isSecretary(managerId)) return;
        await ackCall(
          (d['callId'] as String?) ?? '',
          callAckFromKey(d['ack']),
          note: d['note'] as String?,
        );
        return;
      case 'call.stop':
        // The manager who placed a call can stop it, and so can the desk.
        if (managerId == null) return;
        final String id = (d['callId'] as String?) ?? '';
        final int at = state.calls.indexWhere((CallRequest c) => c.id == id);
        if (at < 0 || !state.calls[at].isOpen) return;
        if (state.calls[at].managerId != managerId &&
            !_isSecretary(managerId)) {
          return;
        }
        await ackCall(id, CallAck.stopped);
        return;
      case 'task.create':
        if (managerId == null) return;
        await createTask(
          managerId,
          title: (d['title'] as String?) ?? '',
          details: (d['details'] as String?) ?? '',
          dueAt: d['dueAt'] as String?,
        );
        return;
      case 'secretary.rename':
        if (!_isSecretary(managerId)) return;
        await setSecretaryName((d['name'] as String?) ?? '');
        return;
      case 'device.renameOther':
        if (!_isSecretary(managerId)) return;
        await renameDevice(
          (d['deviceId'] as String?) ?? '',
          (d['name'] as String?) ?? '',
        );
        return;
      case 'device.block':
        if (!_isSecretary(managerId)) return;
        await setDeviceBlocked(
          (d['deviceId'] as String?) ?? '',
          d['blocked'] == true,
        );
        return;
      case 'visitor.delete':
        if (!_isSecretary(managerId)) return;
        await deleteVisitor((d['visitorId'] as String?) ?? '');
        return;
      case 'visitor.add':
        if (!_isSecretary(managerId)) return;
        await addVisitor(
          name: (d['name'] as String?) ?? '',
          phone: (d['phone'] as String?) ?? '',
          company: (d['company'] as String?) ?? '',
          purpose: (d['purpose'] as String?) ?? '',
          hostManagerId: d['hostManagerId'] as String?,
          hostManagerName: d['hostManagerName'] as String?,
        );
        return;
      case 'appointment.add':
        if (!_isSecretary(managerId)) return;
        await addAppointment(
          title: (d['title'] as String?) ?? '',
          withWhom: (d['withWhom'] as String?) ?? '',
          at: (d['at'] as String?) ?? '',
          minutes: (d['minutes'] as num?)?.toInt() ?? 30,
          notes: (d['notes'] as String?) ?? '',
          managerId: d['managerId'] as String?,
          managerName: d['managerName'] as String?,
        );
        return;
      case 'task.setDone':
        if (managerId == null) return;
        await setTaskDone(
          (d['taskId'] as String?) ?? '',
          (d['done'] as bool?) ?? true,
        );
        return;
      case 'message.delivered':
        if (managerId == null) return;
        await markDelivered(managerId, (d['messageId'] as String?) ?? '');
        return;
      case 'message.read':
        if (managerId == null) return;
        await markMessageRead(managerId, (d['messageId'] as String?) ?? '');
        return;
      case 'messages.read':
        if (managerId == null) return;
        await markRead(managerId, (d['conversationId'] as String?) ?? '');
        return;
      case 'messages.readAll':
        if (managerId == null) return;
        await markAllRead(managerId);
        return;
      case 'device.rename':
        if (managerId == null) return;
        await renameDevice(managerId, (d['name'] as String?) ?? '');
        return;
      case 'ping':
        final WebSocket? ws = _sockets[connId];
        if (ws != null) {
          _send(ws, <String, dynamic>{'t': 'pong'});
        }
        return;
      default:
        return;
    }
  }

  void _send(WebSocket ws, Map<String, dynamic> message) {
    try {
      ws.add(jsonEncode(message));
    } catch (_) {}
  }

  void _broadcast(String event, Map<String, dynamic> data) {
    final String payload = jsonEncode(<String, dynamic>{
      't': 'event',
      'name': event,
      'data': data,
    });
    for (final WebSocket ws in _sockets.values.toList()) {
      try {
        ws.add(payload);
      } catch (_) {}
    }
  }

  Future<void> _changed(String event, Map<String, dynamic> data) async {
    store.trim();
    await store.save();
    _broadcast(event, data);
    onEvent?.call(event, data);
  }

  /// An event only one manager may see.
  Future<void> _changedFor(
    String managerId,
    String event,
    Map<String, dynamic> data,
  ) async {
    store.trim();
    await store.save();
    final String payload = jsonEncode(<String, dynamic>{
      't': 'event',
      'name': event,
      'data': data,
    });
    for (final String connId in _socketDevice.keys.toList()) {
      if (_socketDevice[connId] != managerId) continue;
      final WebSocket? ws = _sockets[connId];
      if (ws == null) continue;
      try {
        ws.add(payload);
      } catch (_) {}
    }
    onEvent?.call(event, data);
  }

  /// An event for the devices taking part in one conversation, both sides.
  Future<void> _changedForMany(
    Iterable<String> deviceIds,
    String event,
    Map<String, dynamic> data,
  ) async {
    store.trim();
    await store.save();
    final Set<String> ids = deviceIds.toSet();
    final String payload = jsonEncode(<String, dynamic>{
      't': 'event',
      'name': event,
      'data': data,
    });
    for (final String connId in _socketDevice.keys.toList()) {
      final String? id = _socketDevice[connId];
      if (id == null || !ids.contains(id)) continue;
      final WebSocket? ws = _sockets[connId];
      if (ws == null) continue;
      try {
        ws.add(payload);
      } catch (_) {}
    }
    onEvent?.call(event, data);
  }

  /// An event for the secretary's own screen only (visitors, appointments).
  Future<void> _changedLocal(String event, Map<String, dynamic> data) async {
    store.trim();
    await store.save();
    onEvent?.call(event, data);
  }

  // ------------------------------------------------------------- commands

  Future<void> setSecretaryStatus(SecretaryStatus status) async {
    state.status = status;
    state.statusAt = nowIso();
    store.log(
      'status',
      state.secretaryName,
      'الحالة بقت ${secretaryStatusLabels[status]}',
    );
    await _changed('status.changed', <String, dynamic>{
      'status': status.name,
      'statusAt': state.statusAt,
    });
  }

  Future<void> setSecretaryName(String name) async {
    final String clean = name.trim();
    if (clean.isEmpty) return;
    state.secretaryName = clean;
    final int i = state.devices.indexWhere((Device d) => d.id == selfId);
    if (i >= 0) {
      state.devices[i] = state.devices[i].copyWith(name: clean);
    }
    await _changed('secretary.changed', <String, dynamic>{'name': clean});
  }

  /// One device sends a message to one other device, or to every device at
  /// once when [announcement] is set.
  ///
  /// A private message only ever reaches the two devices in that conversation.
  /// An announcement reaches everybody and takes no replies.
  Future<ChatMessage?> sendMessageFrom(
    String fromId,
    String toId, {
    required String text,
    String? fileId,
    String? fileName,
    String? fileMime,
    int? fileSize,
    String? queuedAt,
    String? clientId,
    bool announcement = false,
  }) async {
    final Device? from = state.deviceById(fromId);
    if (from == null || from.blocked) return null;
    if (!announcement) {
      final Device? to = state.deviceById(toId);
      if (to == null || to.blocked || to.id == fromId) return null;
    }
    final String clean = text.trim();
    // An empty message is never stored, and never silently dropped either:
    // the sender keeps it on his own screen.
    if (clean.isEmpty && (fileId == null || fileId.isEmpty)) return null;
    final String id = (clientId ?? '').trim();
    if (id.isNotEmpty) {
      // The same message arriving twice (a retry after a dropped line) is one
      // message, not two.
      for (final ChatMessage old in state.messages) {
        if (old.id == id) return old;
      }
    }
    final bool toTheSecretary = !announcement && toId == selfId;
    final ChatMessage message = ChatMessage(
      id: id.isNotEmpty ? id : newId('msg'),
      conversationId: announcement
          ? announcementsId
          : conversationIdFor(fromId, toId),
      fromId: fromId,
      fromName: from.name,
      text: clean,
      at: nowIso(),
      queuedAt: queuedAt,
      fileId: fileId,
      fileName: fileName,
      fileMime: fileMime,
      fileSize: fileSize,
      deliveredTo: <String>[
        if (toTheSecretary) selfId,
        if (announcement) fromId,
      ],
    );
    state.messages.add(message);
    store.log(
      announcement ? 'announcement' : 'message',
      from.name,
      clean.isEmpty ? 'بعت ملف ${fileName ?? ''}' : clean,
    );
    await _changedForMany(
      announcement
          ? state.devices
                .where((Device d) => !d.blocked)
                .map((Device d) => d.id)
          : <String>[fromId, toId],
      'message.new',
      <String, dynamic>{'message': message.toJson()},
    );
    return message;
  }

  /// A new code, when the old one was said out loud to the wrong person.
  Future<String> regeneratePairingCode() async {
    state.pairingCode = newPairingCode();
    store.log('pairing', 'السكرتاريا', 'كود اقتران جديد');
    await store.save();
    _changed('pairing.changed', <String, dynamic>{'code': state.pairingCode});
    return state.pairingCode;
  }

  /// The secretary's own machine sending to one manager.
  Future<ChatMessage?> sendMessageFromSecretary(
    String toId, {
    required String text,
    String? fileId,
    String? fileName,
    String? fileMime,
    int? fileSize,
  }) => sendMessageFrom(
    selfId,
    toId,
    text: text,
    fileId: fileId,
    fileName: fileName,
    fileMime: fileMime,
    fileSize: fileSize,
  );

  /// The secretary's own machine posting in the general announcements.
  Future<ChatMessage?> announceFromSecretary({
    required String text,
    String? fileId,
    String? fileName,
    String? fileMime,
    int? fileSize,
  }) => sendMessageFrom(
    selfId,
    '',
    text: text,
    fileId: fileId,
    fileName: fileName,
    fileMime: fileMime,
    fileSize: fileSize,
    announcement: true,
  );

  Future<CallRequest?> placeCall(String managerId) async {
    final Device? manager = state.deviceById(managerId);
    if (manager == null || manager.blocked) return null;
    // One open call per manager: pressing the bell again refreshes the same
    // call and rings the secretary again instead of disappearing.
    final CallRequest? open = state.openCallOf(managerId);
    if (open != null) {
      final int i = state.calls.indexWhere((CallRequest c) => c.id == open.id);
      final CallRequest again = CallRequest(
        id: open.id,
        managerId: managerId,
        managerName: manager.name,
        at: nowIso(),
      );
      if (i >= 0) state.calls[i] = again;
      store.log('call', manager.name, 'استدعى السكرتاريا تاني');
      await _changedFor(managerId, 'call.placed', <String, dynamic>{
        'call': again.toJson(),
      });
      await _tellManagerScreen(managerId, again, await _ringScreen(again));
      return again;
    }
    final CallRequest call = CallRequest(
      id: newId('call'),
      managerId: managerId,
      managerName: manager.name,
      at: nowIso(),
    );
    state.calls.add(call);
    store.log('call', manager.name, 'استدعى السكرتاريا');
    await _changedFor(managerId, 'call.placed', <String, dynamic>{
      'call': call.toJson(),
    });
    await _tellManagerScreen(managerId, call, await _ringScreen(call));
    return call;
  }

  Future<void> ackCall(String callId, CallAck ack, {String? note}) async {
    final int i = state.calls.indexWhere((CallRequest c) => c.id == callId);
    if (i < 0) return;
    // A call ends once: a second answer or stop for it changes nothing.
    if (!state.calls[i].isOpen) return;
    final CallRequest updated = state.calls[i].copyWith(
      ack: ack,
      ackAt: nowIso(),
      note: note,
    );
    state.calls[i] = updated;
    store.log(
      'call',
      state.secretaryName,
      'الرد على ${updated.managerName}: ${callAckLabels[ack]}',
    );
    await _changedFor(updated.managerId, 'call.acked', <String, dynamic>{
      'call': updated.toJson(),
    });
    // One state, ended once: the screen is told, the retry for a screen that
    // was away stops, and the manager hears whether the screen let go.
    _screenRetry?.cancel();
    _screenRetry = null;
    final bool screenEnded = await _tellScreenAck(updated);
    await _changedFor(updated.managerId, 'call.ended', <String, dynamic>{
      'callId': updated.id,
      'ack': ack.name,
      'screenEnded': screenEnded,
    });
  }

  Future<WorkTask?> createTask(
    String managerId, {
    required String title,
    String details = '',
    String? dueAt,
  }) async {
    final Device? manager = state.deviceById(managerId);
    if (manager == null) return null;
    final String clean = title.trim();
    if (clean.isEmpty) return null;
    final WorkTask task = WorkTask(
      id: newId('task'),
      managerId: managerId,
      managerName: manager.name,
      title: clean,
      details: details.trim(),
      dueAt: dueAt,
      createdAt: nowIso(),
    );
    state.tasks.add(task);
    store.log('task', manager.name, 'طلب مهمة: $clean');
    await _changedFor(managerId, 'task.changed', <String, dynamic>{
      'task': task.toJson(),
    });
    return task;
  }

  Future<void> setTaskDone(String taskId, bool done) async {
    final int i = state.tasks.indexWhere((WorkTask t) => t.id == taskId);
    if (i < 0) return;
    final WorkTask updated = state.tasks[i].copyWith(
      doneAt: done ? nowIso() : '',
    );
    state.tasks[i] = WorkTask(
      id: updated.id,
      managerId: updated.managerId,
      managerName: updated.managerName,
      title: updated.title,
      details: updated.details,
      dueAt: updated.dueAt,
      doneAt: done ? nowIso() : null,
      createdAt: updated.createdAt,
    );
    store.log(
      'task',
      state.secretaryName,
      '${done ? 'خلصت' : 'رجعت'} مهمة: ${updated.title}',
    );
    await _changedFor(
      state.tasks[i].managerId,
      'task.changed',
      <String, dynamic>{'task': state.tasks[i].toJson()},
    );
  }

  Future<Visitor> addVisitor({
    required String name,
    String phone = '',
    String company = '',
    String purpose = '',
    String? hostManagerId,
    String? hostManagerName,
    String note = '',
  }) async {
    final Visitor visitor = Visitor(
      id: newId('vis'),
      name: name.trim(),
      phone: phone.trim(),
      company: company.trim(),
      purpose: purpose.trim(),
      hostManagerId: hostManagerId,
      hostManagerName: hostManagerName,
      at: nowIso(),
      note: note.trim(),
    );
    state.visitors.add(visitor);
    store.log('visitor', state.secretaryName, 'سجّل زائر: ${visitor.name}');
    await _changedLocal('visitor.changed', <String, dynamic>{
      'visitor': visitor.toJson(),
    });
    return visitor;
  }

  /// Takes a visitor off the list for good.
  ///
  /// The visitors list belongs to the secretary, so only her own program may
  /// clear an entry: a manager can ask for a visit but cannot erase the record
  /// of it. The removal goes out to every program that keeps the list, with the
  /// id, so the row goes away instead of staying on the screen.
  Future<void> deleteVisitor(String visitorId) async {
    final int i = state.visitors.indexWhere((Visitor v) => v.id == visitorId);
    if (i < 0) return;
    final Visitor gone = state.visitors.removeAt(i);
    store.log('visitor', state.secretaryName, 'مسح زائر: ${gone.name}');
    await _changedLocal('visitor.changed', <String, dynamic>{
      'visitor': gone.toJson(),
      'deleted': true,
    });
  }

  Future<void> setVisitorStatus(String visitorId, VisitorStatus status) async {
    final int i = state.visitors.indexWhere((Visitor v) => v.id == visitorId);
    if (i < 0) return;
    state.visitors[i] = state.visitors[i].copyWith(status: status);
    store.log(
      'visitor',
      state.secretaryName,
      '${state.visitors[i].name}: ${visitorStatusLabels[status]}',
    );
    await _changedLocal('visitor.changed', <String, dynamic>{
      'visitor': state.visitors[i].toJson(),
    });
  }

  Future<Appointment> addAppointment({
    required String title,
    String withWhom = '',
    required String at,
    int minutes = 30,
    String? managerId,
    String? managerName,
    String notes = '',
  }) async {
    final Appointment appointment = Appointment(
      id: newId('apt'),
      title: title.trim(),
      withWhom: withWhom.trim(),
      at: at,
      minutes: minutes,
      managerId: managerId,
      managerName: managerName,
      notes: notes.trim(),
    );
    state.appointments.add(appointment);
    store.log('appointment', state.secretaryName, 'موعد: ${appointment.title}');
    await _changedLocal('appointment.changed', <String, dynamic>{
      'appointment': appointment.toJson(),
    });
    return appointment;
  }

  Future<void> setAppointmentDone(String id, bool done) async {
    final int i = state.appointments.indexWhere((Appointment a) => a.id == id);
    if (i < 0) return;
    state.appointments[i] = state.appointments[i].copyWith(done: done);
    await _changedLocal('appointment.changed', <String, dynamic>{
      'appointment': state.appointments[i].toJson(),
    });
  }

  Future<void> renameDevice(String managerId, String name) async {
    final String clean = name.trim();
    if (clean.isEmpty) return;
    final int i = state.devices.indexWhere((Device m) => m.id == managerId);
    if (i < 0) return;
    state.devices[i] = state.devices[i].copyWith(name: clean);
    await _changed('devices.changed', <String, dynamic>{
      'devices': _devicesJson(),
      'online': _onlineIds(),
    });
  }

  Future<void> setDeviceBlocked(String managerId, bool blocked) async {
    final int i = state.devices.indexWhere((Device m) => m.id == managerId);
    if (i < 0) return;
    state.devices[i] = state.devices[i].copyWith(blocked: blocked);
    if (blocked) {
      for (final String connId in _socketDevice.keys.toList()) {
        if (_socketDevice[connId] == managerId) {
          final WebSocket? ws = _sockets[connId];
          if (ws != null) {
            _send(ws, <String, dynamic>{'t': 'denied', 'reason': 'blocked'});
            try {
              await ws.close();
            } catch (_) {}
          }
          _sockets.remove(connId);
          _socketDevice.remove(connId);
        }
      }
    }
    store.log(
      'manager',
      state.secretaryName,
      '${blocked ? 'وقفت' : 'رجعت'} المدير ${state.devices[i].name}',
    );
    await _changed('devices.changed', <String, dynamic>{
      'devices': _devicesJson(),
      'online': _onlineIds(),
    });
  }

  /// This device opened one conversation: everything in it is seen now.
  /// One manager's program says it has the message in its hands.
  Future<void> markDelivered(String deviceId, String messageId) async {
    if (messageId.isEmpty) return;
    final int i = state.messages.indexWhere(
      (ChatMessage m) => m.id == messageId,
    );
    if (i < 0) return;
    final ChatMessage m = state.messages[i];
    if (m.fromId == deviceId) return; // a device cannot deliver to itself
    if (!_messageBelongs(m, deviceId)) return;
    if (m.deliveredTo.contains(deviceId)) return;
    final ChatMessage updated = m.copyWith(
      deliveredTo: <String>[...m.deliveredTo, deviceId],
    );
    state.messages[i] = updated;
    await _changedForMany(
      _messageSides(updated),
      'message.new',
      <String, dynamic>{'message': updated.toJson()},
    );
  }

  /// One manager's program says that message was on screen with the
  /// conversation open.
  Future<void> markMessageRead(String deviceId, String messageId) async {
    if (messageId.isEmpty) return;
    final int i = state.messages.indexWhere(
      (ChatMessage m) => m.id == messageId,
    );
    if (i < 0) return;
    final ChatMessage m = state.messages[i];
    if (m.fromId == deviceId) return;
    if (!_messageBelongs(m, deviceId)) return;
    if (m.readBy.contains(deviceId) && m.deliveredTo.contains(deviceId)) return;
    final ChatMessage updated = m.copyWith(
      readBy: m.readBy.contains(deviceId)
          ? m.readBy
          : <String>[...m.readBy, deviceId],
      deliveredTo: m.deliveredTo.contains(deviceId)
          ? m.deliveredTo
          : <String>[...m.deliveredTo, deviceId],
    );
    state.messages[i] = updated;
    await _changedForMany(
      _messageSides(updated),
      'message.new',
      <String, dynamic>{'message': updated.toJson()},
    );
  }

  /// Whether this message was addressed to that device, or posted where every
  /// device can see it.
  bool _messageBelongs(ChatMessage m, String deviceId) {
    if (m.isAnnouncement) return true;
    return m.fromId == deviceId ||
        m.conversationId.split('|').contains(deviceId);
  }

  /// The devices that need to see a change to one message: the two sides of
  /// the conversation, and every device for an announcement.
  List<String> _messageSides(ChatMessage m) {
    if (m.isAnnouncement) {
      return <String>[
        for (final Device d in state.devices)
          if (!d.blocked) d.id,
        selfId,
      ];
    }
    final List<String> sides = <String>[];
    for (final String part in m.conversationId.split('|')) {
      if (part.isEmpty || sides.contains(part)) continue;
      sides.add(part);
    }
    if (!sides.contains(m.fromId)) sides.add(m.fromId);
    return sides;
  }

  Future<void> markRead(String deviceId, String conversationId) async {
    if (conversationId.isEmpty) return;
    bool changed = false;
    for (int i = 0; i < state.messages.length; i++) {
      final ChatMessage m = state.messages[i];
      if (m.conversationId != conversationId) continue;
      if (m.fromId == deviceId) continue;
      if (m.readBy.contains(deviceId)) continue;
      state.messages[i] = m.copyWith(
        readBy: <String>[...m.readBy, deviceId],
        deliveredTo: m.deliveredTo.contains(deviceId)
            ? m.deliveredTo
            : <String>[...m.deliveredTo, deviceId],
      );
      changed = true;
    }
    if (changed) {
      await _changedForMany(
        <String>[deviceId],
        'messages.read',
        <String, dynamic>{
          'conversationId': conversationId,
          'deviceId': deviceId,
        },
      );
    }
  }

  /// Every conversation this device is part of is seen now.
  Future<void> markAllRead(String deviceId) async {
    final Set<String> conversations = <String>{};
    for (final ChatMessage m in state.messages) {
      if (conversationHas(m.conversationId, deviceId)) {
        conversations.add(m.conversationId);
      }
    }
    for (final String c in conversations) {
      await markRead(deviceId, c);
    }
  }

  /// The secretary's own screen opened her conversation with one manager.
  Future<void> markReadForSecretary(String managerId) =>
      markRead(selfId, conversationIdFor(selfId, managerId));
}
