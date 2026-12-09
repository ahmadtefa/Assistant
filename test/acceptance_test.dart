import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/core/client.dart';
import 'package:kayan_assistant/core/models.dart';
import 'package:kayan_assistant/core/server.dart';
import 'package:kayan_assistant/core/store.dart';

/// The scenarios of the acceptance script (`docs/acceptance-plan-ar.md`) that
/// can be run without a person looking at a screen.
///
/// س1 وس2 (التنصيب وجدار الحماية) وواجهة الإشعار العائم محتاجين جهاز حقيقي
/// وعين تشوف، فمش هنا.
Future<void> waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  final DateTime end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  fail('الشرط ما اتحققش في الوقت');
}

void main() {
  late Directory dir;
  late AssistantServer server;
  late ManagerClient manager;
  const String secretaryId = 'dev-salma';

  Future<ManagerClient> openManager(String id, String name) async {
    final ManagerClient c = ManagerClient(
      deviceId: id,
      name: name,
      device: 'android',
    );
    await c.connectDirect(
      '127.0.0.1',
      server.port,
      code: server.state.pairingCode,
    );
    await waitFor(() => c.online);
    return c;
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('assistant_acceptance');
    final Store store = await Store.open(Directory('${dir.path}/secretary'));
    server = AssistantServer(store, selfId: secretaryId, selfName: 'سلمى');
    await server.start(preferredPort: 0);
    manager = await openManager('dev-mahmoud', 'محمود سعيد');
  });

  tearDown(() async {
    await manager.stop();
    await server.stop();
    // Let any write that was already on its way finish before the folder goes.
    await Future<void>.delayed(const Duration(milliseconds: 150));
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('س3 — الجهاز التاني بيظهر لوحده بالاسم من غير أي IP', () async {
    // The device list the manager sees, with no address typed anywhere.
    expect(manager.otherDevices.map((Device d) => d.name), contains('سلمى'));
    // And the secretary's own screen sees the manager by name.
    expect(server.state.deviceById('dev-mahmoud')?.name, 'محمود سعيد');
    expect(server.onlineIds, contains('dev-mahmoud'));
  });

  test('س4 — الجرس بيوصل باسم المدير والرد «جاي» بيرجع له', () async {
    manager.placeCall();
    await waitFor(() => server.state.openCall != null);
    final CallRequest call = server.state.openCall!;
    expect(call.managerName, 'محمود سعيد');

    await server.ackCall(call.id, CallAck.coming);
    await waitFor(() => manager.myOpenCall?.ack == CallAck.coming);
  });

  test('س5 — رسالة وصورة في الاتجاهين', () async {
    // Manager to secretary, with a real file.
    final File source = File('${dir.path}/contract.png');
    await source.writeAsBytes(<int>[137, 80, 78, 71, 1, 2, 3, 4]);
    final Map<String, dynamic>? up = await manager.uploadFile(
      path: source.path,
      name: 'contract.png',
      mime: 'image/png',
    );
    expect(up, isNotNull);
    await manager.sendTo(
      secretaryId,
      text: 'صورة العقد',
      fileId: up!['id'] as String,
      fileName: 'contract.png',
      fileMime: 'image/png',
      fileSize: 8,
    );
    await waitFor(() => server.state.messages.isNotEmpty);
    final ChatMessage got = server.state.messages.single;
    expect(got.text, 'صورة العقد');
    expect(got.hasFile, isTrue);
    expect(await server.store.fileFor(got.fileId!).exists(), isTrue);

    // Secretary back to the manager.
    await server.sendMessageFromSecretary('dev-mahmoud', text: 'وصلت');
    await waitFor(() => manager.messagesWith(secretaryId).length == 2);
    expect(manager.messagesWith(secretaryId).last.text, 'وصلت');

    // Three in a row keep their order.
    await manager.sendTo(secretaryId, text: 'واحد');
    await manager.sendTo(secretaryId, text: 'اتنين');
    await manager.sendTo(secretaryId, text: 'تلاتة');
    await waitFor(() => manager.messagesWith(secretaryId).length == 5);
    expect(
      manager.messagesWith(secretaryId).map((ChatMessage m) => m.text).toList(),
      <String>['صورة العقد', 'وصلت', 'واحد', 'اتنين', 'تلاتة'],
    );
  });

  test('س6 — مهمة بموعد، وتتعلّم «تم»، والمدير يشوفها', () async {
    manager.createTask(title: 'تجهيز ملف العرض', dueAt: nowIso());
    await waitFor(() => server.state.tasks.isNotEmpty);
    final WorkTask task = server.state.tasks.single;
    expect(task.title, 'تجهيز ملف العرض');
    expect(task.dueAt, isNotNull);

    await server.setTaskDone(task.id, true);
    await waitFor(() => manager.myTasks.single.isDone);
  });

  test('س7 — زائر وموعد على شاشة السكرتاريا', () async {
    await server.addVisitor(
      name: 'كريم منير',
      company: 'شركة النيل للتوريدات',
      hostManagerId: 'dev-mahmoud',
      hostManagerName: 'محمود سعيد',
    );
    await server.addAppointment(
      title: 'اجتماع مع شركة النيل للتوريدات',
      at: nowIso(),
      minutes: 30,
    );

    expect(server.state.visitors.single.name, 'كريم منير');
    expect(server.state.visitors.single.hostManagerName, 'محمود سعيد');
    expect(server.state.appointments.single.minutes, 30);
    // The visitor list never leaves the secretary's own screen.
    expect(server.snapshotFor('dev-mahmoud')['visitors'], isEmpty);
  });

  test('س8 — حجب جهاز من شاشة السكرتاريا، وفكّه بعد كده', () async {
    await server.setDeviceBlocked('dev-mahmoud', true);
    await waitFor(() => manager.phase == 'blocked');
    expect(manager.blocked, isTrue);

    await server.setDeviceBlocked('dev-mahmoud', false);
    await manager.connectDirect(
      '127.0.0.1',
      server.port,
      code: server.state.pairingCode,
    );
    await waitFor(() => manager.online);
  });

  test('س9 — الجهاز ينام ويصحى: كل حاجة زي ما هي', () async {
    await server.sendMessageFromSecretary('dev-mahmoud', text: 'قبل النوم');
    await waitFor(() => manager.messagesWith(secretaryId).isNotEmpty);

    await manager.stop();
    await Future<void>.delayed(const Duration(milliseconds: 100));

    final ManagerClient again = await openManager('dev-mahmoud', 'محمود سعيد');
    expect(again.messagesWith(secretaryId).single.text, 'قبل النوم');
    expect(again.myUnread, 1);
    await again.stop();
  });

  test('س10 — الشبكة تقطع وترجع: الاتصال مقطوع، ومفيش رسالة بتضيع', () async {
    await manager.stop();
    await waitFor(() => !manager.online);

    // Typed while nothing is answering: it waits, it is not thrown away.
    await manager.sendTo(secretaryId, text: 'وصلت بعد القطع؟');
    expect(manager.waiting, 1);

    await manager.connectDirect(
      '127.0.0.1',
      server.port,
      code: server.state.pairingCode,
    );
    await waitFor(() => server.state.messages.isNotEmpty);
    expect(server.state.messages.single.text, 'وصلت بعد القطع؟');
    expect(manager.waiting, 0);
  });

  test('س11 — محادثة فردية بين جهازين، والتالت مش شايفها', () async {
    final ManagerClient second = await openManager('dev-karim', 'كريم منير');

    await manager.sendTo('dev-karim', text: 'كلام بينا احنا الاتنين');
    await waitFor(() => second.messagesWith('dev-mahmoud').isNotEmpty);
    expect(
      second.messagesWith('dev-mahmoud').single.text,
      'كلام بينا احنا الاتنين',
    );

    // Neither the secretary nor anybody else gets a copy.
    expect(
      server.state.messagesIn(conversationIdFor(secretaryId, 'dev-mahmoud')),
      isEmpty,
    );
    expect(server.snapshotFor(secretaryId)['messages'], isEmpty);
    expect(second.messagesWith(secretaryId), isEmpty);

    await second.stop();
  });

  test('س12 — إعلانات عامة لكل الأجهزة، ومفيش رد جواها', () async {
    final ManagerClient second = await openManager('dev-karim', 'كريم منير');

    await manager.announce(text: 'اجتماع الساعة ١١');
    await waitFor(() => second.announcements.isNotEmpty);
    await waitFor(() => server.state.messagesIn(announcementsId).length == 1);

    expect(second.announcements.single.text, 'اجتماع الساعة ١١');
    expect(second.announcements.single.fromName, 'محمود سعيد');
    // The sender does not count it as unread; everybody else does.
    expect(manager.unreadAnnouncements, 0);
    expect(second.unreadAnnouncements, 1);
    expect(server.state.unreadFor(secretaryId), 1);

    // Reading it clears it for that device only.
    second.markRead(announcementsId);
    await waitFor(() => second.unreadAnnouncements == 0);
    expect(server.state.unreadFor(secretaryId), 1);

    // A reply goes to the sender privately, never inside the announcements.
    await second.sendTo('dev-mahmoud', text: 'تمام');
    await waitFor(() => manager.messagesWith('dev-karim').isNotEmpty);
    expect(server.state.messagesIn(announcementsId).length, 1);

    await second.stop();
  });
}
