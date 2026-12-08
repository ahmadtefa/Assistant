import 'dart:math' as math;

final math.Random _random = math.Random();

/// Short unique id for a record. Time first so ids sort roughly by age.
/// Six digits the secretary reads out to a new manager. Short enough to say
/// on the phone, long enough that guessing it on the office network is not
/// worth anyone's time.
String newPairingCode() {
  final math.Random random = math.Random.secure();
  final StringBuffer out = StringBuffer();
  for (int i = 0; i < 6; i++) {
    out.write(random.nextInt(10));
  }
  return out.toString();
}

String newId(String prefix) {
  final String t = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final String r =
      _random.nextInt(1679616).toRadixString(36).padLeft(4, '0');
  return '$prefix-$t-$r';
}

String nowIso() => DateTime.now().toIso8601String();

/// The four states the secretariat sets for itself.
enum SecretaryStatus { available, busy, meeting, away }

const Map<SecretaryStatus, String> secretaryStatusLabels = {
  SecretaryStatus.available: 'متاح',
  SecretaryStatus.busy: 'مشغول',
  SecretaryStatus.meeting: 'في اجتماع',
  SecretaryStatus.away: 'غايب',
};

SecretaryStatus secretaryStatusFromKey(Object? key) {
  for (final SecretaryStatus s in SecretaryStatus.values) {
    if (s.name == key) return s;
  }
  return SecretaryStatus.available;
}

/// One program on the network: a manager's device or the secretary's.
///
/// Every device has its own id and the name its owner gave it, and the list of
/// devices is what both programs show so a person can pick who to talk to.
class Device {
  Device({
    required this.id,
    required this.name,
    this.role = roleManager,
    this.device = '',
    this.blocked = false,
    required this.addedAt,
    this.lastSeen,
  });

  static const String roleManager = 'manager';
  static const String roleSecretary = 'secretary';

  final String id;
  final String name;
  final String role;
  final String device;
  final bool blocked;
  final String addedAt;
  final String? lastSeen;

  bool get isSecretary => role == roleSecretary;

  factory Device.fromJson(Map<String, dynamic> j) => Device(
        id: (j['id'] as String?) ?? '',
        name: (j['name'] as String?) ?? 'جهاز',
        role: (j['role'] as String?) ?? roleManager,
        device: (j['device'] as String?) ?? '',
        blocked: (j['blocked'] as bool?) ?? false,
        addedAt: (j['addedAt'] as String?) ?? nowIso(),
        lastSeen: j['lastSeen'] as String?,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'role': role,
        'device': device,
        'blocked': blocked,
        'addedAt': addedAt,
        'lastSeen': lastSeen,
      };

  Device copyWith({
    String? name,
    String? role,
    bool? blocked,
    String? lastSeen,
  }) =>
      Device(
        id: id,
        name: name ?? this.name,
        role: role ?? this.role,
        device: device,
        blocked: blocked ?? this.blocked,
        addedAt: addedAt,
        lastSeen: lastSeen ?? this.lastSeen,
      );
}

/// The one conversation that every device sees: general announcements.
const String announcementsId = 'announcements';

/// The id of the private conversation between two devices.
///
/// The two ids are sorted, so both sides always work out the same id without
/// asking anybody. A conversation is private: only those two devices ever see
/// what is in it.
String conversationIdFor(String a, String b) {
  if (a == b) return 'self:$a';
  return a.compareTo(b) < 0 ? '$a|$b' : '$b|$a';
}

/// Whether a device is one of the two sides of a conversation. Everyone is a
/// side of the announcements conversation.
bool conversationHas(String conversationId, String deviceId) {
  if (conversationId == announcementsId) return true;
  final int cut = conversationId.indexOf('|');
  if (cut < 0) {
    if (conversationId == 'self:$deviceId') return true;
    return conversationId == deviceId;
  }
  return conversationId.substring(0, cut) == deviceId ||
      conversationId.substring(cut + 1) == deviceId;
}

/// The other device in a private conversation, or null for announcements.
String? otherSideOf(String conversationId, String deviceId) {
  if (conversationId == announcementsId) return null;
  final int cut = conversationId.indexOf('|');
  if (cut < 0) return null;
  final String a = conversationId.substring(0, cut);
  final String b = conversationId.substring(cut + 1);
  if (a == deviceId) return b;
  if (b == deviceId) return a;
  return null;
}

/// One message in a conversation. A message may carry one attached file or
/// photo.
class ChatMessage {
  ChatMessage({
    required this.id,
    required this.conversationId,
    required this.fromId,
    required this.fromName,
    required this.text,
    required this.at,
    this.fileId,
    this.fileName,
    this.fileMime,
    this.fileSize,
    List<String>? readBy,
    List<String>? deliveredTo,
    this.queuedAt,
  })  : readBy = readBy ?? <String>[],
        deliveredTo = deliveredTo ?? <String>[];

  final String id;
  final String conversationId;
  final String fromId;
  final String fromName;
  final String text;

