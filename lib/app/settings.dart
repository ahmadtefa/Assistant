import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../core/models.dart';

/// What one installation remembers about itself: who it is on the network.
class AppSettings {
  AppSettings({
    required this.deviceId,
    required this.name,
    this.manager = false,
    this.home,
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

  /// Whether this is the manager program's own identity.
  ///
  /// The two programs used to keep one identity in one file, so a manager on
  /// the same machine as the secretary was the secretary as far as the network
  /// was concerned: a message between two managers then looked like a message
  /// to the secretary, and the secretary's own program made the sound. The
  /// manager now keeps its identity in its own file.
  bool manager;

  /// The folder this identity was read from, so it is written back to the same
  /// place. Null until a program loads it.
  Directory? home;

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

  /// The last revision this program sent to each screen, by the screen's id or
  /// address. The screen refuses a number it has already passed, and a program
  /// that forgot its own numbers after a restart would be refused for ever.
  final Map<String, int> screenRevisions = <String, int>{};

  static Future<Directory> dataDir() async {
    final Directory base = await getApplicationDocumentsDirectory();
    final Directory dir = Directory(
      '${base.path}${Platform.pathSeparator}KayanAssistant',
    );
    await dir.create(recursive: true);
    return dir;
  }

  /// The file one program keeps its identity in. The secretary keeps
  /// `settings.json`, where it has always been, so its data and its device id
  /// stay exactly as they are on every machine already running.
  static File _file(Directory dir, {bool manager = false}) => File(
    '${dir.path}${Platform.pathSeparator}'
    '${manager ? 'manager-settings.json' : 'settings.json'}',
  );

  /// The name a device starts with: the machine's own name, so two devices on
  /// the same network are told apart from the first second.
  static String defaultName() {
    try {
      final String host = Platform.localHostname.trim();
      if (host.isNotEmpty && host.toLowerCase() != 'localhost') return host;
    } catch (_) {}
    return Platform.isWindows ? 'جهاز المكتب' : 'جهاز الأندرويد';
  }

  static Future<AppSettings> load({bool manager = false}) async =>
      loadFrom(await dataDir(), manager: manager);

  /// Reads one program's identity out of one folder.
  ///
  /// A manager program that ran before this version kept its identity in the
  /// file both programs share. On a machine that is also the secretary that
  /// identity is the secretary's, so the manager takes a new one and pairs
  /// again. On a machine with no secretary data the identity was the manager's
  /// alone, and it is kept so nothing has to be paired a second time.
  static Future<AppSettings> loadFrom(
    Directory dir, {
    bool manager = false,
  }) async {
    final File own = _file(dir, manager: manager);
    final AppSettings? mine = await _read(own, manager: manager);
    if (mine != null) return mine;

    AppSettings settings = AppSettings(
      deviceId: newId('dev'),
      name: defaultName(),
      manager: manager,
      home: dir,
    );
    if (manager) {
      final File shared = _file(dir);
      final bool secretaryHere = await File(
        '${dir.path}${Platform.pathSeparator}state.json',
      ).exists();
      final AppSettings? old = await _read(shared, manager: true);
      if (old != null) {
        settings = AppSettings(
          deviceId: secretaryHere ? newId('dev') : old.deviceId,
          name: old.name,
          manager: true,
          home: dir,
          named: old.named,
          permissionsSeen: old.permissionsSeen,
          backupFolder: old.backupFolder,
          chosenServerId: old.chosenServerId,
          chosenServerName: old.chosenServerName,
          tvScreenId: old.tvScreenId,
          tvScreenName: old.tvScreenName,
          tvToken: old.tvToken,
          kioskExitHash: old.kioskExitHash,
        )..screenRevisions.addAll(old.screenRevisions);
      }
    }
    await settings.save();
    return settings;
  }

  /// The saved revision numbers, read defensively: a file written by an older
  /// version has none, and a bad line must not lose the rest.
  static Map<String, int> _revisions(Object? raw) {
    final Map<String, int> out = <String, int>{};
    if (raw is! Map) return out;
    raw.forEach((Object? key, Object? value) {
      if (key is String && value is num) out[key] = value.toInt();
    });
    return out;
  }

  /// One identity file, or null when it is missing or unreadable.
  static Future<AppSettings?> _read(File f, {bool manager = false}) async {
    if (!await f.exists()) return null;
    try {
      final Object? raw = jsonDecode(await f.readAsString());
      if (raw is! Map) return null;
      final Map<String, dynamic> j = Map<String, dynamic>.from(raw);
      final String id = (j['deviceId'] as String?) ?? '';
      if (id.isEmpty) return null;
      final String name = (j['name'] as String?) ?? '';
      return AppSettings(
        deviceId: id,
        name: name.isEmpty ? defaultName() : name,
        manager: manager,
        home: f.parent,
        named: (j['named'] as bool?) ?? false,
        permissionsSeen: (j['permissionsSeen'] as bool?) ?? false,
        backupFolder: j['backupFolder'] as String?,
        chosenServerId: j['chosenServerId'] as String?,
        chosenServerName: j['chosenServerName'] as String?,
        tvScreenId: j['tvScreenId'] as String?,
        tvScreenName: j['tvScreenName'] as String?,
        tvToken: j['tvToken'] as String?,
        kioskExitHash: j['kioskExitHash'] as String?,
      )..screenRevisions.addAll(_revisions(j['screenRevisions']));
    } catch (_) {
      return null;
    }
  }

  Future<void> save() async {
    final Directory dir = home ?? await dataDir();
    final File f = _file(dir, manager: manager);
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
        'screenRevisions': screenRevisions,
      }),
      flush: true,
    );
  }
}
