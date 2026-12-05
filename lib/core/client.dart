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
  String? serverHost;
  int? serverPort;
  String? serverId;
  bool blocked = false;
  final List<DiscoveredServer> servers = <DiscoveredServer>[];

  final DiscoveryScanner _scanner = DiscoveryScanner();
  WebSocket? _ws;
  Timer? _retry;
  Timer? _helloTimeout;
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
      'op': 'manager.rename',
      'data': <String, dynamic>{'name': clean},
    });
    notifyListeners();
  }

  void _onFound(DiscoveredServer server) {
    servers.clear();
    servers.add(server);
    if (online || _connecting) return;
    if (blocked) return;
    _tryConnect(server.host, server.port);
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
      _send(<String, dynamic>{
        't': 'hello',
        'deviceId': deviceId,
        'name': name,
        'device': device,
      });
      problem = null;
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

  /// Used by tests to skip the network search.
  Future<void> connectDirect(String host, int port) async {
    _running = true;
    _lastHost = host;
    _lastPort = port;
    await _tryConnect(host, port);
  }

  void _onClosed() {
    _ws = null;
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
        final Object? snapshot = j['snapshot'];
        if (snapshot is Map) {
          state = ServerState.fromJson(Map<String, dynamic>.from(snapshot));
        }
        serverId = ((j['server'] as Map?)?['id'] as String?) ?? serverId;
        blocked = false;
        _setPhase('online');
        return;
      case 'denied':
        blocked = (j['reason'] as String?) == 'blocked';
        problem = blocked
            ? 'السكرتيرة موقفة الجهاز ده. كلميها تفكّه من شاشتها.'
            : 'السكرتيرة رفضت الاتصال.';
        _setPhase(blocked ? 'blocked' : 'searching');
        return;
      case 'event':
        final String event = (j['name'] as String?) ?? '';
        final Map<String, dynamic> data = j['data'] is Map
            ? Map<String, dynamic>.from(j['data'] as Map)
            : <String, dynamic>{};
        _applyEvent(event, data);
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
          final ChatMessage m =
              ChatMessage.fromJson(Map<String, dynamic>.from(data['message'] as Map));
          final int i = s.messages.indexWhere((ChatMessage x) => x.id == m.id);
          if (i >= 0) {
            s.messages[i] = m;
          } else {
            s.messages.add(m);
          }
        }
        break;
      case 'messages.read':
        final String managerId = (data['managerId'] as String?) ?? '';
        for (int i = 0; i < s.messages.length; i++) {
          if (s.messages[i].managerId == managerId && !s.messages[i].fromManager) {
            s.messages[i] = s.messages[i].copyWith(read: true);
          }
        }
        break;
      case 'call.placed':
      case 'call.acked':
        if (data['call'] is Map) {
          final CallRequest c =
              CallRequest.fromJson(Map<String, dynamic>.from(data['call'] as Map));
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
          final WorkTask t =
              WorkTask.fromJson(Map<String, dynamic>.from(data['task'] as Map));
          final int i = s.tasks.indexWhere((WorkTask x) => x.id == t.id);
          if (i >= 0) {
            s.tasks[i] = t;
          } else {
            s.tasks.add(t);
          }
        }
        break;
      case 'visitor.changed':
        if (data['visitor'] is Map) {
          final Visitor v =
              Visitor.fromJson(Map<String, dynamic>.from(data['visitor'] as Map));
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
              Map<String, dynamic>.from(data['appointment'] as Map));
          final int i = s.appointments.indexWhere((Appointment x) => x.id == a.id);
          if (i >= 0) {
            s.appointments[i] = a;
          } else {
            s.appointments.add(a);
          }
        }
        break;
      case 'managers.changed':
        if (data['managers'] is List) {
          s.managers = <ManagerDevice>[
            for (final Object? item in data['managers'] as List)
              if (item is Map) ManagerDevice.fromJson(Map<String, dynamic>.from(item)),
          ];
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

  void _send(Map<String, dynamic> message) {
    final WebSocket? ws = _ws;
    if (ws == null) return;
    try {
      ws.add(jsonEncode(message));
    } catch (_) {}
  }

  // ------------------------------------------------------------- commands

  Future<void> sendMessage({
    required String text,
    String? fileId,
    String? fileName,
    String? fileMime,
    int? fileSize,
  }) async {
    _send(<String, dynamic>{
      't': 'cmd',
      'op': 'message.send',
      'data': <String, dynamic>{
        'text': text,
        'fileId': fileId,
        'fileName': fileName,
        'fileMime': fileMime,
        'fileSize': fileSize,
      },
    });
  }

  void placeCall() {
    _send(<String, dynamic>{'t': 'cmd', 'op': 'call.place', 'data': <String, dynamic>{}});
  }

  void createTask({required String title, String details = '', String? dueAt}) {
    _send(<String, dynamic>{
      't': 'cmd',
      'op': 'task.create',
      'data': <String, dynamic>{'title': title, 'details': details, 'dueAt': dueAt},
    });
  }

  void setTaskDone(String taskId, bool done) {
    _send(<String, dynamic>{
      't': 'cmd',
      'op': 'task.setDone',
      'data': <String, dynamic>{'taskId': taskId, 'done': done},
    });
  }

  void markRead() {
    _send(<String, dynamic>{'t': 'cmd', 'op': 'messages.read', 'data': <String, dynamic>{}});
  }

  // ---------------------------------------------------------------- files

  /// Sends one file to the secretary program and returns its stored id.
  Future<Map<String, dynamic>?> uploadFile({
    required String path,
    required String name,
    required String mime,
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
        path: '/files',
        queryParameters: <String, String>{'name': name, 'mime': mime},
      );
      final HttpClientRequest req = await http.postUrl(uri);
      final File f = File(path);
      req.headers.contentLength = await f.length();
      await req.addStream(f.openRead());
      final HttpClientResponse res = await req.close();
      final String body = await res.transform(utf8.decoder).join();
      if (res.statusCode != HttpStatus.ok) return null;
      final Object? decoded = jsonDecode(body);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    } finally {
      http.close(force: true);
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
      final String safe = name.trim().isEmpty ? fileId : name.trim();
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

  List<ChatMessage> get myMessages {
    final ServerState? s = state;
    if (s == null) return <ChatMessage>[];
    return s.messages
        .where((ChatMessage m) => m.managerId == deviceId)
        .toList();
  }

  int get myUnread {
    final ServerState? s = state;
    if (s == null) return 0;
    return s.messages
        .where((ChatMessage m) => m.managerId == deviceId && !m.fromManager && !m.read)
        .length;
  }

  List<WorkTask> get myTasks {
    final ServerState? s = state;
    if (s == null) return <WorkTask>[];
    return s.tasks.where((WorkTask t) => t.managerId == deviceId).toList();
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
