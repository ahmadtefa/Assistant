import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/core/models.dart';

void main() {
  test('a saved state comes back exactly as it went in', () {
    final ServerState state = ServerState.fresh();
    state.secretaryName = 'منى';
    state.status = SecretaryStatus.meeting;
    state.managers.add(ManagerDevice(
      id: 'dev-1',
      name: 'مهندس أحمد',
      device: 'PC-1',
      addedAt: nowIso(),
    ));
    state.messages.add(ChatMessage(
      id: 'm1',
      managerId: 'dev-1',
      fromManager: true,
      text: 'القهوة لو سمحتي',
      at: nowIso(),
    ));
    state.calls.add(CallRequest(
      id: 'c1',
      managerId: 'dev-1',
      managerName: 'مهندس أحمد',
      at: nowIso(),
      ack: CallAck.coming,
      ackAt: nowIso(),
    ));
    state.tasks.add(WorkTask(
      id: 't1',
      managerId: 'dev-1',
      managerName: 'مهندس أحمد',
      title: 'ملف العملاء',
      createdAt: nowIso(),
      dueAt: nowIso(),
    ));
    state.visitors.add(Visitor(id: 'v1', name: 'زائر', at: nowIso()));
    state.appointments.add(Appointment(
      id: 'a1',
      title: 'اجتماع',
      at: nowIso(),
      minutes: 45,
    ));
    state.log.add(LogEntry(
      id: 'l1',
      at: nowIso(),
      kind: 'call',
      actor: 'مهندس أحمد',
      text: 'استدعى السكرتيرة',
    ));

    final ServerState back = ServerState.fromJson(state.toJson());

    expect(back.secretaryName, 'منى');
    expect(back.status, SecretaryStatus.meeting);
    expect(back.managers.single.name, 'مهندس أحمد');
    expect(back.messages.single.text, 'القهوة لو سمحتي');
    expect(back.calls.single.ack, CallAck.coming);
    expect(back.tasks.single.title, 'ملف العملاء');
    expect(back.visitors.single.status, VisitorStatus.waiting);
    expect(back.appointments.single.minutes, 45);
    expect(back.log.single.kind, 'call');
  });

  test('the open call is the oldest one nobody answered', () {
    final ServerState state = ServerState.fresh();
    state.calls.add(CallRequest(
      id: 'c1',
      managerId: 'dev-1',
      managerName: 'أ',
      at: nowIso(),
    ));
    state.calls.add(CallRequest(
      id: 'c2',
      managerId: 'dev-1',
      managerName: 'أ',
      at: nowIso(),
      ack: CallAck.busy,
      ackAt: nowIso(),
    ));
    state.calls.add(CallRequest(
      id: 'c3',
      managerId: 'dev-2',
      managerName: 'ب',
      at: nowIso(),
    ));

    expect(state.openCall?.id, 'c1');
    expect(state.openCallOf('dev-2')?.id, 'c3');
  });

  test('unread counters are per side', () {
    final ServerState state = ServerState.fresh();
    state.messages.add(ChatMessage(
      id: 'm1',
      managerId: 'dev-1',
      fromManager: true,
      text: 'أ',
      at: nowIso(),
    ));
    state.messages.add(ChatMessage(
      id: 'm2',
      managerId: 'dev-1',
      fromManager: false,
      text: 'ب',
      at: nowIso(),
    ));

    expect(state.unreadForSecretary(), 1);
    expect(state.unreadForManager('dev-1'), 1);
  });

  test('a bad stored value does not break the program', () {
    final ServerState state = ServerState.fromJson(<String, dynamic>{
      'secretaryName': 'منى',
      'status': 'not-a-status',
      'managers': 'wrong type',
      'messages': <Object?>[
        <String, dynamic>{'id': 'm1', 'text': 'سطر'},
        'not a map',
      ],
    });

    expect(state.secretaryName, 'منى');
    expect(state.status, SecretaryStatus.available);
    expect(state.managers, isEmpty);
    expect(state.messages.length, 1);
  });
}
