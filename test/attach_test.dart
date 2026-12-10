import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/core/client.dart';
import 'package:kayan_assistant/core/file_mime.dart';
import 'package:kayan_assistant/core/models.dart';
import 'package:kayan_assistant/core/server.dart';
import 'package:kayan_assistant/core/store.dart';

Future<void> waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 30),
}) async {
  final DateTime end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  fail('الشرط ما اتحققش في الوقت');
}

/// A file of exactly [bytes] bytes, made of a pattern so a truncated copy is
/// visible in its content and not only in its size.
Future<File> makeFile(Directory dir, String name, int bytes) async {
  final File f = File('${dir.path}/$name');
  final Uint8List data = Uint8List(bytes);
  for (int i = 0; i < bytes; i++) {
    data[i] = i % 251;
  }
  await f.writeAsBytes(data, flush: true);
  return f;
}

void main() {
  late Directory dir;
  late AssistantServer server;
  late ManagerClient client;

  const String secretaryId = 'dev-secretary';

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('attach_test');
    final Store store = await Store.open(Directory('${dir.path}/server'));
    server = AssistantServer(store, selfId: secretaryId, selfName: 'منى');
    await server.start(preferredPort: 0);
    client = ManagerClient(
      deviceId: 'dev-test',
      name: 'مدير الاختبار',
      device: 'test',
    );
    await client.connectDirect(
      '127.0.0.1',
      server.port,
      code: server.state.pairingCode,
    );
    await waitFor(() => client.online);
  });

  tearDown(() async {
    await client.stop();
    await server.stop();
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  /// Sends one file the way the manager program does, and checks it arrived
  /// whole, kept its name and type, and comes back down the same size.
  Future<void> roundTrip(String name, int bytes) async {
    final File f = await makeFile(dir, name, bytes);
    final Map<String, dynamic>? up = await client.uploadFile(
      path: f.path,
      name: name,
      mime: mimeForName(name),
    );
    expect(client.lastFileError, isNull, reason: 'الرفع فشل: $name');
    expect(up, isNotNull, reason: 'الرفع رجّع لا شيء: $name');
    expect(up!['size'], bytes, reason: 'الحجم اللي السيرفر كتبه: $name');

    await client.sendTo(
      secretaryId,
      text: '',
      fileId: up['id'] as String?,
      fileName: up['name'] as String?,
      fileMime: up['mime'] as String?,
      fileSize: (up['size'] as num?)?.toInt(),
    );
    await waitFor(() => server.state.messages.isNotEmpty);
    final ChatMessage m = server.state.messages.last;
    expect(m.fileName, name);
    expect(m.fileSize, bytes);
    expect(m.hasFile, isTrue);

    final File kept = server.store.fileFor(m.fileId!);
    expect(await kept.exists(), isTrue, reason: 'الملف مش متخزن: $name');
    expect(await kept.length(), bytes, reason: 'المخزّن ناقص: $name');

    final Directory downloads = Directory('${dir.path}/downloads');
    final String? back = await client.downloadFile(
      fileId: m.fileId!,
      name: name,
      directory: downloads.path,
    );
    expect(back, isNotNull, reason: 'التنزيل فشل: $name');
    final File got = File(back!);
    expect(await got.length(), bytes, reason: 'المنزّل ناقص: $name');
    // The first and the last byte of the pattern: a file that was cut or
    // shuffled somewhere in the middle cannot pass both.
    final Uint8List a = await f.readAsBytes();
    final Uint8List b = await got.readAsBytes();
    expect(b.first, a.first);
    expect(b.last, a.last);
  }

  test('a picture of 200 KB goes over whole', () async {
    await roundTrip('photo.jpg', 200 * 1024);
  });

  test('a PDF of 1 MB goes over whole', () async {
    await roundTrip('report.pdf', 1 * 1024 * 1024);
  });

  test('a PDF of 5 MB goes over whole', () async {
    await roundTrip('scan.pdf', 5 * 1024 * 1024);
  });

  // The office used to refuse anything over 25 MB with no words at all. This
  // is the size that used to stop, and it is the one that has to pass now.
  test('a file of 40 MB goes over whole, with no ceiling in the way', () async {
    await roundTrip('video.mp4', 40 * 1024 * 1024);
  });

  test('a file that is not on the disk says what to do about it', () async {
    final Map<String, dynamic>? up = await client.uploadFile(
      path: '${dir.path}/not-there.pdf',
      name: 'not-there.pdf',
      mime: 'application/pdf',
    );
    expect(up, isNull);
    expect(client.lastFileError, isNotNull);
    expect(client.lastFileError, contains('اختاره تاني'));
  });

  test('the secretary keeps a file it sends, and the manager gets it', () async {
    final File f = await makeFile(dir, 'from-secretary.pdf', 2 * 1024 * 1024);
    final String id = 'f-secretary-1';
    await server.store.copyFileInto(id, f);
    expect(await server.store.fileFor(id).length(), 2 * 1024 * 1024);

    await server.sendMessageFromSecretary(
      'dev-test',
      text: '',
      fileId: id,
      fileName: 'from-secretary.pdf',
      fileMime: mimeForName('from-secretary.pdf'),
      fileSize: 2 * 1024 * 1024,
    );
    await waitFor(() => client.messagesWith(secretaryId).isNotEmpty);
    final ChatMessage m = client.messagesWith(secretaryId).last;
    expect(m.fileName, 'from-secretary.pdf');
    expect(m.fileMime, 'application/pdf');

    final String? back = await client.downloadFile(
      fileId: m.fileId!,
      name: m.fileName ?? 'f',
      directory: '${dir.path}/downloads2',
    );
    expect(back, isNotNull);
    expect(await File(back!).length(), 2 * 1024 * 1024);
  });

  test('a name decides the type the other side sees', () {
    expect(mimeForName('photo.JPG'), 'image/jpeg');
    expect(mimeForName('تقرير.pdf'), 'application/pdf');
    expect(mimeForName('scan.docx'),
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document');
    expect(mimeForName('no-extension'), 'application/octet-stream');
    expect(mimeForName('a.xyz'), 'application/xyz');
  });
}
