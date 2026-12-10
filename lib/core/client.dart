import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'discovery.dart';
import 'models.dart';
import 'protocol.dart';

/// The manager program's side of the office.
///
/// It searches the local network for the secretary program, connects by
/// itself, and reconnects whenever the connection drops. Nobody types an
/// address.
class ManagerClient extends ChangeNotifier {
  ManagerClient({
    required this.deviceId,
    required this.name,
    required this.device,
  });

  String deviceId;
  String name;
  final String device;

  ServerState? state;
  String phase = 'searching';
  String? problem;

  /// Set when the secretary asked for its pairing code.
  bool needsPairing = false;

  /// The code the owner typed, sent with every hello after that.
  String? pairingCode;
  String? serverHost;
  int? serverPort;
  String? serverId;
  bool blocked = false;
  final List<DiscoveredServer> servers = <DiscoveredServer>[];

  /// The secretary this phone belongs to. Until the owner picks one, the
  /// program only lists what it found and connects to nothing.
  String? chosenServerId;

  /// The name of the chosen secretary, so the screen can say who he is
  /// talking to even before the line is up.
  String? chosenServerName;

  /// A secretary that just answered may only be connected to if it is the one
  /// the owner chose. Never another one behind his back.
  bool mayConnectTo(String serverId) =>
      chosenServerId != null && serverId == chosenServerId;

  /// The owner picked a secretary from the list. This is the only way the
  /// connection moves to a different machine.
  Future<void> chooseServer(DiscoveredServer server) async {
    chosenServerId = server.id;
    chosenServerName = server.secretaryName;
    await connectTo(server);
  }

  /// Asks the network again right now, for the button on the screen.
  ///
  /// The search already repeats on its own; this only shortens the wait when
  /// someone is standing in front of the screen.
  Future<void> rescan() async {
    if (_running) await _scanner.broadcastNow();
  }

  /// The devices the program that listens says are connected right now.
  final Set<String> onlineIds = <String>{};

  /// The conversation the person is looking at right now, if any.
  String? openConversationId;

  /// What this device has already told the secretary program, so the same
  /// confirmation is never sent twice.
  final Set<String> _saidDelivered = <String>{};
  final Set<String> _saidRead = <String>{};

  /// Called when a message lands on this device while the person is not
  /// looking at that conversation. The program plays a sound for it.
  void Function(ChatMessage message)? onMessageArrived;

  /// The office server says whether the reception screen was rung for the
  /// call this device placed: `rung`, and the reason in words when it was not.
  void Function(bool rung, String reason)? onCallScreen;

  /// A call ended, for whatever reason, and whether the reception screen let
  /// go of it too.
  void Function(CallAck ack, bool screenEnded)? onCallEnded;

  final DiscoveryScanner _scanner = DiscoveryScanner();
  WebSocket? _ws;
  Timer? _retry;
  Timer? _helloTimeout;
  Timer? _heartbeat;
  DateTime? _lastPong;
  final List<Map<String, dynamic>> _outbox = <Map<String, dynamic>>[];
  static const int _maxOutbox = 100;
  bool _connecting = false;
  bool _running = false;
  String? _lastHost;
  int? _lastPort;

  bool get online => phase == 'online';

  void start() {
    if (_running) return;
    _running = true;
    _scanner.onFound = _onFound;
    _scanner.start();
    _setPhase('searching');
    final String? host = _lastHost;
    final int? port = _lastPort;
    if (host != null && port != null) {
      _tryConnect(host, port);
    }
  }

  Future<void> stop() async {
    _running = false;
    _retry?.cancel();
    _retry = null;
    _helloTimeout?.cancel();
    _helloTimeout = null;
    await _scanner.stop();
    await _ws?.close();
    _ws = null;
  }

  void setName(String value) {
    final String clean = value.trim();
    if (clean.isEmpty) return;
    name = clean;
    _send(<String, dynamic>{
      't': 'cmd',
      'op': 'device.rename',
      'data': <String, dynamic>{'name': clean},
    });
    notifyListeners();
  }

