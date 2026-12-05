import 'dart:math' as math;

final math.Random _random = math.Random();

/// Short unique id for a record. Time first so ids sort roughly by age.
String newId(String prefix) {
  final String t = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final String r =
      _random.nextInt(1679616).toRadixString(36).padLeft(4, '0');
  return '$prefix-$t-$r';
}

String nowIso() => DateTime.now().toIso8601String();

/// The four states the secretary sets for herself.
enum SecretaryStatus { available, busy, meeting, away }

const Map<SecretaryStatus, String> secretaryStatusLabels = {
  SecretaryStatus.available: 'متاحة',
  SecretaryStatus.busy: 'مشغولة',
  SecretaryStatus.meeting: 'في اجتماع',
  SecretaryStatus.away: 'غايبة',
};

SecretaryStatus secretaryStatusFromKey(Object? key) {
  for (final SecretaryStatus s in SecretaryStatus.values) {
    if (s.name == key) return s;
  }
  return SecretaryStatus.available;
}

/// One manager program that has connected. Kept so the secretary knows who is
/// who between runs, and so the owner can block a device.
class ManagerDevice {
  ManagerDevice({
    required this.id,
    required this.name,
    required this.device,
    this.blocked = false,
    required this.addedAt,
    this.lastSeen,
  });

  final String id;
  final String name;
  final String device;
  final bool blocked;
  final String addedAt;
  final String? lastSeen;

  factory ManagerDevice.fromJson(Map<String, dynamic> j) => ManagerDevice(
        id: (j['id'] as String?) ?? '',
        name: (j['name'] as String?) ?? 'مدير',
        device: (j['device'] as String?) ?? '',
        blocked: (j['blocked'] as bool?) ?? false,
        addedAt: (j['addedAt'] as String?) ?? nowIso(),
        lastSeen: j['lastSeen'] as String?,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'device': device,
        'blocked': blocked,
        'addedAt': addedAt,
        'lastSeen': lastSeen,
      };

  ManagerDevice copyWith({String? name, bool? blocked, String? lastSeen}) =>
      ManagerDevice(
        id: id,
        name: name ?? this.name,
        device: device,
        blocked: blocked ?? this.blocked,
        addedAt: addedAt,
        lastSeen: lastSeen ?? this.lastSeen,
      );
}

/// A message between one manager and the secretary. A message may carry one
/// attached file or photo.
class ChatMessage {
  ChatMessage({
    required this.id,
    required this.managerId,
    required this.fromManager,
    required this.text,
    required this.at,
    this.fileId,
    this.fileName,
    this.fileMime,
    this.fileSize,
    this.read = false,
  });

  final String id;
  final String managerId;
  final bool fromManager;
  final String text;
  final String at;
  final String? fileId;
  final String? fileName;
  final String? fileMime;
  final int? fileSize;
  final bool read;

  bool get hasFile => fileId != null && fileId!.isNotEmpty;

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
        id: (j['id'] as String?) ?? '',
        managerId: (j['managerId'] as String?) ?? '',
        fromManager: (j['fromManager'] as bool?) ?? false,
        text: (j['text'] as String?) ?? '',
        at: (j['at'] as String?) ?? nowIso(),
        fileId: j['fileId'] as String?,
        fileName: j['fileName'] as String?,
        fileMime: j['fileMime'] as String?,
        fileSize: (j['fileSize'] as num?)?.toInt(),
        read: (j['read'] as bool?) ?? false,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'managerId': managerId,
        'fromManager': fromManager,
        'text': text,
        'at': at,
        'fileId': fileId,
        'fileName': fileName,
        'fileMime': fileMime,
        'fileSize': fileSize,
        'read': read,
      };

  ChatMessage copyWith({bool? read}) => ChatMessage(
        id: id,
        managerId: managerId,
        fromManager: fromManager,
        text: text,
        at: at,
        fileId: fileId,
        fileName: fileName,
        fileMime: fileMime,
        fileSize: fileSize,
        read: read ?? this.read,
      );
}

