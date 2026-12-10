import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/app/backup_page.dart';
import 'package:kayan_assistant/app/manager_app.dart';
import 'package:kayan_assistant/app/pairing.dart';
import 'package:kayan_assistant/app/permissions.dart';
import 'package:kayan_assistant/app/settings.dart';
import 'package:kayan_assistant/app/secretary_app.dart';
import 'package:kayan_assistant/app/theme.dart';
import 'package:kayan_assistant/core/backup.dart';
import 'package:kayan_assistant/core/client.dart';
import 'package:kayan_assistant/core/models.dart';
import 'package:kayan_assistant/core/protocol.dart';
import 'package:kayan_assistant/core/server.dart';
import 'package:kayan_assistant/core/store.dart';
import 'package:kayan_assistant/app/views.dart';
import 'package:kayan_assistant/tv/kiosk_exit.dart';
import 'package:kayan_assistant/tv/tv_controller.dart';
import 'package:kayan_assistant/tv/tv_discovery.dart';

import 'fake_screen.dart';

/// Pictures of the real programs, used to compare the build with the drawings.
///
/// Run it with the pictures next to it:
///   SCREENS=1 flutter test test/screenshots_test.dart --update-goldens
/// It is skipped in CI because a golden is a picture of one machine.
final bool _enabled = Platform.environment['SCREENS'] == '1';