  void _onFound(DiscoveredServer server) {
    // Keep every secretary that answered, by name: the manager picks the one
    // he is talking to.
    final int i = servers.indexWhere((DiscoveredServer s) => s.id == server.id);
    if (i >= 0) {
      servers[i] = server;
    } else {
      servers.add(server);
    }
    servers.removeWhere(
      (DiscoveredServer s) =>
          s.seenAt != null &&
          DateTime.now().difference(s.seenAt!).inSeconds > 60,
    );
    if (online || _connecting || blocked) return;
    // Only the secretary the owner picked is connected to, so a second
    // secretary answering on the same network can never take the screen.
    if (!mayConnectTo(server.id)) return;
    // Keep the address the network just gave us, so a retry never keeps
    // knocking on an address the secretary no longer has.
    _lastHost = server.host;
    _lastPort = server.port;
    _tryConnect(server.host, server.port);
  }

  /// Asks the secretary every few seconds whether the line is still alive.
  /// Without this a dead Wi-Fi connection still looks connected.
  void _startHeartbeat() {
    _heartbeat?.cancel();
    _lastPong = DateTime.now();
    _heartbeat = Timer.periodic(const Duration(seconds: 10), (_) {
      final DateTime? last = _lastPong;
      if (last == null || DateTime.now().difference(last).inSeconds > 25) {
        _onClosed();
        return;
      }
      _send(<String, dynamic>{
        't': 'cmd',
        'op': 'ping',
        'data': <String, dynamic>{},
      }, queue: false);
    });
  }

  void _flushOutbox() {
    if (_outbox.isEmpty) return;
    final List<Map<String, dynamic>> pending = List<Map<String, dynamic>>.from(
      _outbox,
    );
    _outbox.clear();
    for (final Map<String, dynamic> message in pending) {
      _send(message, queue: false);
    }
    notifyListeners();
  }

  Future<void> _tryConnect(String host, int port) async {
    if (_connecting || !_running) return;
    _connecting = true;
    _setPhase('connecting');
    try {
      final WebSocket ws = await WebSocket.connect('ws://$host:$port/ws')
          .timeout(const Duration(seconds: 4));
      _ws = ws;
      _lastHost = host;
      _lastPort = port;
      serverHost = host;
      serverPort = port;
      ws.listen(
        _onData,
        onDone: _onClosed,
        onError: (Object _) => _onClosed(),
        cancelOnError: true,
      );
      _send(
        <String, dynamic>{
          't': 'hello',
          'deviceId': deviceId,
          'name': name,
          'device': device,
          'role': Device.roleManager,
          'v': Protocol.version,
          if (pairingCode != null) 'code': pairingCode,
        },
        queue: false,
        force: true,
      );
      // A version warning stays on screen until the two programs match.
      if (problem != Protocol.versionMismatchText) problem = null;
      // Only a real answer from the secretary counts as connected.
      _helloTimeout?.cancel();
      _helloTimeout = Timer(const Duration(seconds: 6), () {
        if (phase != 'online') {
          _onClosed();
        }
      });
    } catch (_) {
      _setPhase('searching');
      _scheduleRetry();
    } finally {
      _connecting = false;
    }
  }

  /// Connects to the secretary the manager picked from the list.
  Future<void> connectTo(DiscoveredServer server) async {
    _running = true;
    _lastHost = server.host;
    _lastPort = server.port;
    if (online) {
      await _ws?.close();
      _ws = null;
      phase = 'searching';
    }
    await _tryConnect(server.host, server.port);
  }

  /// Used by tests to skip the network search.
  Future<void> connectDirect(String host, int port, {String? code}) async {
    if (code != null) pairingCode = code;
    _running = true;
    _lastHost = host;
    _lastPort = port;
    await _tryConnect(host, port);
  }