/// What the secretary did about a bell call.
enum CallAck { none, coming, busy }

const Map<CallAck, String> callAckLabels = {
  CallAck.none: 'منتظر رد',
  CallAck.coming: 'جاية',
  CallAck.busy: 'مشغولة',
};

CallAck callAckFromKey(Object? key) {
  for (final CallAck a in CallAck.values) {
    if (a.name == key) return a;
  }
  return CallAck.none;
}

/// A bell call: a manager pressed the bell and the secretary has to answer.
class CallRequest {
  CallRequest({
    required this.id,
    required this.managerId,
    required this.managerName,
    required this.at,
    this.ack = CallAck.none,
    this.ackAt,
    this.note,
  });

  final String id;
  final String managerId;
  final String managerName;
  final String at;
  final CallAck ack;
  final String? ackAt;
  final String? note;

  bool get isOpen => ack == CallAck.none;

  factory CallRequest.fromJson(Map<String, dynamic> j) => CallRequest(
        id: (j['id'] as String?) ?? '',
        managerId: (j['managerId'] as String?) ?? '',
        managerName: (j['managerName'] as String?) ?? 'مدير',
        at: (j['at'] as String?) ?? nowIso(),
        ack: callAckFromKey(j['ack']),
        ackAt: j['ackAt'] as String?,
        note: j['note'] as String?,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'managerId': managerId,
        'managerName': managerName,
        'at': at,
        'ack': ack.name,
        'ackAt': ackAt,
        'note': note,
      };

  CallRequest copyWith({CallAck? ack, String? ackAt, String? note}) =>
      CallRequest(
        id: id,
        managerId: managerId,
        managerName: managerName,
        at: at,
        ack: ack ?? this.ack,
        ackAt: ackAt ?? this.ackAt,
        note: note ?? this.note,
      );
}

/// A job a manager gives the secretary, optionally with a due time.
class WorkTask {
  WorkTask({
    required this.id,
    required this.managerId,
    required this.managerName,
    required this.title,
    this.details = '',
    this.dueAt,
    this.doneAt,
    required this.createdAt,
  });

  final String id;
  final String managerId;
  final String managerName;
  final String title;
  final String details;
  final String? dueAt;
  final String? doneAt;
  final String createdAt;

  bool get isDone => doneAt != null;

  factory WorkTask.fromJson(Map<String, dynamic> j) => WorkTask(
        id: (j['id'] as String?) ?? '',
        managerId: (j['managerId'] as String?) ?? '',
        managerName: (j['managerName'] as String?) ?? 'مدير',
        title: (j['title'] as String?) ?? '',
        details: (j['details'] as String?) ?? '',
        dueAt: j['dueAt'] as String?,
        doneAt: j['doneAt'] as String?,
        createdAt: (j['createdAt'] as String?) ?? nowIso(),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'managerId': managerId,
        'managerName': managerName,
        'title': title,
        'details': details,
        'dueAt': dueAt,
        'doneAt': doneAt,
        'createdAt': createdAt,
      };

  WorkTask copyWith({String? doneAt, bool clearDone = false}) => WorkTask(
        id: id,
        managerId: managerId,
        managerName: managerName,
        title: title,
        details: details,
        dueAt: dueAt,
        doneAt: clearDone ? null : (doneAt ?? this.doneAt),
        createdAt: createdAt,
      );
}

/// Where a visitor is in their visit.
enum VisitorStatus { waiting, inside, left }

const Map<VisitorStatus, String> visitorStatusLabels = {
  VisitorStatus.waiting: 'منتظر',
  VisitorStatus.inside: 'عند المدير',
  VisitorStatus.left: 'انصرف',
};

VisitorStatus visitorStatusFromKey(Object? key) {
  for (final VisitorStatus s in VisitorStatus.values) {
    if (s.name == key) return s;
  }
  return VisitorStatus.waiting;
}

