import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/app/manager_app.dart';
import 'package:kayan_assistant/app/theme.dart';
import 'package:kayan_assistant/core/models.dart';
import 'package:kayan_assistant/core/server.dart';
import 'package:kayan_assistant/core/store.dart';
import 'package:kayan_assistant/tv/kiosk_exit.dart';
import 'package:kayan_assistant/tv/tv_controller.dart';
import 'package:kayan_assistant/tv/tv_discovery.dart';

import 'fake_screen.dart';

/// The badge over the icons.
///
/// One announcement counted twice: once over «الإعلانات» and once over
/// «الرسائل», and it never cleared after he read it, because the announcements
/// page never said it was open. Opening the page clears both, and it does not
/// come back when he leaves it.
void main() {
  LiveTestWidgetsFlutterBinding();

  Future<void> settle(WidgetTester tester, {int rounds = 16}) async {
    for (int i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 80));
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
  }

  /// The mark drawn over one tab. Only the tab that is not the one on screen
  /// draws its badge, because the open tab shows its filled icon instead.
  bool marked(int tab) => find
      .descendant(
        of: find.byType(NavigationDestination).at(tab),
        matching: find.byType(Badge),
      )
      .evaluate()
      .any((Element e) => (e.widget as Badge).isLabelVisible);

  /// The number drawn over one tab, or null when the tab shows no badge.
  String? label(int tab) {
    final Finder dests = find.byType(NavigationDestination);
    if (dests.evaluate().length <= tab) return null;
    for (final Element e in find
        .descendant(of: dests.at(tab), matching: find.byType(Badge))
        .evaluate()) {
      final Badge b = e.widget as Badge;
      if (!b.isLabelVisible) continue;
      final Widget? l = b.label;
      if (l is Text) return l.data;
    }
    return null;
  }

  testWidgets(
    'the announcement badge clears when the announcements page is open',
    (WidgetTester tester) async {
      // The test binding answers every HTTP request with 400; the office on
      // this machine needs the real thing.
      HttpOverrides.global = null;
      final Directory dir =
          await Directory.systemTemp.createTemp('assistant_badge');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (MethodCall call) async => dir.path,
      );
      final Directory data =
          Directory('${dir.path}${Platform.pathSeparator}KayanAssistant');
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
      await server.start(preferredPort: 0);
      // A phone that already belongs to this office, so the program opens on
      // the office and not on the pairing screen.
      server.state.devices.add(Device(
        id: 'dev-ahmed',
        name: 'أحمد',
        addedAt: nowIso(),
      ));
      await File('${data.path}${Platform.pathSeparator}settings.json')
          .writeAsString(
        '{"deviceId":"dev-ahmed","name":"أحمد","named":true,'
        '"chosenServerId":"${server.state.serverId}",'
        '"chosenServerName":"سكرتاريا كيان",'
        '"kioskExitHash":"${kioskExitFingerprint('كيان-2026')}"}',
      );

      final FakeScreen screen = FakeScreen();
      await screen.start();
      final TvController tv = TvController(
        discovery: TvDiscovery(
          port: screen.udpPort,
          listenPort: 0,
          interval: const Duration(milliseconds: 200),
        ),
        clientName: 'أحمد',
        role: 'manager',
      );
      await tv.start(target: InternetAddress.loopbackIPv4);
      for (int i = 0; i < 40 && tv.screens.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      await tv.pair(tv.screens.first, FakeScreen.pin);

      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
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
          home: ManagerApp(connectPort: server.port, tvController: tv),
        ),
      );
      await settle(tester);

      // Two announcements and one private message waiting for him.
      await server.announceFromSecretary(text: 'إعلان أول');
      await server.announceFromSecretary(text: 'إعلان تاني');
      await server.sendMessageFromSecretary('dev-ahmed', text: 'رسالة');
      await settle(tester);

      // The announcements are counted over their own icon.
      expect(label(1), '2', reason: 'two announcements are waiting');

      // He opens the announcements page and reads them.
      await tester.tap(find.text('الإعلانات').last);
      await settle(tester);
      for (final ChatMessage m in server.state.messagesIn(announcementsId)) {
        expect(m.readBy, contains('dev-ahmed'),
            reason: 'the office has it read, not only this screen');
      }

      // Over the messages icon the count is his own messages only: one, not
      // three. The same announcement counted twice is what he kept seeing.
      expect(label(0), '1',
          reason: 'an announcement does not count over the messages icon');

      // He goes back: the announcements badge does not come back.
      await tester.tap(find.text('الرسائل').last);
      await settle(tester);
      expect(label(1), isNull,
          reason: 'he read them, so the badge stays away after he leaves');

      // A new announcement counts again, on its own icon only.
      await server.announceFromSecretary(text: 'إعلان تالت');
      await settle(tester);
      expect(label(1), '1');

      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester, rounds: 4);
      tester.takeException();
      await screen.stop();
      await server.stop();
    },
  );
}
