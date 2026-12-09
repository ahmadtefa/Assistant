import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/core/client.dart';
import 'package:kayan_assistant/core/models.dart';
import 'package:kayan_assistant/core/server.dart';
import 'package:kayan_assistant/core/store.dart';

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

/// The visitors list belongs to the secretary: she registers a name, and she
/// takes it off again. A manager asking for a visit cannot erase the record of
/// it, and a row that is already gone changes nothing.
void main() {
  late Directory dir;
  late Store store;
  late AssistantServer server;
  late ManagerClient client;
  late ManagerClient secretary;
  late List<Map<String, dynamic>> events;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('assistant_visitor_delete');
    store = await Store.open(Directory('${dir.path}/server'));
    server = AssistantServer(store, selfId: 'dev-secretary', selfName: 'منى');
    events = <Map<String, dynamic>>[];
    server.onEvent = (String event, Map<String, dynamic> data) {
      events.add(<String, dynamic>{'event': event, ...data});
    };
    await server.start(preferredPort: 0);

    client = ManagerClient(deviceId: 'dev-test', name: 'أحمد', device: 'test');
    await client.connectDirect(
      '127.0.0.1',
      server.port,
      code: server.state.pairingCode,
    );
    await waitFor(() => client.online);

    secretary = ManagerClient(
      deviceId: 'dev-secretary',
      name: 'منى',
      device: 'test',
    );
    await secretary.connectDirect(
      '127.0.0.1',
      server.port,
      code: server.state.pairingCode,
    );
    await waitFor(() => secretary.online);
  });

  tearDown(() async {
    await client.stop();
    await secretary.stop();
    await server.stop();
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('the secretary clears a name and it goes off her list', () async {
    secretary.addVisitor(name: 'زائر بالغلط');
    await waitFor(() => server.state.visitors.isNotEmpty);
    final String id = server.state.visitors.single.id;
    events.clear();

    secretary.deleteVisitor(id);
    await waitFor(() => server.state.visitors.isEmpty);
    // Her own screen draws the list from the office state, so the row is gone
    // there; the manager's program never had it, because the visitors list
    // does not leave the secretary screen.
    expect(client.state?.visitors ?? const <Visitor>[], isEmpty);

    // The screen is told which row went, not handed the whole list again, so
    // the table can drop it without rebuilding everything.
    final Map<String, dynamic> gone = events.lastWhere(
      (Map<String, dynamic> e) =>
          e['event'] == 'visitor.changed' && e['deleted'] == true,
      orElse: () => <String, dynamic>{},
    );
    expect(
      gone,
      isNotEmpty,
      reason: 'the removal goes out to the secretary screen',
    );
    expect((gone['visitor'] as Map<String, dynamic>?)?['id'], id);

    final List<LogEntry> lines = store.state.log
        .where((LogEntry e) => e.text.contains('مسح زائر'))
        .toList();
    expect(
      lines,
      isNotEmpty,
      reason: 'the removal is written to the log with the name that went',
    );
    expect(lines.last.text, contains('زائر بالغلط'));
  });

  test('a manager cannot erase a visit', () async {
    secretary.addVisitor(name: 'زائر مسجّل');
    await waitFor(() => server.state.visitors.isNotEmpty);
    final String id = server.state.visitors.single.id;

    client.deleteVisitor(id);
    // Nothing comes back to say it worked, so the check is that the row is
    // still there after the command has had time to reach the office.
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(
      server.state.visitors.map((Visitor v) => v.id),
      contains(id),
      reason: 'the desk alone may clear the list',
    );
    expect(
      store.state.log.where((LogEntry e) => e.text.contains('مسح زائر')),
      isEmpty,
    );
  });

  test('clearing a row that is already gone changes nothing', () async {
    secretary.addVisitor(name: 'زائر');
    await waitFor(() => server.state.visitors.isNotEmpty);
    final String id = server.state.visitors.single.id;

    secretary.deleteVisitor(id);
    await waitFor(() => server.state.visitors.isEmpty);

    secretary.deleteVisitor(id);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(server.state.visitors, isEmpty);
    expect(
      store.state.log.where((LogEntry e) => e.text.contains('مسح زائر')).length,
      1,
      reason: 'one row, one line in the log',
    );
  });
}