/// Someone waiting to see a manager, recorded by the secretary.
class Visitor {
  Visitor({
    required this.id,
    required this.name,
    this.phone = '',
    this.company = '',
    this.purpose = '',
    this.hostManagerId,
    this.hostManagerName,
    required this.at,
    this.status = VisitorStatus.waiting,
    this.note = '',
  });

  final String id;
  final String name;
  final String phone;
  final String company;
  final String purpose;
  final String? hostManagerId;
  final String? hostManagerName;
  final String at;
  final VisitorStatus status;
  final String note;

  factory Visitor.fromJson(Map<String, dynamic> j) => Visitor(
        id: (j['id'] as String?) ?? '',
        name: (j['name'] as String?) ?? '',
        phone: (j['phone'] as String?) ?? '',
        company: (j['company'] as String?) ?? '',
        purpose: (j['purpose'] as String?) ?? '',
        hostManagerId: j['hostManagerId'] as String?,
        hostManagerName: j['hostManagerName'] as String?,
        at: (j['at'] as String?) ?? nowIso(),
        status: visitorStatusFromKey(j['status']),
        note: (j['note'] as String?) ?? '',
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'phone': phone,
        'company': company,
        'purpose': purpose,
        'hostManagerId': hostManagerId,
        'hostManagerName': hostManagerName,
        'at': at,
        'status': status.name,
        'note': note,
      };

  Visitor copyWith({VisitorStatus? status, String? note}) => Visitor(
        id: id,
        name: name,
        phone: phone,
        company: company,
        purpose: purpose,
        hostManagerId: hostManagerId,
        hostManagerName: hostManagerName,
        at: at,
        status: status ?? this.status,
        note: note ?? this.note,
      );
}

/// An appointment on the secretary's calendar.
class Appointment {
  Appointment({
    required this.id,
    required this.title,
    this.withWhom = '',
    required this.at,
    this.minutes = 30,
    this.managerId,
    this.managerName,
    this.notes = '',
    this.done = false,
  });

  final String id;
  final String title;
  final String withWhom;
  final String at;
  final int minutes;
  final String? managerId;
  final String? managerName;
  final String notes;
  final bool done;

  factory Appointment.fromJson(Map<String, dynamic> j) => Appointment(
        id: (j['id'] as String?) ?? '',
        title: (j['title'] as String?) ?? '',
        withWhom: (j['withWhom'] as String?) ?? '',
        at: (j['at'] as String?) ?? nowIso(),
        minutes: (j['minutes'] as num?)?.toInt() ?? 30,
        managerId: j['managerId'] as String?,
        managerName: j['managerName'] as String?,
        notes: (j['notes'] as String?) ?? '',
        done: (j['done'] as bool?) ?? false,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title,
        'withWhom': withWhom,
        'at': at,
        'minutes': minutes,
        'managerId': managerId,
        'managerName': managerName,
        'notes': notes,
        'done': done,
      };

  Appointment copyWith({bool? done}) => Appointment(
        id: id,
        title: title,
        withWhom: withWhom,
        at: at,
        minutes: minutes,
        managerId: managerId,
        managerName: managerName,
        notes: notes,
        done: done ?? this.done,
      );
}

/// One line in the log: a message, a bell call, an answer, a task, a visitor.
class LogEntry {
  LogEntry({
    required this.id,
    required this.at,
    required this.kind,
    required this.actor,
    required this.text,
  });

  final String id;
  final String at;
  final String kind;
  final String actor;
  final String text;

  factory LogEntry.fromJson(Map<String, dynamic> j) => LogEntry(
        id: (j['id'] as String?) ?? '',
        at: (j['at'] as String?) ?? nowIso(),
        kind: (j['kind'] as String?) ?? '',
        actor: (j['actor'] as String?) ?? '',
        text: (j['text'] as String?) ?? '',
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'at': at,
        'kind': kind,
        'actor': actor,
        'text': text,
      };
}

