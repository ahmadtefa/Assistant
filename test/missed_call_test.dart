import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/core/models.dart';

ServerState _stateWith(CallRequest call) => ServerState(
      serverId: 's1',
      secretaryName: 'سكرتاريا كيان',
      calls: <CallRequest>[call],
    );

CallRequest _call({
  required Duration age,
  CallAck ack = CallAck.none,
}) =>
    CallRequest(
      id: 'c1',
      managerId: 'm1',
      managerName: 'أحمد',
      at: DateTime.now().subtract(age).toIso8601String(),
      ack: ack,
    );

void main() {
  test('a call just placed is live and rings', () {
    final ServerState s = _stateWith(_call(age: const Duration(seconds: 5)));
    expect(s.openCall, isNotNull);
    expect(s.openCallOf('m1'), isNotNull);
    expect(s.missedCallOf('m1'), isNull);
  });

  test('a call nobody answered for two minutes is a missed call', () {
    final ServerState s =
        _stateWith(_call(age: const Duration(minutes: 3)));
    expect(s.openCall, isNull);
    expect(s.openCallOf('m1'), isNull);
    expect(s.missedCallOf('m1'), isNotNull);
  });

  test('the missed call keeps the time it was placed', () {
    final CallRequest c = _call(age: const Duration(minutes: 7));
    final ServerState s = _stateWith(c);
    expect(s.missedCallOf('m1')!.at, c.at);
  });

  test('an answered call is never missed', () {
    final ServerState s = _stateWith(
      _call(age: const Duration(minutes: 9), ack: CallAck.coming),
    );
    expect(s.missedCallOf('m1'), isNull);
    expect(s.openCall, isNull);
  });

  test('a missed call from another manager is not mine', () {
    final ServerState s =
        _stateWith(_call(age: const Duration(minutes: 4)));
    expect(s.missedCallOf('m2'), isNull);
  });
}
