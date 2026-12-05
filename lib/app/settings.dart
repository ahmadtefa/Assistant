import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../core/models.dart';

/// What one installation remembers about itself: who it is on the network.
class AppSettings {
  AppSettings({required this.deviceId, required this.name});

  String deviceId;
  String name;

  static Future<Directory> dataDir() async {
    final Directory base = await getApplicationDocumentsDirectory();
    final Directory dir =
        Directory('${base.path}${Platform.pathSeparator}KayanAssistant');
    await dir.create(recursive: true);
    return dir;
  }

  static File _file(Directory dir) =>
      File('${dir.path}${Platform.pathSeparator}settings.json');

  static String defaultName() {
    if (Platform.isWindows) {
      final String host = Platform.localHostname;
      if (host.isNotEmpty) return 'مدير - $host';
    }
    return 'مدير';
  }

  static Future<AppSettings> load() async {
    final Directory dir = await dataDir();
    final File f = _file(dir);
    if (await f.exists()) {
      try {
        final Object? raw = jsonDecode(await f.readAsString());
        if (raw is Map) {
          final Map<String, dynamic> j = Map<String, dynamic>.from(raw);
          final String id = (j['deviceId'] as String?) ?? '';
          final String name = (j['name'] as String?) ?? '';
          if (id.isNotEmpty) {
            return AppSettings(
              deviceId: id,
              name: name.isEmpty ? defaultName() : name,
            );
          }
        }
      } catch (_) {}
    }
    final AppSettings settings =
        AppSettings(deviceId: newId('dev'), name: defaultName());
    await settings.save();
    return settings;
  }

  Future<void> save() async {
    final Directory dir = await dataDir();
    final File f = _file(dir);
    await f.writeAsString(
      jsonEncode(<String, dynamic>{'deviceId': deviceId, 'name': name}),
      flush: true,
    );
  }
}