/// Everything the secretary program owns and shares with the managers.
class ServerState {
  ServerState({
    required this.serverId,
    required this.secretaryName,
    this.status = SecretaryStatus.available,
    String? statusAt,
    List<ManagerDevice>? managers,
    List<ChatMessage>? messages,
    List<CallRequest>? calls,
    List<WorkTask>? tasks,
    List<Visitor>? visitors,
    List<Appointment>? appointments,
    List<LogEntry>? log,
  })  : statusAt = statusAt ?? nowIso(),
        managers = managers ?? <ManagerDevice>[],
        messages = messages ?? <ChatMessage>[],
        calls = calls ?? <CallRequest>[],
        tasks = tasks ?? <WorkTask>[],
        visitors = visitors ?? <Visitor>[],
        appointments = appointments ?? <Appointment>[],
        log = log ?? <LogEntry>[];

  String serverId;
  String secretaryName;
  SecretaryStatus status;
  String statusAt;
  List<ManagerDevice> managers;
  List<ChatMessage> messages;
  List<CallRequest> calls;
  List<WorkTask> tasks;
  List<Visitor> visitors;
  List<Appointment> appointments;
  List<LogEntry> log;

  factory ServerState.fresh() => ServerState(
        serverId: newId('srv'),
        secretaryName: 'السكرتيرة',
      );

  factory ServerState.fromJson(Map<String, dynamic> j) => ServerState(
        serverId: (j['serverId'] as String?) ?? newId('srv'),
        secretaryName: (j['secretaryName'] as String?) ?? 'السكرتيرة',
        status: secretaryStatusFromKey(j['status']),
        statusAt: (j['statusAt'] as String?) ?? nowIso(),
        managers: _list(j['managers'], ManagerDevice.fromJson),
        messages: _list(j['messages'], ChatMessage.fromJson),
        calls: _list(j['calls'], CallRequest.fromJson),
        tasks: _list(j['tasks'], WorkTask.fromJson),
        visitors: _list(j['visitors'], Visitor.fromJson),
        appointments: _list(j['appointments'], Appointment.fromJson),
        log: _list(j['log'], LogEntry.fromJson),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'serverId': serverId,
        'secretaryName': secretaryName,
        'status': status.name,
        'statusAt': statusAt,
        'managers': managers.map((ManagerDevice m) => m.toJson()).toList(),
        'messages': messages.map((ChatMessage m) => m.toJson()).toList(),
        'calls': calls.map((CallRequest c) => c.toJson()).toList(),
        'tasks': tasks.map((WorkTask t) => t.toJson()).toList(),
        'visitors': visitors.map((Visitor v) => v.toJson()).toList(),
        'appointments': appointments.map((Appointment a) => a.toJson()).toList(),
        'log': log.map((LogEntry e) => e.toJson()).toList(),
      };

  ManagerDevice? managerById(String id) {
    for (final ManagerDevice m in managers) {
      if (m.id == id) return m;
    }
    return null;
  }

  /// The oldest call that nobody answered yet, if any: it is the one the
  /// secretary has been waiting on longest.
  CallRequest? get openCall {
    for (final CallRequest c in calls) {
      if (c.isOpen) return c;
    }
    return null;
  }

  /// The call still waiting for an answer from this manager, if any.
  CallRequest? openCallOf(String managerId) {
    for (final CallRequest c in calls) {
      if (c.isOpen && c.managerId == managerId) return c;
    }
    return null;
  }

  int unreadForSecretary() =>
      messages.where((ChatMessage m) => m.fromManager && !m.read).length;

  int unreadForManager(String managerId) => messages
      .where((ChatMessage m) => m.managerId == managerId && !m.fromManager && !m.read)
      .length;
}

List<T> _list<T>(Object? raw, T Function(Map<String, dynamic>) fromJson) {
  if (raw is! List) return <T>[];
  final List<T> out = <T>[];
  for (final Object? item in raw) {
    if (item is Map) {
      out.add(fromJson(Map<String, dynamic>.from(item)));
    }
  }
  return out;
}
