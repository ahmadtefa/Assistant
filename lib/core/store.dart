import 'dart:convert';
import 'dart:io';

import 'models.dart';

/// The secretary program's data: one JSON file plus a folder of attachments.
///
/// Every change is written straight to disk, so closing the program or losing
/// power does not lose messages, calls or tasks.
class Store {
  Store._(this.dir, this.state);

  final Directory dir;
  ServerState state;

  /// Set when the state file was damaged. The program then stops and asks,
  /// instead of opening an empty office and looking as if nothing happened.
  String? corruptCopy;

  static const int _maxMessages = 800;
  static const int _maxCalls = 300;
  static const int _maxLog = 800;
  static const int _maxVisitors = 500;
  static const int _maxAppointments = 500;
  static const int _maxTasks = 500;

  static Future<Store> open(Directory dir) async {
    await dir.create(recursive: true);
    final File f = stateFile(dir);
    ServerState state = ServerState.fresh();
    if (await f.exists()) {
      try {
        final Object? raw = jsonDecode(await f.readAsString());
        if (raw is Map) {
          state = ServerState.fromJson(Map<String, dynamic>.from(raw));
        }
      } catch (_) {
        // A damaged file is kept aside, and the program stops and asks the
        // owner: an empty office that looks normal is the worse outcome.
        String? copy;
        try {
          final File broken = await f.copy(
            '${f.path}.broken-${DateTime.now().millisecondsSinceEpoch}',
          );
          copy = broken.path;
        } catch (_) {}
        final Store store = Store._(dir, state);
        store.corruptCopy = copy ?? f.path;
        return store;
      }
    }
    return Store._(dir, state);
  }

  static File stateFile(Directory dir) =>
      File('${dir.path}${Platform.pathSeparator}state.json');

  Directory get filesDir =>
      Directory('${dir.path}${Platform.pathSeparator}files');

  File fileFor(String id) =>
      File('${filesDir.path}${Platform.pathSeparator}$id');

  Future<void> writeFile(String id, List<int> bytes) async {
    await filesDir.create(recursive: true);
    final File f = fileFor(id);
    await f.writeAsBytes(bytes, flush: true);
  }

  /// Copies a file from where it sits on the disk, without reading it into
  /// memory. A video from a phone is hundreds of megabytes, and a program
  /// that holds the office must not be killed for lack of memory.
  Future<void> copyFileInto(String id, File source) async {
    await filesDir.create(recursive: true);
    await source.copy(fileFor(id).path);
  }

  Future<void> _queue = Future<void>.value();

  /// One write at a time: a message and a bell call arriving together must not
  /// race over the same temporary file.
  Future<void> save() {
    final Future<void> next = _queue.then((_) => _writeNow());
    _queue = next.then((_) {}, onError: (Object _) {});
    return next;
  }

  Future<void> _writeNow() async {
    final File target = stateFile(dir);
    final File tmp = File('${target.path}.tmp');
    try {
      await dir.create(recursive: true);
      await tmp.writeAsString(jsonEncode(state.toJson()), flush: true);
      await tmp.rename(target.path);
    } on FileSystemException {
      // The data folder can disappear under a write that was already on its
      // way (the program is closing, or the folder was removed). There is
      // nothing to save to any more, and that must not crash the program.
      if (await dir.exists()) rethrow;
    }
  }

  /// Adds one line to the log and keeps the log bounded.
  void log(String kind, String actor, String text) {
    state.log.add(
      LogEntry(
        id: newId('log'),
        at: nowIso(),
        kind: kind,
        actor: actor,
        text: text,
      ),
    );
    if (state.log.length > _maxLog) {
      state.log.removeRange(0, state.log.length - _maxLog);
    }
  }

  /// Keeps every list bounded so the file stays small and sync stays fast.
  ///
  /// Old *read* messages go first: a manager whose device was asleep for two
  /// days must still find his own unread messages when he comes back.
  void trim() {
    if (state.messages.length > _maxMessages) {
      int excess = state.messages.length - _maxMessages;
      for (int i = 0; i < state.messages.length && excess > 0;) {
        if (state.fullySeen(state.messages[i])) {
          state.messages.removeAt(i);
          excess--;
        } else {
          i++;
        }
      }
      if (state.messages.length > _maxMessages) {
        state.messages.removeRange(0, state.messages.length - _maxMessages);
      }
    }
    if (state.visitors.length > _maxVisitors) {
      state.visitors.removeRange(0, state.visitors.length - _maxVisitors);
    }
    if (state.appointments.length > _maxAppointments) {
      state.appointments.removeRange(
        0,
        state.appointments.length - _maxAppointments,
      );
    }
    if (state.tasks.length > _maxTasks) {
      state.tasks.removeRange(0, state.tasks.length - _maxTasks);
    }
    if (state.calls.length > _maxCalls) {
      state.calls.removeRange(0, state.calls.length - _maxCalls);
    }
    if (state.log.length > _maxLog) {
      state.log.removeRange(0, state.log.length - _maxLog);
    }
  }
}