  void _onClosed() {
    _ws = null;
    _helloTimeout?.cancel();
    _helloTimeout = null;
    _heartbeat?.cancel();
    _heartbeat = null;
    if (blocked) {
      _setPhase('blocked');
      return;
    }
    _setPhase('searching');
    _scheduleRetry();
  }

  void _scheduleRetry() {
    _retry?.cancel();
    _retry = Timer(Protocol.reconnectDelay, () {
      if (!_running || blocked) return;
      final String? host = _lastHost;
      final int? port = _lastPort;
      if (host != null && port != null) {
        _tryConnect(host, port);
      } else {
        _scanner.broadcastNow();
      }
    });
  }

  void _onData(Object? raw) {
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
    switch (type) {
      case 'hello.ok':
        _helloTimeout?.cancel();
        if (j['v'] != Protocol.version) {
          // An answer from another release is not a connection: half the
          // features would be missing and the marks would lie.
          problem = Protocol.versionMismatchText;
          _onClosed();
          return;
        }
        final Object? snapshot = j['snapshot'];
        if (snapshot is! Map) {
          // A hello without a snapshot is not a connection: try again.
          _onClosed();
          return;
        }
        state = ServerState.fromJson(Map<String, dynamic>.from(snapshot));
        serverId = ((j['server'] as Map?)?['id'] as String?) ?? serverId;
        blocked = false;
        _startHeartbeat();
        _setPhase('online');
        _flushOutbox();
        // A new connection confirms everything again: a mark sent on the old
        // one may never have reached the office, and the guard that stops the
        // same mark going out twice must not keep it unsaid for good.
        _saidRead.clear();
        _saidDelivered.clear();
        _confirmWhatThisDeviceHas();
        return;
      case 'pong':
        _lastPong = DateTime.now();
        return;
      case 'pairing.required':
        needsPairing = true;
        problem = 'البرنامج محتاج كود الاقتران اللي على شاشة السكرتاريا.';
        _setPhase('pairing');
        return;
      case 'denied':
        if ((j['reason'] as String?) == 'slow') {
          // Too many commands in a minute: the line stays, the program just
          // asks him to slow down.
          problem = 'بعّد شوية وجرب تاني، الجهاز بعت طلبات أكتر من اللازم';
          return;
        }
        if ((j['reason'] as String?) == 'version') {
          blocked = false;
          problem = Protocol.versionMismatchText;
          _setPhase('searching');
          return;
        }
        blocked = (j['reason'] as String?) == 'blocked';
        problem = blocked
            ? 'الجهاز ده موقوف من شاشة السكرتاريا. افتحه من هناك.'
            : 'السكرتاريا رفضت الاتصال. استنى شوية وجرب تاني.';
        _setPhase(blocked ? 'blocked' : 'searching');
        return;
      case 'event':
        final String event = (j['name'] as String?) ?? '';
        final Map<String, dynamic> data = j['data'] is Map
            ? Map<String, dynamic>.from(j['data'] as Map)
            : <String, dynamic>{};
        _applyEvent(event, data);
        _confirmWhatThisDeviceHas();
        return;
      default:
        return;
    }
  }

