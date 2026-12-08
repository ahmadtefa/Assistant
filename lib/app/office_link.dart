import '../core/client.dart';
import '../core/models.dart';
import '../core/server.dart';

/// The secretary's program talks to the office through this.
///
/// The program that runs the server answers directly. A program that is only a
/// client sends the same actions to the server, so the same screens work with
/// the server program running and without it.
class OfficeLink {
  OfficeLink.host(AssistantServer this.server) : client = null;

  OfficeLink.asClient(ManagerClient this.client) : server = null;

  final AssistantServer? server;
  final ManagerClient? client;

  /// Whether this program is the one running the office server.
  bool get isHost => server != null;

  ServerState? get state => server?.state ?? client?.state;

  Future<void> setSecretaryName(String name) async {
    final AssistantServer? s = server;
    if (s != null) return s.setSecretaryName(name);
    client!.setSecretaryName(name);
  }

  Future<void> renameDevice(String deviceId, String name) async {
    final AssistantServer? s = server;
    if (s != null) return s.renameDevice(deviceId, name);
    client!.renameOtherDevice(deviceId, name);
  }

  Future<void> setDeviceBlocked(String deviceId, bool blocked) async {
    final AssistantServer? s = server;
    if (s != null) return s.setDeviceBlocked(deviceId, blocked);
    client!.setDeviceBlocked(deviceId, blocked);
  }

  Future<void> ackCall(String callId, CallAck ack, {String? note}) async {
    final AssistantServer? s = server;
    if (s != null) return s.ackCall(callId, ack, note: note);
    client!.ackCall(callId, ack, note: note);
  }

  Future<void> setTaskDone(String taskId, bool done) async {
    final AssistantServer? s = server;
    if (s != null) return s.setTaskDone(taskId, done);
    client!.setTaskDone(taskId, done);
  }

  Future<void> sendMessage(
    String toId, {
    required String text,
    String? fileId,
    String? fileName,
    String? fileMime,
    int? fileSize,
  }) async {
    final AssistantServer? s = server;
    if (s != null) {
      await s.sendMessageFromSecretary(
        toId,
        text: text,
        fileId: fileId,
        fileName: fileName,
        fileMime: fileMime,
        fileSize: fileSize,
      );
      return;
    }
    await client!.sendTo(
      toId,
      text: text,
      fileId: fileId,
      fileName: fileName,
      fileMime: fileMime,
      fileSize: fileSize,
    );
  }

  Future<void> announce({
    required String text,
    String? fileId,
    String? fileName,
    String? fileMime,
    int? fileSize,
  }) async {
    final AssistantServer? s = server;
    if (s != null) {
      await s.announceFromSecretary(
        text: text,
        fileId: fileId,
        fileName: fileName,
        fileMime: fileMime,
        fileSize: fileSize,
      );
      return;
    }
    await client!.announce(
      text: text,
      fileId: fileId,
      fileName: fileName,
      fileMime: fileMime,
      fileSize: fileSize,
    );
  }

  Future<void> addVisitor({
    required String name,
    String phone = '',
    String company = '',
    String purpose = '',
    String? hostManagerId,
    String? hostManagerName,
  }) async {
    final AssistantServer? s = server;
    if (s != null) {
      await s.addVisitor(
        name: name,
        phone: phone,
        company: company,
        purpose: purpose,
        hostManagerId: hostManagerId,
        hostManagerName: hostManagerName,
      );
      return;
    }
    client!.addVisitor(
      name: name,
      phone: phone,
      company: company,
      purpose: purpose,
      hostManagerId: hostManagerId,
      hostManagerName: hostManagerName,
    );
  }

  Future<void> addAppointment({
    required String title,
    String withWhom = '',
    required String at,
    int minutes = 30,
    String notes = '',
    String? managerId,
    String? managerName,
  }) async {
    final AssistantServer? s = server;
    if (s != null) {
      await s.addAppointment(
        title: title,
        withWhom: withWhom,
        at: at,
        minutes: minutes,
        notes: notes,
        managerId: managerId,
        managerName: managerName,
      );
      return;
    }
    client!.addAppointment(
      title: title,
      withWhom: withWhom,
      at: at,
      minutes: minutes,
      notes: notes,
      managerId: managerId,
      managerName: managerName,
    );
  }
}
