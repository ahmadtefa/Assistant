import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../core/models.dart';

/// What one installation remembers about itself: who it is on the network.
class AppSettings {
  AppSettings({
    required this.deviceId,
    required this.name,
    this.named = false,
    this.permissionsSeen = false,
    this.backupFolder,
    this.chosenServerId,
    this.chosenServerName,
    this.tvScreenId,
    this.tvScreenName,
    this.tvToken,
    this.kioskExitHash,
  });

  String deviceId;
  String name;

  /// Whether the owner already chose this device's name. Until they do, the
  /// secretary program asks for it once.
  bool named;

  /// Whether the phone's notification, full-screen and battery settings were
  /// already shown once. The warning bar inside the program stays either way.
  bool permissionsSeen;

  /// Where the secretary program keeps its backups. Empty means the folder
  /// beside the data.
  String? backupFolder;

  /// The secretary this phone talks to. Kept across restarts so the phone
  /// never lands on a different machine by itself.
  String? chosenServerId;
  String? chosenServerName;

  /// The reception screen this device paired with, and the token the screen
  /// gave back. The token is a key: it is stored here and never shown.
  String? tvScreenId;
  String? tvScreenName;
  String? tvToken;

  /// The fingerprint of the kiosk exit password. The password itself is not
  /// kept anywhere: it is typed again when the screen is let out of kiosk.
  String? kioskExitHash;

  static Future<Directory> dataDir() async {
    final Directory base = await getApplicationDocumentsDirectory();
    final Directory dir =
        Directory('${base.path}${Platform.pathSeparator}KayanAssistant');
    await dir.create(recursive: true);
    return dir;
  }

  static File _file(Directory dir) =>
      File('${dir.path}${Platform.pathSeparator}settings.json');

  /// The name a device starts with: the machine's own name, so two devices on
  /// the same network are told apart from the first second.
  static String defaultName() {
    try {
      final String host = Platform.localHostname.trim();
      if (host.isNotEmpty && host.toLowerCase() != 'localhost') return host;
    } catch (_) {}
    return Platform.isWindows ? 'جهاز المكتب' : 'جهاز الأندرويد';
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
              named: (j['named'] as bool?) ?? false,
              permissionsSeen: (j['permissionsSeen'] as bool?) ?? false,
              backupFolder: j['backupFolder'] as String?,
              chosenServerId: j['chosenServerId'] as String?,
              chosenServerName: j['chosenServerName'] as String?,
              tvScreenId: j['tvScreenId'] as String?,
              tvScreenName: j['tvScreenName'] as String?,
              tvToken: j['tvToken'] as String?,
              kioskExitHash: j['kioskExitHash'] as String?,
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
      jsonEncode(<String, dynamic>{
        'deviceId': deviceId,
        'name': name,
        'named': named,
        'permissionsSeen': permissionsSeen,
        'backupFolder': backupFolder,
        'chosenServerId': chosenServerId,
        'chosenServerName': chosenServerName,
        'tvScreenId': tvScreenId,
        'tvScreenName': tvScreenName,
        'tvToken': tvToken,
        'kioskExitHash': kioskExitHash,
      }),
      flush: true,
    );
  }
}
