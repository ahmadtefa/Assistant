import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'discovery.dart';
import 'models.dart';
import 'protocol.dart';
import 'store.dart';

/// The hub of the office: the secretary program runs this.
///
/// It owns the data, answers the manager programs over the local network, and
/// carries their messages, bell calls and tasks. It never talks to the
/// internet.
class AssistantServer {
  AssistantServer(this.store);

  final Store store;

  HttpServer? _http;
  DiscoveryResponder? _discovery;
  final Map<String, WebSocket> _sockets = <String, WebSocket>{};
  final Map<String, String> _socketManager = <String, String>{};
  int port = Protocol.tcpPort;
  String? lastError;

  /// Called for every change so the secretary's own screen can redraw.
  void Function(String event, Map<String, dynamic> data)? onEvent;

  ServerState get state => store.state;
  bool get running => _http != null;
  int get connectedManagers => _socketManager.length;

  /// What one manager may see: his own conversation and his own tasks only.
  /// Not his colleagues' messages, not the visitors, not the log.
  Map<String, dynamic> snapshotFor(String managerId) {
    final ManagerDevice? me = state.managerById(managerId);
    return <String, dynamic>{
      'serverId': state.serverId,
      'secretaryName': state.secretaryName,
      'status': state.status.name,
      'statusAt': state.statusAt,
      'managers': me == null ? <Object>[] : <Object>[me.toJson()],
      'messages': state.messages
          .where((ChatMessage m) => m.managerId == managerId)
          .map((ChatMessage m) => m.toJson())
          .toList(),
      'calls': state.calls
          .where((CallRequest c) => c.managerId == managerId)
          .map((CallRequest c) => c.toJson())
          .toList(),
      'tasks': state.tasks
          .where((WorkTask t) => t.managerId == managerId)
          .map((WorkTask t) => t.toJson())
          .toList(),
      'visitors': <Object>[],
      'appointments': <Object>[],
      'log': <Object>[],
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

  Future<void> start({int? preferredPort}) async {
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
      lastError = 'مش قادر أفتح منفذ الشبكة ($first). يمكن برنامج تاني واخده.';
      return;
    }
    lastError = null;
    _http!.listen(
      _handleRequest,
      onError: (Object _) {},
      cancelOnError: false,
    );
    _discovery = DiscoveryResponder();
    final bool listening = await _discovery!.start(info: discoveryInfo);
    if (!listening) {
      lastError = 'التعارف التلقائي مش شغال: منفذ UDP '
          '${Protocol.udpPort} مشغول ببرنامج تاني.';
    }
  }

  Future<void> stop() async {
    _discovery?.stop();
    for (final WebSocket ws in _sockets.values.toList()) {
      try {
        await ws.close();
      } catch (_) {}
    }
    _sockets.clear();
    _socketManager.clear();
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
        const int maxBytes = 25 * 1024 * 1024;
        if (req.contentLength > maxBytes) {
          req.response.statusCode = HttpStatus.requestEntityTooLarge;
          await req.response.close();
          return;
        }
        final BytesBuilder builder = BytesBuilder(copy: false);
        await for (final List<int> chunk in req) {
          builder.add(chunk);
        }
        final List<int> bytes = builder.takeBytes();
        if (bytes.length > maxBytes) {
          req.response.statusCode = HttpStatus.requestEntityTooLarge;
          await req.response.close();
          return;
        }
        final String name =
            req.uri.queryParameters['name'] ?? 'file';
        final String mime =
            req.uri.queryParameters['mime'] ?? 'application/octet-stream';
        final String id = newId('f');
        await store.writeFile(id, bytes);
        await _json(req.response, <String, dynamic>{
          'id': id,
          'name': name,
          'mime': mime,
          'size': bytes.length,
        });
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
    final String? managerId = _socketManager.remove(connId);
    if (managerId != null) {
      _touchManager(managerId);
    }
  }

  void _touchManager(String managerId) {
    final int i = state.managers.indexWhere((ManagerDevice m) => m.id == managerId);
    if (i >= 0) {
      state.managers[i] = state.managers[i].copyWith(lastSeen: nowIso());
    }
    _changed('managers.changed',
        <String, dynamic>{'managers': _managersJson(), 'online': _onlineIds()});
  }

  List<Map<String, dynamic>> _managersJson() =>
      state.managers.map((ManagerDevice m) => m.toJson()).toList();

  List<String> _onlineIds() => _socketManager.values.toList();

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
    final String wantedName = ((j['name'] as String?) ?? '').trim();
    final String device = ((j['device'] as String?) ?? '').trim();
    final int index =
        state.managers.indexWhere((ManagerDevice m) => m.id == deviceId);
    ManagerDevice manager;
    if (index >= 0) {
      manager = state.managers[index].copyWith(
        name: wantedName.isEmpty ? state.managers[index].name : wantedName,
        lastSeen: nowIso(),
      );
      state.managers[index] = manager;
    } else {
      // A blocked machine stays blocked even if the program is reinstalled
      // and shows up with a new id.
      final bool sameMachineBlocked = device.isNotEmpty &&
          state.managers.any((ManagerDevice m) => m.blocked && m.device == device);
      manager = ManagerDevice(
        id: deviceId,
        name: wantedName.isEmpty ? 'مدير' : wantedName,
        device: device,
        blocked: sameMachineBlocked,
        addedAt: nowIso(),
        lastSeen: nowIso(),
      );
      state.managers.add(manager);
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
    _socketManager[connId] = deviceId;
    await store.save();
    _send(ws, <String, dynamic>{
      't': 'hello.ok',
      'server': discoveryInfo(),
      'self': <String, dynamic>{'managerId': deviceId},
      'snapshot': snapshotFor(deviceId),
    });
    _changed('managers.changed',
        <String, dynamic>{'managers': _managersJson(), 'online': _onlineIds()});
  }

  Future<void> _onCommand(
    String connId,
    String op,
    Map<String, dynamic> d,
  ) async {
    final String? managerId = _socketManager[connId];
    switch (op) {
      case 'message.send':
        if (managerId == null) return;
        await sendMessageFromManager(
          managerId,
          text: (d['text'] as String?) ?? '',
          fileId: d['fileId'] as String?,
          fileName: d['fileName'] as String?,
          fileMime: d['fileMime'] as String?,
          fileSize: (d['fileSize'] as num?)?.toInt(),
        );
        return;
      case 'call.place':
        if (managerId == null) return;
        await placeCall(managerId);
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
      case 'task.setDone':
        if (managerId == null) return;
        await setTaskDone((d['taskId'] as String?) ?? '', (d['done'] as bool?) ?? true);
        return;
      case 'messages.read':
        if (managerId == null) return;
        await markReadForManager(managerId);
        return;
      case 'manager.rename':
        if (managerId == null) return;
        await renameManager(managerId, (d['name'] as String?) ?? '');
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
    for (final String connId in _socketManager.keys.toList()) {
      if (_socketManager[connId] != managerId) continue;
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
    store.log('status', state.secretaryName, 'حالتها بقت ${secretaryStatusLabels[status]}');
    await _changed('status.changed', <String, dynamic>{
      'status': status.name,
      'statusAt': state.statusAt,
    });
  }

  Future<void> setSecretaryName(String name) async {
    final String clean = name.trim();
    if (clean.isEmpty) return;
    state.secretaryName = clean;
    await _changed('secretary.changed', <String, dynamic>{'name': clean});
  }

  Future<ChatMessage?> sendMessageFromManager(
    String managerId, {
    required String text,
    String? fileId,
    String? fileName,
    String? fileMime,
    int? fileSize,
  }) async {
    final ManagerDevice? manager = state.managerById(managerId);
    if (manager == null || manager.blocked) return null;
    final String clean = text.trim();
    if (clean.isEmpty && (fileId == null || fileId.isEmpty)) return null;
    final ChatMessage message = ChatMessage(
      id: newId('msg'),
      managerId: managerId,
      fromManager: true,
      text: clean,
      at: nowIso(),
      fileId: fileId,
      fileName: fileName,
      fileMime: fileMime,
      fileSize: fileSize,
    );
    state.messages.add(message);
    store.log('message', manager.name,
        clean.isEmpty ? 'بعت ملف ${fileName ?? ''}' : clean);
    await _changedFor(managerId, 'message.new',
        <String, dynamic>{'message': message.toJson()});
    return message;
  }

  Future<ChatMessage?> sendMessageFromSecretary(
    String managerId, {
    required String text,
    String? fileId,
    String? fileName,
    String? fileMime,
    int? fileSize,
  }) async {
    final String clean = text.trim();
    if (clean.isEmpty && (fileId == null || fileId.isEmpty)) return null;
    final ChatMessage message = ChatMessage(
      id: newId('msg'),
      managerId: managerId,
      fromManager: false,
      text: clean,
      at: nowIso(),
      fileId: fileId,
      fileName: fileName,
      fileMime: fileMime,
      fileSize: fileSize,
    );
    state.messages.add(message);
    store.log('message', state.secretaryName,
        clean.isEmpty ? 'بعتت ملف ${fileName ?? ''}' : clean);
    await _changedFor(managerId, 'message.new',
        <String, dynamic>{'message': message.toJson()});
    return message;
  }

  Future<CallRequest?> placeCall(String managerId) async {
    final ManagerDevice? manager = state.managerById(managerId);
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
      store.log('call', manager.name, 'استدعى السكرتيرة تاني');
      await _changedFor(
          managerId, 'call.placed', <String, dynamic>{'call': again.toJson()});
      return again;
    }
    final CallRequest call = CallRequest(
      id: newId('call'),
      managerId: managerId,
      managerName: manager.name,
      at: nowIso(),
    );
    state.calls.add(call);
    store.log('call', manager.name, 'استدعى السكرتيرة');
    await _changedFor(
        managerId, 'call.placed', <String, dynamic>{'call': call.toJson()});
    return call;
  }

  Future<void> ackCall(String callId, CallAck ack, {String? note}) async {
    final int i = state.calls.indexWhere((CallRequest c) => c.id == callId);
    if (i < 0) return;
    final CallRequest updated = state.calls[i].copyWith(
      ack: ack,
      ackAt: nowIso(),
      note: note,
    );
    state.calls[i] = updated;
    store.log('call', state.secretaryName,
        'ردت على ${updated.managerName}: ${callAckLabels[ack]}');
    await _changedFor(
        updated.managerId, 'call.acked', <String, dynamic>{'call': updated.toJson()});
  }

  Future<WorkTask?> createTask(
    String managerId, {
    required String title,
    String details = '',
    String? dueAt,
  }) async {
    final ManagerDevice? manager = state.managerById(managerId);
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
    await _changedFor(
        managerId, 'task.changed', <String, dynamic>{'task': task.toJson()});
    return task;
  }

  Future<void> setTaskDone(String taskId, bool done) async {
    final int i = state.tasks.indexWhere((WorkTask t) => t.id == taskId);
    if (i < 0) return;
    final WorkTask updated =
        state.tasks[i].copyWith(doneAt: done ? nowIso() : '');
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
    store.log('task', state.secretaryName,
        '${done ? 'خلصت' : 'رجعت'} مهمة: ${updated.title}');
    await _changedFor(state.tasks[i].managerId, 'task.changed',
        <String, dynamic>{'task': state.tasks[i].toJson()});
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
    store.log('visitor', state.secretaryName, 'سجلت زائر: ${visitor.name}');
    await _changedLocal(
        'visitor.changed', <String, dynamic>{'visitor': visitor.toJson()});
    return visitor;
  }

  Future<void> setVisitorStatus(String visitorId, VisitorStatus status) async {
    final int i = state.visitors.indexWhere((Visitor v) => v.id == visitorId);
    if (i < 0) return;
    state.visitors[i] = state.visitors[i].copyWith(status: status);
    store.log('visitor', state.secretaryName,
        '${state.visitors[i].name}: ${visitorStatusLabels[status]}');
    await _changedLocal(
        'visitor.changed', <String, dynamic>{'visitor': state.visitors[i].toJson()});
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
    store.log('appointment', state.secretaryName,
        'موعد: ${appointment.title}');
    await _changedLocal('appointment.changed',
        <String, dynamic>{'appointment': appointment.toJson()});
    return appointment;
  }

  Future<void> setAppointmentDone(String id, bool done) async {
    final int i = state.appointments.indexWhere((Appointment a) => a.id == id);
    if (i < 0) return;
    state.appointments[i] = state.appointments[i].copyWith(done: done);
    await _changedLocal('appointment.changed',
        <String, dynamic>{'appointment': state.appointments[i].toJson()});
  }

  Future<void> renameManager(String managerId, String name) async {
    final String clean = name.trim();
    if (clean.isEmpty) return;
    final int i = state.managers.indexWhere((ManagerDevice m) => m.id == managerId);
    if (i < 0) return;
    state.managers[i] = state.managers[i].copyWith(name: clean);
    await _changed('managers.changed',
        <String, dynamic>{'managers': _managersJson(), 'online': _onlineIds()});
  }

  Future<void> setManagerBlocked(String managerId, bool blocked) async {
    final int i = state.managers.indexWhere((ManagerDevice m) => m.id == managerId);
    if (i < 0) return;
    state.managers[i] = state.managers[i].copyWith(blocked: blocked);
    if (blocked) {
      for (final String connId in _socketManager.keys.toList()) {
        if (_socketManager[connId] == managerId) {
          final WebSocket? ws = _sockets[connId];
          if (ws != null) {
            _send(ws, <String, dynamic>{'t': 'denied', 'reason': 'blocked'});
            try {
              await ws.close();
            } catch (_) {}
          }
          _sockets.remove(connId);
          _socketManager.remove(connId);
        }
      }
    }
    store.log('manager', state.secretaryName,
        '${blocked ? 'وقفت' : 'رجعت'} المدير ${state.managers[i].name}');
    await _changed('managers.changed',
        <String, dynamic>{'managers': _managersJson(), 'online': _onlineIds()});
  }

  Future<void> markReadForManager(String managerId) async {
    bool changed = false;
    for (int i = 0; i < state.messages.length; i++) {
      final ChatMessage m = state.messages[i];
      if (m.managerId == managerId && !m.fromManager && !m.read) {
        state.messages[i] = m.copyWith(read: true);
        changed = true;
      }
    }
    if (changed) {
      await _changedFor(
          managerId, 'messages.read', <String, dynamic>{'managerId': managerId});
    }
  }

  Future<void> markReadForSecretary(String managerId) async {
    bool changed = false;
    for (int i = 0; i < state.messages.length; i++) {
      final ChatMessage m = state.messages[i];
      if (m.managerId == managerId && m.fromManager && !m.read) {
        state.messages[i] = m.copyWith(read: true);
        changed = true;
      }
    }
    if (changed) {
      await _changedFor(
          managerId, 'messages.read', <String, dynamic>{'managerId': managerId});
    }
  }
}