  void _applyEvent(String event, Map<String, dynamic> data) {
    final ServerState? s = state;
    if (s == null) return;
    switch (event) {
      case 'status.changed':
        s.status = secretaryStatusFromKey(data['status']);
        s.statusAt = (data['statusAt'] as String?) ?? s.statusAt;
        break;
      case 'secretary.changed':
        s.secretaryName = (data['name'] as String?) ?? s.secretaryName;
        break;
      case 'message.new':
        if (data['message'] is Map) {
          final ChatMessage m = ChatMessage.fromJson(
            Map<String, dynamic>.from(data['message'] as Map),
          );
          final int i = s.messages.indexWhere((ChatMessage x) => x.id == m.id);
          final bool isNew = i < 0;
          if (isNew) {
            s.messages.add(m);
          } else {
            s.messages[i] = m;
          }
          // Only this device's own conversation with the sender, or the
          // announcements everybody reads. A message between two other
          // devices never makes this program ring.
          final bool mine =
              m.isAnnouncement ||
              m.conversationId == conversationIdFor(deviceId, m.fromId);
          if (isNew &&
              m.fromId != deviceId &&
              mine &&
              m.conversationId != openConversationId) {
            onMessageArrived?.call(m);
          }
        }
        break;
      case 'messages.read':
        final String conversationId = (data['conversationId'] as String?) ?? '';
        final String readerId = (data['deviceId'] as String?) ?? '';
        if (conversationId.isEmpty || readerId.isEmpty) break;
        for (int i = 0; i < s.messages.length; i++) {
          final ChatMessage m = s.messages[i];
          if (m.conversationId != conversationId) continue;
          if (m.readBy.contains(readerId)) continue;
          s.messages[i] = m.copyWith(readBy: <String>[...m.readBy, readerId]);
        }
        break;
      case 'call.screen':
        onCallScreen?.call(
          data['rung'] == true,
          (data['reason'] as String?) ?? '',
        );
        break;
      case 'call.ended':
        onCallEnded?.call(
          callAckFromKey(data['ack']),
          data['screenEnded'] == true,
        );
        break;
      case 'call.placed':
      case 'call.acked':
        if (data['call'] is Map) {
          final CallRequest c = CallRequest.fromJson(
            Map<String, dynamic>.from(data['call'] as Map),
          );
          final int i = s.calls.indexWhere((CallRequest x) => x.id == c.id);
          if (i >= 0) {
            s.calls[i] = c;
          } else {
            s.calls.add(c);
          }
        }
        break;
      case 'task.changed':
        if (data['task'] is Map) {
          final WorkTask t = WorkTask.fromJson(
            Map<String, dynamic>.from(data['task'] as Map),
          );
          final int i = s.tasks.indexWhere((WorkTask x) => x.id == t.id);
          if (i >= 0) {
            s.tasks[i] = t;
          } else {
            s.tasks.add(t);
          }
        }
        break;
      case 'visitor.changed':
        if (data['deleted'] == true && data['visitor'] is Map) {
          final String gone =
              (Map<String, dynamic>.from(data['visitor'] as Map)['id']
                  as String?) ??
              '';
          s.visitors.removeWhere((Visitor x) => x.id == gone);
          notifyListeners();
          break;
        }
        if (data['visitor'] is Map) {
          final Visitor v = Visitor.fromJson(
            Map<String, dynamic>.from(data['visitor'] as Map),
          );
          final int i = s.visitors.indexWhere((Visitor x) => x.id == v.id);
          if (i >= 0) {
            s.visitors[i] = v;
          } else {
            s.visitors.add(v);
          }
        }
        break;
      case 'appointment.changed':
        if (data['appointment'] is Map) {
          final Appointment a = Appointment.fromJson(
            Map<String, dynamic>.from(data['appointment'] as Map),
          );
          final int i = s.appointments.indexWhere(
            (Appointment x) => x.id == a.id,
          );
          if (i >= 0) {
            s.appointments[i] = a;
          } else {
            s.appointments.add(a);
          }
        }
        break;
      case 'devices.changed':
        if (data['devices'] is List) {
          s.devices = <Device>[
            for (final Object? item in data['devices'] as List)
              if (item is Map) Device.fromJson(Map<String, dynamic>.from(item)),
          ];
        }
        if (data['online'] is List) {
          onlineIds
            ..clear()
            ..addAll(<String>[
              for (final Object? id in data['online'] as List)
                if (id is String) id,
            ]);
        }
        break;
      default:
        return;
    }
    notifyListeners();
  }

  void _setPhase(String value) {
    phase = value;
    notifyListeners();
  }

