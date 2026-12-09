import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/app/settings.dart';

/// The two programs on one machine used to share one identity, so a manager
/// sitting beside the secretary was the secretary as far as the network knew.
/// These tests hold the two apart, and keep every machine that is already set
/// up working without pairing everything again.
void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('assistant_identity');
  });

  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  Future<void> writeSettings(String id, {String name = 'لابتوب المكتب'}) async {
    await File('${dir.path}${Platform.pathSeparator}settings.json')
        .writeAsString(
          jsonEncode(<String, dynamic>{
            'deviceId': id,
            'name': name,
            'named': true,
          }),
        );
  }

  test('the manager on a machine that is also the secretary takes its own id', () async {
    await writeSettings('dev-secretary');
    // A secretary has its data in the same folder, and that is how the manager
    // knows this identity is not its own.
    await File('${dir.path}${Platform.pathSeparator}state.json')
        .writeAsString('{}');

    final AppSettings manager = await AppSettings.loadFrom(dir, manager: true);

    expect(manager.deviceId, isNot('dev-secretary'));
    expect(manager.name, 'لابتوب المكتب');
    // Its own file, so the secretary's identity is untouched.
    final AppSettings secretary = await AppSettings.loadFrom(dir);
    expect(secretary.deviceId, 'dev-secretary');
    expect(
      File('${dir.path}${Platform.pathSeparator}manager-settings.json')
          .existsSync(),
      isTrue,
    );
  });

  test('a manager alone on its machine keeps the id it already had', () async {
    await writeSettings('dev-manager-only');

    final AppSettings manager = await AppSettings.loadFrom(dir, manager: true);

    expect(manager.deviceId, 'dev-manager-only');
    expect(manager.name, 'لابتوب المكتب');
  });

  test('the second start reads the manager file, not the shared one', () async {
    await writeSettings('dev-secretary');
    await File('${dir.path}${Platform.pathSeparator}state.json')
        .writeAsString('{}');
    final AppSettings first = await AppSettings.loadFrom(dir, manager: true);

    final AppSettings again = await AppSettings.loadFrom(dir, manager: true);

    expect(again.deviceId, first.deviceId);
    expect(again.name, first.name);
  });

  test('a manager with no identity anywhere starts with a new one', () async {
    final AppSettings manager = await AppSettings.loadFrom(dir, manager: true);

    expect(manager.deviceId, startsWith('dev'));
    expect(manager.deviceId, isNot('dev-secretary'));
  });
}
