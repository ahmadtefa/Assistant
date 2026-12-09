import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/core/models.dart';

void main() {
  test('a saved state comes back exactly as it went in', () {
    final ServerState state = ServerState.fresh();
    state.secretaryName = 'منى';
    state.status = SecretaryStatus.meeting;
    state.devices.add(
      Device(
        id: 'dev-1',
        name: 'مهندس أحمد',
        device: 'PC-1',
        addedAt: nowIso(),
      ),
    );
    state.messages.add(
      ChatMessage(
        id: 'm1',
        conversationId: conversationIdFor('dev-1', 'sec'),
        fromId: 'dev-1',
        fromName: 'مهندس أحمد',
        text: 'القهوة لو سمحتي',
        at: nowIso(),
      ),
    );
    state.calls.add(
      CallRequest(
        id: 'c1',
        managerId: 'dev-1',
        managerName: 'مهندس أحمد',
        at: nowIso(),
        ack: CallAck.coming,
        ackAt: nowIso(),
      ),
    );
    state.tasks.add(
      WorkTask(
        id: 't1',
        managerId: 'dev-1',
        managerName: 'مهندس أحمد',
        title: 'ملف العملاء',
        createdAt: nowIso(),
        dueAt: nowIso(),
      ),
    );
    state.visitors.add(Visitor(id: 'v1', name: 'زائر', at: nowIso()));
    state.appointments.add(
      Appointment(id: 'a1', title: 'اجتماع', at: nowIso(), minutes: 45),
    );
    state.log.add(
      LogEntry(
        id: 'l1',
        at: nowIso(),
        kind: 'call',
        actor: 'مهندس أحمد',
        text: 'استدعى السكرتاريا',
      ),
    );

    final ServerState back = ServerState.fromJson(state.toJson());

    expect(back.secretaryName, 'منى');
    expect(back.status, SecretaryStatus.meeting);
    expect(back.devices.single.name, 'مهندس أحمد');
    expect(back.devices.single.role, Device.roleManager);
    expect(back.messages.single.text, 'القهوة لو سمحتي');
    expect(back.calls.single.ack, CallAck.coming);
    expect(back.tasks.single.title, 'ملف العملاء');
    expect(back.visitors.single.status, VisitorStatus.waiting);
    expect(back.appointments.single.minutes, 45);
    expect(back.log.single.kind, 'call');
  });

  test('the open call is the oldest one nobody answered', () {
    final ServerState state = ServerState.fresh();
    state.calls.add(
      CallRequest(id: 'c1', managerId: 'dev-1', managerName: 'أ', at: nowIso()),
    );
    state.calls.add(
      CallRequest(
        id: 'c2',
        managerId: 'dev-1',
        managerName: 'أ',
        at: nowIso(),
        ack: CallAck.busy,
        ackAt: nowIso(),
      ),
    );
    state.calls.add(
      CallRequest(id: 'c3', managerId: 'dev-2', managerName: 'ب', at: nowIso()),
    );

    expect(state.openCall?.id, 'c1');
    expect(state.openCallOf('dev-2')?.id, 'c3');
  });

  test('unread counters are per device and per conversation', () {
    final ServerState state = ServerState.fresh();
    final String pair = conversationIdFor('dev-1', 'sec');
    state.messages.add(
      ChatMessage(
        id: 'm1',
        conversationId: pair,
        fromId: 'dev-1',
        fromName: 'أ',
        text: 'أ',
        at: nowIso(),
      ),
    );
    state.messages.add(
      ChatMessage(
        id: 'm2',
        conversationId: pair,
        fromId: 'sec',
        fromName: 'السكرتاريا',
        text: 'ب',
        at: nowIso(),
      ),
    );

    expect(state.unreadIn('sec', pair), 1);
    expect(state.unreadIn('dev-1', pair), 1);
    expect(state.unreadFor('dev-1'), 1);
    expect(state.unreadFor('dev-2'), 0);
  });

  test('a conversation id is the same from both sides and private', () {
    expect(conversationIdFor('a', 'b'), conversationIdFor('b', 'a'));
    expect(conversationHas(conversationIdFor('a', 'b'), 'a'), isTrue);
    expect(conversationHas(conversationIdFor('a', 'b'), 'b'), isTrue);
    expect(conversationHas(conversationIdFor('a', 'b'), 'c'), isFalse);
    expect(conversationHas(announcementsId, 'c'), isTrue);
    expect(otherSideOf(conversationIdFor('a', 'b'), 'a'), 'b');
    expect(otherSideOf(announcementsId, 'a'), isNull);
  });

  test('an announcement is unread for everybody except its sender', () {
    final ServerState state = ServerState.fresh();
    state.devices.addAll(<Device>[
      Device(id: 'a', name: 'أ', addedAt: nowIso()),
      Device(id: 'b', name: 'ب', addedAt: nowIso()),
    ]);
    state.messages.add(
      ChatMessage(
        id: 'n1',
        conversationId: announcementsId,
        fromId: 'a',
        fromName: 'أ',
        text: 'اجتماع الساعة ١٠',
        at: nowIso(),
      ),
    );

    expect(state.unreadIn('a', announcementsId), 0);
    expect(state.unreadIn('b', announcementsId), 1);
    expect(state.fullySeen(state.messages.single), isFalse);
    state.messages[0] = state.messages[0].copyWith(readBy: <String>['b']);
    expect(state.fullySeen(state.messages.single), isTrue);
  });

  test('a bad stored value does not break the program', () {
    final ServerState state = ServerState.fromJson(<String, dynamic>{
      'secretaryName': 'منى',
      'status': 'not-a-status',
      'devices': 'wrong type',
      'messages': <Object?>[
        <String, dynamic>{'id': 'm1', 'text': 'سطر'},
        'not a map',
      ],
    });

    expect(state.secretaryName, 'منى');
    expect(state.status, SecretaryStatus.available);
    expect(state.devices, isEmpty);
    expect(state.messages.length, 1);
  });
}