  /// Sends now, or holds the command until the line is back: a message typed
  /// while the Wi-Fi was down is delivered when it returns, not lost.
  void _send(
    Map<String, dynamic> message, {
    bool queue = true,
    bool force = false,
  }) {
    final WebSocket? ws = _ws;
    final bool ready = ws != null && (force || phase == 'online');
    if (!ready) {
      if (queue) _hold(message);
      return;
    }
    try {
      ws.add(jsonEncode(message));
    } catch (_) {
      if (queue) _hold(message);
    }
  }

  void _hold(Map<String, dynamic> message) {
    if (message['t'] != 'cmd') return;
    if (_outbox.length >= _maxOutbox) _outbox.removeAt(0);
    _outbox.add(message);
    notifyListeners();
  }

  /// How many commands are waiting for the connection to come back.
  int get waiting => _outbox.length;

  /// The owner typed the code from the secretary's screen.
  Future<void> pairWith(String code) async {
    pairingCode = code.trim();
    needsPairing = false;
    problem = null;
    final String? host = _lastHost;
    final int? port = _lastPort;
    if (host == null || port == null) return;
    await _ws?.close();
    _ws = null;
    await _tryConnect(host, port);
  }

  /// Tries the held commands right now, for the «جرب تاني» button.
  void flushNow() {
    if (!online) return;
    _flushOutbox();
  }

  // ------------------------------------------------------------- commands

  /// Sends a private message to one device on the network.
  Future<void> sendTo(
    String toId, {
    required String text,
    String? fileId,
    String? fileName,
    String? fileMime,
    int? fileSize,
    String? queuedAt,
    String? clientId,
  }) async {
    _send(<String, dynamic>{
      't': 'cmd',
      'op': 'message.send',
      'data': <String, dynamic>{
        'toId': toId,
        'text': text,
        'queuedAt': queuedAt,
        // The id is made here, once: if this command is held and sent again,
        // it is the same message, not a second copy.
        'clientId': clientId ?? newId('msg'),
        'fileId': fileId,
        'fileName': fileName,
        'fileMime': fileMime,
        'fileSize': fileSize,
      },
    });
  }

  /// Posts in the general announcements that every device sees.
  Future<void> announce({
    required String text,
    String? fileId,
    String? fileName,
    String? fileMime,
    int? fileSize,
    String? queuedAt,
    String? clientId,
  }) async {
    _send(<String, dynamic>{
      't': 'cmd',
      'op': 'announce.send',
      'data': <String, dynamic>{
        'text': text,
        'queuedAt': queuedAt,
        'clientId': clientId ?? newId('msg'),
        'fileId': fileId,
        'fileName': fileName,
        'fileMime': fileMime,
        'fileSize': fileSize,
      },
    });
  }

  /// Stops the call this device placed, on the office and on the screen.
  void stopCall(String callId) {
    _send(<String, dynamic>{
      't': 'cmd',
      'op': 'call.stop',
      'data': <String, dynamic>{'callId': callId},
    });
  }

  /// Answers a bell call: the secretary is on his way, or he is busy. Only the
  /// secretary's own program sends this.
  void ackCall(String callId, CallAck ack, {String? note}) {
    _send(<String, dynamic>{
      't': 'cmd',
      'op': 'call.ack',
      'data': <String, dynamic>{
        'callId': callId,
        'ack': ack.name,
        if (note != null) 'note': note,
      },
    });
  }

  /// The desk's own actions. The server refuses them from any other program.
  void setSecretaryName(String name) {
    _send(<String, dynamic>{
      't': 'cmd',
      'op': 'secretary.rename',
      'data': <String, dynamic>{'name': name},
    });
  }

  void renameOtherDevice(String deviceId, String name) {
    _send(<String, dynamic>{
      't': 'cmd',
      'op': 'device.renameOther',
      'data': <String, dynamic>{'deviceId': deviceId, 'name': name},
    });
  }

  void setDeviceBlocked(String deviceId, bool blocked) {
    _send(<String, dynamic>{
      't': 'cmd',
      'op': 'device.block',
      'data': <String, dynamic>{'deviceId': deviceId, 'blocked': blocked},
    });
  }