  /// When this message was written. It can be much earlier than [at] when the
  /// device had no connection and the message went out later.
  final String at;

  /// When the sender pressed send, if that is not the same moment.
  final String? queuedAt;
  final String? fileId;
  final String? fileName;
  final String? fileMime;
  final int? fileSize;

  /// The devices that have already seen this message. The sender counts as
  /// having seen his own message without being in the list.
  final List<String> readBy;

  /// The devices that confirmed they stored this message. A device only
  /// confirms after the message is in its own hands, so a mark here is
  /// something the other side really did, not something we assumed.
  final List<String> deliveredTo;

  /// Whether this message reached that device. The sender always has it.
  bool deliveredToDevice(String deviceId) =>
      fromId == deviceId || deliveredTo.contains(deviceId);

  /// Whether that device opened the conversation and saw this message.
  bool readByDevice(String deviceId) =>
      fromId == deviceId || readBy.contains(deviceId);

  bool get hasFile => fileId != null && fileId!.isNotEmpty;

  bool get isAnnouncement => conversationId == announcementsId;

  /// Announcements are read for everyone except the sender, and a private
  /// message is read for the other device once it opens the conversation.
  bool seenBy(String deviceId) =>
      fromId == deviceId || readBy.contains(deviceId);

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
        id: (j['id'] as String?) ?? '',
        conversationId: (j['conversationId'] as String?) ?? announcementsId,
        fromId: (j['fromId'] as String?) ?? '',
        fromName: (j['fromName'] as String?) ?? '',
        text: (j['text'] as String?) ?? '',
        at: (j['at'] as String?) ?? nowIso(),
        queuedAt: j['queuedAt'] as String?,
        fileId: j['fileId'] as String?,
        fileName: j['fileName'] as String?,
        fileMime: j['fileMime'] as String?,
        fileSize: (j['fileSize'] as num?)?.toInt(),
        readBy: <String>[
          for (final Object? id in (j['readBy'] is List ? j['readBy'] as List : const <Object>[]))
            if (id is String) id,
        ],
        deliveredTo: <String>[
          for (final Object? id in (j['deliveredTo'] is List
              ? j['deliveredTo'] as List
              : const <Object>[]))
            if (id is String) id,
        ],
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'conversationId': conversationId,
        'fromId': fromId,
        'fromName': fromName,
        'text': text,
        'at': at,
        'queuedAt': queuedAt,
        'fileId': fileId,
        'fileName': fileName,
        'fileMime': fileMime,
        'fileSize': fileSize,
        'readBy': readBy,
        'deliveredTo': deliveredTo,
      };

  ChatMessage copyWith({List<String>? readBy, List<String>? deliveredTo}) =>
      ChatMessage(
        id: id,
        conversationId: conversationId,
        fromId: fromId,
        fromName: fromName,
        text: text,
        at: at,
        fileId: fileId,
        fileName: fileName,
        fileMime: fileMime,
        fileSize: fileSize,
        readBy: readBy ?? this.readBy,
        deliveredTo: deliveredTo ?? this.deliveredTo,
      );
}

/// What the secretary did about a bell call.
enum CallAck { none, coming, busy }

/// Whether this call was never answered and is old enough to count as missed.
bool isMissedCall(CallRequest c, DateTime now) {
  if (!c.isOpen) return false;
  final DateTime? at = DateTime.tryParse(c.at);
  if (at == null) return false;
  return now.difference(at) >= callMissedAfter;
}

/// An unanswered bell call stops ringing after this and counts as missed: the
/// person was away from the desk, so the call waits for them instead of
/// ringing at an empty room.
const Duration callMissedAfter = Duration(minutes: 2);