Future<void> _loadFonts() async {
  const List<String> files = <String>[
    'assets/fonts/IBMPlexSansArabic-Regular.ttf',
    'assets/fonts/IBMPlexSansArabic-Medium.ttf',
    'assets/fonts/IBMPlexSansArabic-SemiBold.ttf',
    'assets/fonts/IBMPlexSansArabic-Bold.ttf',
  ];
  await _load('IBMPlexSansArabic', files);
  // The icons and the plain text style come from the framework's own fonts,
  // which a test does not get for free.
  await _load('MaterialIcons', <String>[
    '/tmp/sdk/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ]);
  // A few labels fall back to the framework's default family, which has no
  // Arabic letters; give that family the Arabic face so the picture reads.
  await _load('Roboto', files);
}

/// A reception screen on this machine, found and paired the way a real one is,
/// so the picture is of a screen that is actually connected.
Future<TvController> _pairedScreen(FakeScreen screen, String role) async {
  final TvController tv = TvController(
    discovery: TvDiscovery(
      port: screen.udpPort,
      listenPort: 0,
      interval: const Duration(milliseconds: 200),
    ),
    clientName: 'أحمد',
    role: role,
  );
  await tv.start(target: InternetAddress.loopbackIPv4);
  for (int i = 0; i < 40 && tv.screens.isEmpty; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  await tv.pair(tv.screens.first, FakeScreen.pin);
  return tv;
}

Future<void> _load(String family, List<String> files) async {
  final FontLoader loader = FontLoader(family);
  for (final String f in files) {
    final File file = File(f);
    if (!file.existsSync()) continue;
    final Uint8List bytes = await file.readAsBytes();
    loader.addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

/// The programs read their settings from the documents folder; in a test that
/// folder is a temporary one.
void _mockDocuments(String path) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (MethodCall call) async {
          if (call.method == 'getApplicationDocumentsDirectory' ||
              call.method == 'getApplicationSupportDirectory') {
            return path;
          }
          return path;
        },
      );
}

Widget _shell(Widget home) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildAssistantTheme(),
    locale: const Locale('ar'),
    supportedLocales: const <Locale>[Locale('ar')],
    localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    builder: (BuildContext context, Widget? child) => Directionality(
      textDirection: TextDirection.rtl,
      child: child ?? const SizedBox.shrink(),
    ),
    home: home,
  );
}

Future<void> _size(WidgetTester tester, double w, double h) async {
  await tester.binding.setSurfaceSize(Size(w, h));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

Future<void> _shot(WidgetTester tester, String name) async {
  stderr.writeln('SHOT $name');
  // A screen pushed on top of the home screen is not inside the keyed
  // boundary, so in that case the whole app is the picture.
  final Finder keyed = find.byKey(const ValueKey<String>('shot'));
  final Finder target = keyed.evaluate().isEmpty
      ? find.byType(Scaffold).last
      : keyed;
  await expectLater(target, matchesGoldenFile('goldens/$name.png'));
}

/// The programs keep timers and sockets running, so the test never waits for
/// everything to go quiet: it pumps a few frames and lets real time pass so
/// the network work can finish.
Future<void> _settle(WidgetTester tester, {int rounds = 16}) async {
  for (int i = 0; i < rounds; i++) {
    await tester.pump(const Duration(milliseconds: 80));
    await Future<void>.delayed(const Duration(milliseconds: 40));
  }
}

void main() {
  // The programs open sockets and files, so the pictures are taken on the real
  // clock instead of the test's pretend one.
  if (_enabled) {
    LiveTestWidgetsFlutterBinding();
  }

  setUpAll(() async {
    if (_enabled) await _loadFonts();
  });

  testWidgets('the secretary program: messages, visitors, tasks, call', (
    WidgetTester tester,
  ) async {
    // The test binding answers every HTTP request with 400; the screen
    // on this machine needs the real thing.
    HttpOverrides.global = null;
    final Directory dir = await Directory.systemTemp.createTemp('shots_sec');
    _mockDocuments(dir.path);
    final Directory data = Directory(
      '${dir.path}${Platform.pathSeparator}KayanAssistant',
    );
    await data.create(recursive: true);
    final Store seed = await Store.open(
      Directory('${data.path}${Platform.pathSeparator}secretary'),
    );
    seed.state.secretaryName = 'سكرتاريا كيان';
    seed.state.visitors = <Visitor>[
      Visitor(
        id: 'v1',
        name: 'م. خالد الشريف',
        phone: '01001234567',
        company: 'شركة النيل',
        purpose: 'اجتماع الميزانية',
        hostManagerName: 'أحمد',
        at: '2026-12-05T10:15:00.000',
        status: VisitorStatus.waiting,
      ),
      Visitor(
        id: 'v2',
        name: 'أ. سارة منصور',
        phone: '01112345678',
        company: 'مكتب المحامي',
        purpose: 'تسليم أوراق',
        hostManagerName: 'محمد',
        at: '2026-12-05T10:40:00.000',
        status: VisitorStatus.inside,
      ),
      Visitor(
        id: 'v3',
        name: 'كابتن حسن',
        company: 'الشحن السريع',
        purpose: 'تسليم طرد',
        at: '2026-12-05T09:05:00.000',
        status: VisitorStatus.left,
      ),
    ];
    seed.state.appointments = <Appointment>[
      Appointment(
        id: 'a1',
        title: 'اجتماع الميزانية',
        withWhom: 'م. خالد الشريف',
        at: '2026-12-05T11:00:00.000',
        managerName: 'أحمد',
      ),
      Appointment(
        id: 'a2',
        title: 'مكالمة مع المورد',
        withWhom: 'شركة الدلتا',
        at: '2026-12-05T13:30:00.000',
        minutes: 20,
        managerName: 'محمد',
      ),
    ];
    await seed.save();
    final File settings = File(
      '${data.path}${Platform.pathSeparator}settings.json',
    );
    await settings.writeAsString(
      '{"deviceId":"dev-secretary","name":"سكرتاريا كيان","named":true}',
    );

    final FakeScreen tvScreen = FakeScreen();
    await tvScreen.start();
    final TvController tv = await _pairedScreen(tvScreen, 'secretary');

    await _size(tester, 1114, 1032);
    await tester.pumpWidget(
      _shell(
        RepaintBoundary(
          key: const ValueKey<String>('shot'),
          child: SecretaryApp(tvController: tv),
        ),
      ),
    );
    await _settle(tester);

    // A real manager joins the network, sends a message, replies to the
    // bell and gives the secretariat a task.
    final ManagerClient manager = ManagerClient(
      deviceId: 'dev-ahmed',
      name: 'أحمد',
      device: 'Android',
    );
    // The code the secretary program shows on its own screen, read from the
    // state it just wrote.
    String? code;
    try {
      final File stateFile = File(
        '${dir.path}${Platform.pathSeparator}KayanAssistant'
        '${Platform.pathSeparator}secretary'
        '${Platform.pathSeparator}state.json',
      );
      final Map<String, dynamic> j = Map<String, dynamic>.from(
        jsonDecode(await stateFile.readAsString()) as Map,
      );
      code = j['pairingCode'] as String?;
    } catch (_) {}
    await manager.connectDirect('127.0.0.1', Protocol.tcpPort, code: code);
    await _settle(tester);
    manager.sendTo('dev-secretary', text: 'القهوة لما تفضى');
    await _settle(tester);
    // The secretariat answers from the phrase chips, as a person would.
    await tester.tap(find.text('حاضر').last);
    await _settle(tester, rounds: 4);
    await tester.tap(find.byIcon(Icons.send).last);
    await _settle(tester);
    manager.createTask(title: 'جهّز ملف الاجتماع', details: 'الميزانية ٢٠٢٦');
    await _settle(tester);
    manager.announce(text: 'الاجتماع بكرة الساعة ١١ الصبح في قاعة الاجتماعات');
    await _settle(tester);

    await _shot(tester, 'secretary-messages');

    await tester.tap(find.text('الزوار').last);
    await _settle(tester);
    await _shot(tester, 'secretary-visitors');

    await tester.tap(find.text('المهام').last);
    await _settle(tester);
    await _shot(tester, 'secretary-tasks');

    await tester.tap(find.text('الإعلانات').last);
    await _settle(tester);
    await _shot(tester, 'secretary-announcements');

    await tester.tap(find.text('المديرون').last);
    await _settle(tester);
    await _shot(tester, 'secretary-devices');

    manager.placeCall();
    await _settle(tester);
    await _shot(tester, 'secretary-call');

    await manager.stop();
    await tvScreen.stop();
    await tester.pumpWidget(const SizedBox.shrink());
    await _settle(tester);
    tester.takeException();
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  }, skip: !_enabled);

  testWidgets('the manager program: the show with no files yet', (
    WidgetTester tester,
  ) async {
    HttpOverrides.global = null;
    final Directory dir = await Directory.systemTemp.createTemp('shots_empty');
    _mockDocuments(dir.path);
    final Directory data = Directory(
      '${dir.path}${Platform.pathSeparator}KayanAssistant',
    );
    await data.create(recursive: true);
    final Store store = await Store.open(
      Directory('${data.path}${Platform.pathSeparator}server'),
    );
    store.state.secretaryName = 'سكرتاريا كيان';
    store.state.status = SecretaryStatus.available;
    await store.save();
    final AssistantServer server = AssistantServer(
      store,
      selfId: 'dev-secretary',
      selfName: 'سكرتاريا كيان',
    );
    await server.start();
    server.state.devices.add(
      Device(id: 'dev-ahmed', name: 'أحمد', addedAt: nowIso()),
    );
    await File(
      '${data.path}${Platform.pathSeparator}settings.json',
    ).writeAsString(
      '{"deviceId":"dev-ahmed","name":"أحمد","named":true,'
      '"chosenServerId":"${server.state.serverId}",'
      '"chosenServerName":"سكرتاريا كيان",'
      '"kioskExitHash":"${kioskExitFingerprint('كيان-2026')}"}',
    );
    // A show nobody has added a file to yet: the state he is in the moment
    // he opens the tab for the first time.
    await File(
      '${data.path}${Platform.pathSeparator}presentation.json',
    ).writeAsString('{"playlist":{"layout":"auto","items":[]},"windows":[]}');

    final FakeScreen tvScreen = FakeScreen();
    await tvScreen.start();
    final TvController tv = await _pairedScreen(tvScreen, 'manager');

    await _size(tester, 390, 844);
    await tester.pumpWidget(
      _shell(
        RepaintBoundary(
          key: const ValueKey<String>('shot'),
          child: ManagerApp(connectPort: server.port, tvController: tv),
        ),
      ),
    );
    await _settle(tester);

    await tester.tap(find.text('العرض').last);
    await _settle(tester);
    await _shot(tester, 'manager-presentation-empty');

    // The parts card, where the buttons used to be greyed out on an empty
    // show: the same picture Ahmed sent, after the fix.
    await tester.drag(find.byType(ListView).first, const Offset(0, -430));
    await _settle(tester);
    await _shot(tester, 'manager-presentation-empty-parts');

    await tvScreen.stop();
    await tester.pumpWidget(const SizedBox.shrink());
    await _settle(tester);
    tester.takeException();
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  }, skip: !_enabled);

  testWidgets('the manager program: home, tasks, announcements, no connection', (
    WidgetTester tester,
  ) async {
    // The test binding answers every HTTP request with 400; the screen
    // on this machine needs the real thing.
    HttpOverrides.global = null;
    final Directory dir = await Directory.systemTemp.createTemp('shots_mgr');
    _mockDocuments(dir.path);
    final Directory data = Directory(
      '${dir.path}${Platform.pathSeparator}KayanAssistant',
    );
    await data.create(recursive: true);
    final Store store = await Store.open(
      Directory('${data.path}${Platform.pathSeparator}server'),
    );
    store.state.secretaryName = 'سكرتاريا كيان';
    store.state.status = SecretaryStatus.available;
    await store.save();
    final AssistantServer server = AssistantServer(
      store,
      selfId: 'dev-secretary',
      selfName: 'سكرتاريا كيان',
    );
    await server.start();
    // A device that already joined this office, so the picture is of a
    // phone that belongs here and not of the pairing screen.
    server.state.devices.add(
      Device(id: 'dev-ahmed', name: 'أحمد', addedAt: nowIso()),
    );
    final File settings = File(
      '${data.path}${Platform.pathSeparator}settings.json',
    );
    await settings.writeAsString(
      '{"deviceId":"dev-ahmed","name":"أحمد","named":true,'
      '"chosenServerId":"${server.state.serverId}",'
      '"chosenServerName":"سكرتاريا كيان",'
      '"kioskExitHash":"${kioskExitFingerprint('كيان-2026')}"}',
    );

    final FakeScreen tvScreen = FakeScreen();
    await tvScreen.start();
    final TvController tv = await _pairedScreen(tvScreen, 'manager');

    // Two pictures on the disk, so the show has real thumbnails and a real
    // file beside them; the list, the hours and the log are the ones a
    // manager would have after one send.
    final Directory media = Directory(
      '${dir.path}${Platform.pathSeparator}media',
    );
    await media.create(recursive: true);
    final List<int> png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQ'
      'DwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
    );
    for (final String n in <String>['منتج-1.png', 'منتج-2.png']) {
      await File('${media.path}${Platform.pathSeparator}$n').writeAsBytes(png);
    }
    await File(
      '${data.path}${Platform.pathSeparator}presentation.json',
    ).writeAsString(
      '{"playlist":{"layout":"auto","items":['
      '{"name":"منتج-1.png","path":"${media.path}${Platform.pathSeparator}منتج-1.png","kind":"image","seconds":8},'
      '{"name":"منتج-2.png","path":"${media.path}${Platform.pathSeparator}منتج-2.png","kind":"image","seconds":12},'
      '{"name":"فيلم-الشركة.mp4","path":"${media.path}${Platform.pathSeparator}فيلم-الشركة.mp4","kind":"video","seconds":8}'
      ']},"windows":[{"start":"09:00","end":"17:00"}],'
      '"log":[{"at":"2026-12-06 02:30","screen":"شاشة السيرفر","count":3,"layout":"grid"}]}',
    );

    await _size(tester, 390, 844);
    await tester.pumpWidget(
      _shell(
        RepaintBoundary(
          key: const ValueKey<String>('shot'),
          child: ManagerApp(connectPort: server.port, tvController: tv),
        ),
      ),
    );
    await _settle(tester);

    server.createTask(
      'dev-ahmed',
      title: 'جهّز ملف الاجتماع',
      details: 'الميزانية ٢٠٢٦',
    );
    await _settle(tester);
    await _shot(tester, 'manager-home');

    await tester.tap(find.text('المهام').last);
    await _settle(tester);
    await _shot(tester, 'manager-tasks');

    await tester.tap(find.text('الإعلانات').last);
    await _settle(tester);
    await _shot(tester, 'manager-announcements');

    // A picture of a screen that answered, with the same numbers every run:
    // the search is stopped and the count is set to one real answer.
    tv.discovery.stop();
    tv.discovery.received = 3;
    tv.discovery.lastFrom = '192.168.1.110';
    tv.discovery.lastAt = DateTime(2026, 12, 6, 17, 34);
    await tester.tap(find.text('الشاشة').last);
    await _settle(tester);
    await _shot(tester, 'manager-screen');

    // The bell on the screen, seen from the manager's phone.
    await tv.ring(from: 'أحمد');
    await _settle(tester);
    await _shot(tester, 'manager-screen-ringing');
    await tv.answer();
    await _settle(tester);

    await tester.tap(find.text('العرض').last);
    await _settle(tester);
    await _shot(tester, 'manager-presentation');

    // The bottom of the same tab: the live mirror and the send log.
    await tester.drag(find.byType(ListView).first, const Offset(0, -620));
    await _settle(tester);
    await _shot(tester, 'manager-presentation-live');

    // The scrolling strip: its picture, its colours, and where it sits.
    await tester.drag(find.byType(ListView).first, const Offset(0, -620));
    await _settle(tester);
    await _shot(tester, 'manager-ticker');

    await tester.tap(find.text('الرسائل').last);
    await _settle(tester);
    server.setSecretaryStatus(SecretaryStatus.busy);
    await _settle(tester);
    await _shot(tester, 'manager-home-busy');

    // The conversation with the secretariat, with the composer and the marks.
    await tester.tap(find.text('سكرتاريا كيان').last);
    await _settle(tester);
    await tester.enterText(
      find.byType(TextField).last,
      'جهّز لي ملف الاجتماع قبل الضهر، وابعتلي نسخة على الإيميل لو سمحت',
    );
    await _settle(tester, rounds: 6);
    await _shot(tester, 'manager-conversation-typing');
    await tester.tap(find.byIcon(Icons.send).last);
    await _settle(tester);
    await _shot(tester, 'manager-conversation');

    // The disconnected picture is taken by its own run; stopping the server
    // here only makes this one wait.

    await tvScreen.stop();
    await tester.pumpWidget(const SizedBox.shrink());
    await _settle(tester);
    tester.takeException();
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  }, skip: !_enabled);
  testWidgets('the first-run permission screen', (WidgetTester tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('kayan/permissions'), (
          MethodCall call,
        ) async {
          if (call.method == 'status') {
            return <String, bool>{
              'notifications': false,
              'fullScreen': true,
              'battery': false,
            };
          }
          return null;
        });
    await _size(tester, 390, 844);
    await tester.pumpWidget(_shell(PermissionsScreen(onDone: () {})));
    await _settle(tester, rounds: 8);
    await _shot(tester, 'first-run-permissions');
  }, skip: !_enabled);
  testWidgets('the backup and restore page', (WidgetTester tester) async {
    final Directory dir = await Directory.systemTemp.createTemp('shots_bk');
    _mockDocuments(dir.path);
    final Directory data = Directory(
      '${dir.path}${Platform.pathSeparator}secretary',
    );
    await data.create(recursive: true);
    await File('${data.path}${Platform.pathSeparator}state.json')
        .writeAsString('{"serverId":"srv-1"}');
    final Directory folder = await BackupService.folder(data);
    for (final String stamp in <String>[
      '2026-12-04-030000',
      '2026-12-05-030000',
      '2026-12-06-030000',
    ]) {
      await File(
        '${folder.path}${Platform.pathSeparator}'
        'kayan-backup-$stamp.zip',
      ).writeAsBytes(<int>[0]);
    }
    await _size(tester, 1000, 780);
    await tester.pumpWidget(
      _shell(
        Scaffold(
          body: BackupPage(
            dataDir: data,
            settings: AppSettings(deviceId: 'dev-shot', name: 'منى'),
            onRestored: () async {},
          ),
        ),
      ),
    );
    await _settle(tester, rounds: 8);
    await _shot(tester, 'secretary-backup');
  }, skip: !_enabled);
  testWidgets('a message that went out late says so', (
    WidgetTester tester,
  ) async {
    await _size(tester, 420, 300);
    await tester.pumpWidget(
      _shell(
        Scaffold(
          backgroundColor: Brand.background,
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Bubble(
                  message: ChatMessage(
                    id: 'm1',
                    conversationId: 'c1',
                    fromId: 'dev-1',
                    fromName: 'أحمد',
                    text: 'الملف وصل، شكراً',
                    at: '2026-12-06T11:42:00.000',
                    queuedAt: '2026-12-06T10:05:00.000',
                    deliveredTo: <String>['dev-secretary'],
                  ),
                  mine: true,
                  delivered: true,
                  read: true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await _settle(tester, rounds: 6);
    await _shot(tester, 'manager-late-send');
  }, skip: !_enabled);
  testWidgets('the pairing code screen on a new manager', (
    WidgetTester tester,
  ) async {
    await _size(tester, 390, 760);
    await tester.pumpWidget(
      _shell(
        PairingScreen(
          secretaryName: 'سكرتاريا كيان',
          onSubmit: (String code) async {},
        ),
      ),
    );
    await _settle(tester, rounds: 6);
    await _shot(tester, 'manager-pairing');
  }, skip: !_enabled);

  testWidgets('the manager program: no secretary answered', (
    WidgetTester tester,
  ) async {
    HttpOverrides.global = null;
    final Directory dir = await Directory.systemTemp.createTemp('shots_none');
    _mockDocuments(dir.path);
    final Directory data = Directory(
      '${dir.path}${Platform.pathSeparator}KayanAssistant',
    );
    await data.create(recursive: true);
    final File settings = File(
      '${data.path}${Platform.pathSeparator}settings.json',
    );
    await settings.writeAsString(
      '{"deviceId":"dev-ahmed","name":"أحمد","named":true,'
      '"kioskExitHash":"${kioskExitFingerprint('كيان-2026')}"}',
    );

    final FakeScreen tvScreen = FakeScreen();
    await tvScreen.start();
    final TvController tv = await _pairedScreen(tvScreen, 'manager');

    await _size(tester, 390, 844);
    await tester.pumpWidget(
      _shell(
        RepaintBoundary(
          key: const ValueKey<String>('shot'),
          child: ManagerApp(tvController: tv),
        ),
      ),
    );
    await _settle(tester);
    // «بيجهّز...» is what the first seconds say; the picture is of the
    // screen after that, when nothing answered.
    await tester.pump(const Duration(seconds: 9));
    await _settle(tester);
    await _shot(tester, 'manager-no-secretary');
  }, skip: !_enabled);
}