  /// Clears one visitor off the list. Only the secretary's own program may do
  /// it; a manager's program asking is refused by the office server.
  void deleteVisitor(String visitorId) {
    _send(<String, dynamic>{
      't': 'cmd',
      'op': 'visitor.delete',
      'data': <String, dynamic>{'visitorId': visitorId},
    });
  }

  void addVisitor({
    required String name,
    String phone = '',
    String company = '',
    String purpose = '',
    String? hostManagerId,
    String? hostManagerName,
  }) {
    _send(<String, dynamic>{
      't': 'cmd',
      'op': 'visitor.add',
      'data': <String, dynamic>{
        'name': name,
        'phone': phone,
        'company': company,
        'purpose': purpose,
        if (hostManagerId != null) 'hostManagerId': hostManagerId,
        if (hostManagerName != null) 'hostManagerName': hostManagerName,
      },
    });
  }

  void addAppointment({
    required String title,
    String withWhom = '',
    required String at,
    int minutes = 30,
    String notes = '',
    String? managerId,
    String? managerName,
  }) {
    _send(<String, dynamic>{
      't': 'cmd',
      'op': 'appointment.add',
      'data': <String, dynamic>{
        'title': title,
        'withWhom': withWhom,
        'at': at,
        'minutes': minutes,
        'notes': notes,
        if (managerId != null) 'managerId': managerId,
        if (managerName != null) 'managerName': managerName,
      },
    });
  }

  void placeCall() {
    _send(<String, dynamic>{
      't': 'cmd',
      'op': 'call.place',
      'data': <String, dynamic>{},
    });
  }

  void createTask({required String title, String details = '', String? dueAt}) {
    _send(<String, dynamic>{
      't': 'cmd',
      'op': 'task.create',
      'data': <String, dynamic>{
        'title': title,
        'details': details,
        'dueAt': dueAt,
      },
    });
  }

  void setTaskDone(String taskId, bool done) {
    _send(<String, dynamic>{
      't': 'cmd',
      'op': 'task.setDone',
      'data': <String, dynamic>{'taskId': taskId, 'done': done},
    });
  }

  /// Everything in one conversation is seen now.
  /// The screen tells the client which conversation is open, so a message in
  /// it counts as read and a message anywhere else only counts as delivered.
  void setOpenConversation(String? conversationId) {
    openConversationId = conversationId;
    _confirmWhatThisDeviceHas();
    // The conversation-level mark goes out with the per-message one, exactly
    // like the conversation screen does. It is what clears a message whose
    // per-message mark never landed, and it does not depend on this program
    // and the office agreeing on the id of every message.
    if (conversationId != null && conversationId.isNotEmpty) {
      markRead(conversationId);
    }
  }

  /// Confirms to the secretary program what this device really has: delivery
  /// for everything stored here, and read for what is open on screen. It runs
  /// after every change, so marks never run ahead of the truth.
  void _confirmWhatThisDeviceHas() {
    final ServerState? s = state;
    if (s == null || _ws == null) return;
    final String? open = openConversationId;
    for (final ChatMessage m in s.messages) {
      if (m.fromId == deviceId) continue;
      if (!conversationHas(m.conversationId, deviceId)) continue;
      final bool onScreen = open != null && m.conversationId == open;
      if (onScreen) {
        if (m.readBy.contains(deviceId) || _saidRead.contains(m.id)) continue;
        _saidRead.add(m.id);
        _send(<String, dynamic>{
          't': 'cmd',
          'op': 'message.read',
          'data': <String, dynamic>{'messageId': m.id},
        });
        continue;
      }
      if (m.deliveredTo.contains(deviceId) || _saidDelivered.contains(m.id)) {
        continue;
      }
      _saidDelivered.add(m.id);
      _send(<String, dynamic>{
        't': 'cmd',
        'op': 'message.delivered',
        'data': <String, dynamic>{'messageId': m.id},
      });
    }
  }