const Map<CallAck, String> callAckLabels = {
  CallAck.none: 'من غير رد',
  CallAck.coming: 'في الطريق',
  CallAck.busy: 'مشغول',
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
  VisitorStatus.waiting: 'في الانتظار',
  VisitorStatus.inside: 'عند المدير',
  VisitorStatus.left: 'انصراف',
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

/// Everything the program that listens owns and shares with the devices.
class ServerState {
  ServerState({
    required this.serverId,
    required this.secretaryName,
    String? pairingCode,
    this.status = SecretaryStatus.available,
    String? statusAt,
    List<Device>? devices,
    List<ChatMessage>? messages,
    List<CallRequest>? calls,
    List<WorkTask>? tasks,
    List<Visitor>? visitors,
    List<Appointment>? appointments,
    List<LogEntry>? log,
  })  : pairingCode = pairingCode ?? newPairingCode(),
        statusAt = statusAt ?? nowIso(),
        devices = devices ?? <Device>[],
        messages = messages ?? <ChatMessage>[],
        calls = calls ?? <CallRequest>[],
        tasks = tasks ?? <WorkTask>[],
        visitors = visitors ?? <Visitor>[],
        appointments = appointments ?? <Appointment>[],
        log = log ?? <LogEntry>[];

  String serverId;
  String secretaryName;

  /// The code the secretary reads out to a new manager. A device that is not
  /// already in the list cannot join without it, so nobody on the same
  /// network can slip in.
  String pairingCode;
  SecretaryStatus status;
  String statusAt;
  List<Device> devices;
  List<ChatMessage> messages;
  List<CallRequest> calls;
  List<WorkTask> tasks;
  List<Visitor> visitors;
  List<Appointment> appointments;
  List<LogEntry> log;

  factory ServerState.fresh() => ServerState(
        serverId: newId('srv'),
        secretaryName: 'سكرتارية المروه',
      );

  factory ServerState.fromJson(Map<String, dynamic> j) => ServerState(
        serverId: (j['serverId'] as String?) ?? newId('srv'),
        secretaryName: (j['secretaryName'] as String?) ?? 'سكرتارية المروه',
        pairingCode: (j['pairingCode'] as String?)?.trim().isEmpty ?? true
            ? null
            : j['pairingCode'] as String?,
        status: secretaryStatusFromKey(j['status']),
        statusAt: (j['statusAt'] as String?) ?? nowIso(),
        devices: _list(j['devices'], Device.fromJson),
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
        'pairingCode': pairingCode,
        'status': status.name,
        'statusAt': statusAt,
        'devices': devices.map((Device d) => d.toJson()).toList(),
        'messages': messages.map((ChatMessage m) => m.toJson()).toList(),
        'calls': calls.map((CallRequest c) => c.toJson()).toList(),
        'tasks': tasks.map((WorkTask t) => t.toJson()).toList(),
        'visitors': visitors.map((Visitor v) => v.toJson()).toList(),
        'appointments': appointments.map((Appointment a) => a.toJson()).toList(),
        'log': log.map((LogEntry e) => e.toJson()).toList(),
      };

  Device? deviceById(String id) {
    for (final Device d in devices) {
      if (d.id == id) return d;
    }
    return null;
  }

  /// Every device another device may pick from: all of them except the one
  /// looking, and except the ones the owner has blocked.
  List<Device> othersOf(String deviceId) => devices
      .where((Device d) => d.id != deviceId && !d.blocked)
      .toList();

  /// The messages of one conversation, oldest first.
  List<ChatMessage> messagesIn(String conversationId) => messages
      .where((ChatMessage m) => m.conversationId == conversationId)
      .toList();

  /// How many messages in one conversation this device has not seen yet.
  int unreadIn(String deviceId, String conversationId) => messages
      .where((ChatMessage m) =>
          m.conversationId == conversationId &&
          m.fromId != deviceId &&
          !m.readBy.contains(deviceId))
      .length;

  /// Everything this device has not seen yet: its private conversations plus
  /// the general announcements.
  int unreadFor(String deviceId) => messages
      .where((ChatMessage m) =>
          conversationHas(m.conversationId, deviceId) &&
          m.fromId != deviceId &&
          !m.readBy.contains(deviceId))
      .length;

  /// Whether everybody who should see a message already has.
  ///
  /// The oldest seen messages are the first ones the store is allowed to drop,
  /// so a device that was switched off for two days still finds its unread
  /// messages when it comes back.
  bool fullySeen(ChatMessage m) {
    if (m.conversationId == announcementsId) {
      final int others =
          devices.where((Device d) => d.id != m.fromId && !d.blocked).length;
      return m.readBy.length >= others;
    }
    final String? other = otherSideOf(m.conversationId, m.fromId);
    if (other == null) return m.readBy.isNotEmpty;
    return m.readBy.contains(other);
  }

  /// The newest message in a conversation, or null when it is still empty.
  ChatMessage? lastIn(String conversationId) {
    ChatMessage? last;
    for (final ChatMessage m in messages) {
      if (m.conversationId != conversationId) continue;
      if (last == null || m.at.compareTo(last.at) >= 0) last = m;
    }
    return last;
  }

  /// The oldest call that nobody answered yet, if any: it is the one the
  /// secretary has been waiting on longest.
  CallRequest? get openCall {
    final DateTime now = DateTime.now();
    for (final CallRequest c in calls) {
      if (c.isOpen && !isMissed(c, now)) return c;
    }
    return null;
  }

  /// Whether nobody answered this call and it has been waiting so long that it
  /// stops ringing: a missed call, not a live alert.
  bool isMissed(CallRequest c, DateTime now) => isMissedCall(c, now);

  /// The call still waiting for an answer from this device, if any.
  CallRequest? openCallOf(String deviceId) {
    final DateTime now = DateTime.now();
    for (final CallRequest c in calls) {
      if (c.isOpen && !isMissed(c, now) && c.managerId == deviceId) return c;
    }
    return null;
  }

  /// The newest call this device placed that nobody answered and that has been
  /// waiting long enough to count as missed.
  CallRequest? missedCallOf(String deviceId) {
    final DateTime now = DateTime.now();
    CallRequest? out;
    for (final CallRequest c in calls) {
      if (c.managerId == deviceId && isMissed(c, now)) out = c;
    }
    return out;
  }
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
