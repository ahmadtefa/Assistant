import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/core/client.dart';
import 'package:kayan_assistant/core/models.dart';
import 'package:kayan_assistant/core/server.dart';
import 'package:kayan_assistant/core/store.dart';

Future<void> waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 10),
  String what = 'الشرط',
}) async {
  final DateTime end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  fail('$what ما اتحققش في الوقت');
}

/// The marks on a message: one tick when it leaves, two when the other device
/// confirms it stored it, and read when that device has the conversation open.
/// Every mark here is a real confirmation from the other device, never a guess.
void main() {
  late Directory dir;
  late AssistantServer server;
  late ManagerClient ahmed;
  late ManagerClient mohamed;

  const String secretaryId = 'dev-secretary';

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('assistant_ticks_test');
    final Store store = await Store.open(Directory('${dir.path}/server'));
    server = AssistantServer(
      store,
      selfId: secretaryId,
      selfName: 'سكرتاريا كيان',
    );
    await server.start(preferredPort: 0);
    ahmed = ManagerClient(deviceId: 'dev-ahmed', name: 'أحمد', device: 'test');
    mohamed = ManagerClient(
      deviceId: 'dev-mohamed',
      name: 'محمد',
      device: 'test',
    );
    await ahmed.connectDirect(
      '127.0.0.1',
      server.port,
      code: server.state.pairingCode,
    );
    await mohamed.connectDirect(
      '127.0.0.1',
      server.port,
      code: server.state.pairingCode,
    );
    await waitFor(() => ahmed.online && mohamed.online, what: 'الاتصال');
  });

  tearDown(() async {
    await ahmed.stop();
    await mohamed.stop();
    await server.stop();
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('a message starts with one tick and gets two when the other device '
      'confirms it stored it', () async {
    await ahmed.sendTo('dev-mohamed', text: 'القهوة لو سمحت');
    await waitFor(
      () => server.state.messages.isNotEmpty,
      what: 'وصول الرسالة للسكرتاريا',
    );
    final String id = server.state.messages.first.id;

    await waitFor(
      () => server.state.messages
          .firstWhere((ChatMessage m) => m.id == id)
          .deliveredTo
          .contains('dev-mohamed'),
      what: 'تأكيد الاستلام من محمد',
    );

    await waitFor(
      () => ahmed.state!.messages
          .firstWhere((ChatMessage m) => m.id == id)
          .deliveredToDevice('dev-mohamed'),
      what: 'التأكيد الراجع لأحمد',
    );
    final ChatMessage seen = ahmed.state!.messages.firstWhere(
      (ChatMessage m) => m.id == id,
    );
    expect(seen.readByDevice('dev-mohamed'), isFalse);
    expect(seen.deliveredToDevice('dev-ahmed'), isTrue);
  });

  test('the mark turns to read only when the other device opens the '
      'conversation', () async {
    await ahmed.sendTo('dev-mohamed', text: 'الملف جاهز');
    await waitFor(
      () => mohamed.state!.messages.isNotEmpty,
      what: 'وصول الرسالة',
    );
    final String id = mohamed.state!.messages.first.id;
    await waitFor(
      () => ahmed.state!.messages
          .firstWhere((ChatMessage m) => m.id == id)
          .deliveredToDevice('dev-mohamed'),
      what: 'تأكيد الاستلام',
    );

    mohamed.setOpenConversation(conversationIdFor('dev-mohamed', 'dev-ahmed'));
    await waitFor(
      () => ahmed.state!.messages
          .firstWhere((ChatMessage m) => m.id == id)
          .readByDevice('dev-mohamed'),
      what: 'علامة القراءة',
    );
  });

  test('a message read while the sender was offline carries the mark when he '
      'comes back', () async {
    await ahmed.sendTo('dev-mohamed', text: 'مهمة بكرة');
    await waitFor(
      () => mohamed.state!.messages.isNotEmpty,
      what: 'وصول الرسالة',
    );
    final String id = mohamed.state!.messages.first.id;

    // Ahmed closes his program before Mohamed reads it.
    await ahmed.stop();
    mohamed.setOpenConversation(conversationIdFor('dev-mohamed', 'dev-ahmed'));
    await waitFor(
      () => server.state.messages
          .firstWhere((ChatMessage m) => m.id == id)
          .readBy
          .contains('dev-mohamed'),
      what: 'القراءة على السكرتاريا',
    );

    final ManagerClient back = ManagerClient(
      deviceId: 'dev-ahmed',
      name: 'أحمد',
      device: 'test',
    );
    await back.connectDirect(
      '127.0.0.1',
      server.port,
      code: server.state.pairingCode,
    );
    await waitFor(() => back.online, what: 'رجوع أحمد');
    final ChatMessage seen = back.state!.messages.firstWhere(
      (ChatMessage m) => m.id == id,
    );
    expect(seen.readByDevice('dev-mohamed'), isTrue);
    expect(seen.deliveredToDevice('dev-mohamed'), isTrue);
    await back.stop();
  });

  test('the sender never marks his own message delivered or read', () async {
    await ahmed.sendTo('dev-mohamed', text: 'اختبار');
    await waitFor(() => ahmed.state!.messages.isNotEmpty, what: 'الرسالة');
    await waitFor(
      () => ahmed.state!.messages.first.deliveredToDevice('dev-mohamed'),
      what: 'تأكيد محمد',
    );
    final ChatMessage m = ahmed.state!.messages.first;
    expect(m.deliveredTo, isNot(contains('dev-ahmed')));
    expect(m.readBy, isNot(contains('dev-ahmed')));
  });

  test(
    'a message to the secretariat is delivered the moment it is stored',
    () async {
      await ahmed.sendTo(secretaryId, text: 'استدعاء');
      await waitFor(
        () => server.state.messages.isNotEmpty,
        what: 'الرسالة عند السكرتاريا',
      );
      final ChatMessage m = server.state.messages.first;
      expect(m.deliveredToDevice(secretaryId), isTrue);
      expect(m.readByDevice(secretaryId), isFalse);
      await server.markReadForSecretary('dev-ahmed');
      expect(server.state.messages.first.readByDevice(secretaryId), isTrue);
    },
  );

  test(
    'a device that is not in the conversation cannot mark it read',
    () async {
      await ahmed.sendTo('dev-mohamed', text: 'سري');
      await waitFor(() => server.state.messages.isNotEmpty, what: 'الرسالة');
      final String id = server.state.messages.first.id;
      await server.markMessageRead('dev-other', id);
      expect(server.state.messages.first.readBy, isNot(contains('dev-other')));
    },
  );
}