  void markRead(String conversationId) {
    _send(<String, dynamic>{
      't': 'cmd',
      'op': 'messages.read',
      'data': <String, dynamic>{'conversationId': conversationId},
    });
  }

  /// Everything this device has waiting, in every conversation.
  void markAllRead() {
    _send(<String, dynamic>{
      't': 'cmd',
      'op': 'messages.readAll',
      'data': <String, dynamic>{},
    });
  }

  // ---------------------------------------------------------------- files

  /// Why the last file upload failed, in words that say what to do about it.
  /// Null when the file went through.
  String? lastFileError;

  /// Sends one file to the secretary program and returns its stored id.
  ///
  /// The file goes up as it sits on the disk, never through memory, so the
  /// size of it is the disk's business and not the program's. When it does
  /// not go through, [lastFileError] says why and what to do.
  Future<Map<String, dynamic>?> uploadFile({
    required String path,
    required String name,
    required String mime,
  }) async {
    lastFileError = null;
    final String? host = serverHost;
    final int? port = serverPort;
    if (host == null || port == null) {
      lastFileError =
          'البرنامج مش متصل بالسكرتارية دلوقتي. اتأكد إن الاتصال شغال '
          '(اللمبة الخضرا فوق) وبعدها ابعت الملف تاني.';
      return null;
    }
    final File f = File(path);
    int length;
    try {
      length = await f.length();
    } catch (_) {
      lastFileError =
          'الملف مش مقروء من مكانه ($path). انقله لمجلد على الجهاز أو على '
          'الفلاشة، وبعدها اختاره تاني.';
      return null;
    }
    final HttpClient http = HttpClient();
    try {
      final Uri uri = Uri(
        scheme: 'http',
        host: host,
        port: port,
        path: '/files',
        queryParameters: <String, String>{'name': name, 'mime': mime},
      );
      final HttpClientRequest req = await http.postUrl(uri);
      req.headers.contentLength = length;
      await req.addStream(f.openRead());
      final HttpClientResponse res = await req.close();
      final String body = await res.transform(utf8.decoder).join();
      if (res.statusCode != HttpStatus.ok) {
        lastFileError = _refusal(body) ??
            'السكرتارية رفضت الملف (رد رقم ${res.statusCode}). جرّب تاني، '
                'ولو فضلت المشكلة قول للسكرتارية تشوف قرص جهازها.';
        return null;
      }
      final Object? decoded = jsonDecode(body);
      if (decoded is! Map) {
        lastFileError =
            'السكرتارية استلمت الملف بس ردها مش مفهوم. ابعت الملف تاني.';
        return null;
      }
      return Map<String, dynamic>.from(decoded);
    } on SocketException {
      lastFileError =
          'الاتصال بالسكرتارية اتقطع والملف كان بيروح. اتأكد إن الجهازين على '
          'نفس الشبكة وبعدها ابعت الملف تاني.';
      return null;
    } on HttpException {
      lastFileError =
          'الرفع وقف في النص. جرّب تاني، ولو وقف في نفس المكان شوف مساحة '
          'قرص جهاز السكرتارية.';
      return null;
    } catch (e) {
      lastFileError = 'الملف مش اتبعت ($e). جرّب تاني.';
      return null;
    } finally {
      http.close(force: true);
    }
  }

  /// The reason the office gave for refusing a file, if it gave one.
  static String? _refusal(String body) {
    try {
      final Object? raw = jsonDecode(body);
      if (raw is! Map) return null;
      final String why = (raw['error'] as String?)?.trim() ?? '';
      final String fix = (raw['fix'] as String?)?.trim() ?? '';
      final String both = <String>[why, fix].where((String s) => s.isNotEmpty)
          .join(' ');
      return both.isEmpty ? null : both;
    } catch (_) {
      return null;
    }
  }

  /// Saves one attachment the secretary sent, and returns the saved path.
  Future<String?> downloadFile({
    required String fileId,
    required String name,
    required String directory,
  }) async {
    final String? host = serverHost;
    final int? port = serverPort;
    if (host == null || port == null) return null;
    final HttpClient http = HttpClient();
    try {
      final Uri uri = Uri(
        scheme: 'http',
        host: host,
        port: port,
        path: '/files/$fileId',
      );
      final HttpClientRequest req = await http.getUrl(uri);
      final HttpClientResponse res = await req.close();
      if (res.statusCode != HttpStatus.ok) return null;
      final Directory dir = Directory(directory);
      await dir.create(recursive: true);
      // The name comes from another program: keep the last part of it only,
      // so it can never write outside the downloads folder.
      String safe = name.trim().replaceAll('\\', '/');
      final int cut = safe.lastIndexOf('/');
      if (cut >= 0) safe = safe.substring(cut + 1);
      safe = safe.replaceAll('..', '_').replaceAll(':', '_');
      if (safe.isEmpty) safe = fileId;
      final File out = File('${dir.path}${Platform.pathSeparator}$safe');
      final IOSink sink = out.openWrite();
      await res.pipe(sink);
      return out.path;
    } catch (_) {
      return null;
    } finally {
      http.close(force: true);
    }
  }

  // -------------------------------------------------------------- helpers

  /// The other devices on the network: who this device can talk to.
  List<Device> get otherDevices {
    final ServerState? s = state;
    if (s == null) return <Device>[];
    return s.othersOf(deviceId);
  }

  bool isOnline(String id) {
    if (onlineIds.contains(id)) return true;
    // The program that listens is the one this program is talking to: it is
    // online exactly while the connection is up, and it does not list itself
    // among the devices that came and went.
    final ServerState? s = state;
    if (s == null) return false;
    final Device? d = s.deviceById(id);
    if (d != null && d.isSecretary) return phase == 'online';
    if (id == serverId) return phase == 'online';
    return false;
  }

  List<ChatMessage> messagesWith(String otherId) {
    final ServerState? s = state;
    if (s == null) return <ChatMessage>[];
    return s.messagesIn(conversationIdFor(deviceId, otherId));
  }

  List<ChatMessage> get announcements {
    final ServerState? s = state;
    if (s == null) return <ChatMessage>[];
    return s.messagesIn(announcementsId);
  }

  int unreadWith(String otherId) {
    final ServerState? s = state;
    if (s == null) return 0;
    return s.unreadIn(deviceId, conversationIdFor(deviceId, otherId));
  }

  int get unreadAnnouncements {
    final ServerState? s = state;
    if (s == null) return 0;
    return s.unreadIn(deviceId, announcementsId);
  }

  /// Everything waiting in this device's own conversations, for the badge on
  /// the messages tab.
  ///
  /// An announcement is not counted here: it has its own icon and its own
  /// badge, and counting it twice is what put the same number over both.
  int get myUnread {
    final ServerState? s = state;
    if (s == null) return 0;
    return s.messages
        .where(
          (ChatMessage m) =>
              m.conversationId != announcementsId &&
              conversationHas(m.conversationId, deviceId) &&
              m.fromId != deviceId &&
              !m.readBy.contains(deviceId),
        )
        .length;
  }

  List<WorkTask> get myTasks {
    final ServerState? s = state;
    if (s == null) return <WorkTask>[];
    return s.tasks.where((WorkTask t) => t.managerId == deviceId).toList();
  }

  /// The call this device placed that nobody answered and that is now missed.
  CallRequest? get myMissedCall {
    final ServerState? s = state;
    final CallRequest? c = myOpenCall;
    if (s == null || c == null) return null;
    return s.isMissed(c, DateTime.now()) ? c : null;
  }

  CallRequest? get myOpenCall {
    final ServerState? s = state;
    if (s == null) return null;
    for (final CallRequest c in s.calls.reversed) {
      if (c.managerId == deviceId) return c;
    }
    return null;
  }
}
