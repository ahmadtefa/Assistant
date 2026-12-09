import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:window_manager/window_manager.dart';

import 'app/settings.dart';
import 'app/theme.dart';
import 'core/brand_migration.dart';
import 'core/server.dart';
import 'core/startup_log.dart';
import 'core/store.dart';
import 'tv/tv_controller.dart';

void main() {
  StartupLog.start('server');
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const KayanServerProgram());
}

/// خادم كيان: البرنامج اللي بيفضل شغال في الخلفية.
///
/// هو اللي بيبدأ سيرفر المكتب، وهو اللي ماسك الاقتران مع شاشة الريسبشن
/// والنداء. برنامج السكرتارية وبرنامج المدير عملاء عنده، فلو أي واحد فيهم
/// اتقفل الاستدعاء بيفضل شغال والرسايل بتوصل.
class KayanServerProgram extends StatelessWidget {
  const KayanServerProgram({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'خادم كيان',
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
      home: const ServerApp(),
    );
  }
}

class ServerApp extends StatefulWidget {
  const ServerApp({super.key, this.screen});

  /// A screen handed in by a test, so the office does not have to be on a real
  /// network to check that the server starts and rings.
  final TvController? screen;

  @override
  State<ServerApp> createState() => _ServerAppState();
}

class _ServerAppState extends State<ServerApp> with WindowListener {
  AssistantServer? _server;
  TvController? _tv;
  String? _error;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      await windowManager.ensureInitialized();
      const WindowOptions options = WindowOptions(
        size: Size(440, 380),
        center: true,
        title: 'خادم كيان',
        titleBarStyle: TitleBarStyle.normal,
      );
      await windowManager.waitUntilReadyToShow(options, () async {
        await windowManager.show();
        await windowManager.focus();
      });
      windowManager.addListener(this);

      final Directory base = await AppSettings.dataDir();
      final Directory data = Directory(
        '${base.path}${Platform.pathSeparator}secretary',
      );
      final Store store = await Store.open(data);
      final AppSettings settings = await AppSettings.load();
      if (store.corruptCopy != null) {
        setState(
          () => _error =
              'ملف البيانات تالف ومحتاج مراجعة. '
              'النسخة السليمة محفوظة في: ${store.corruptCopy}',
        );
        return;
      }
      if (repairOfficeName(settings: settings, state: store.state)) {
        await settings.save();
        await store.save();
      }
      final AssistantServer server = AssistantServer(
        store,
        selfId: settings.deviceId,
        selfName: store.state.secretaryName,
      );
      await server.start();

      final TvController tv =
          widget.screen ??
          TvController(clientName: 'خادم كيان', role: 'secretary');
      // الاقتران اللي كان متسجل في برنامج السكرتارية بيتنقل هنا أول مرة،
      // فمفيش داعي إن أحمد يعيد الاقتران بعد التحديث.
      final String? savedId = settings.tvScreenId;
      final String? token = settings.tvToken;
      if (savedId != null && token != null && token.isNotEmpty) {
        await tv.restorePairing(savedId: savedId, token: token);
      }
      tv.addListener(_onScreenChanged);
      server.attachScreen(tv);
      if (!mounted) return;
      setState(() {
        _server = server;
        _tv = tv;
        _ready = true;
        _error = server.lastError;
      });
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error =
            'الخادم ماشتغلش. السبب: $e. '
            'قفل البرنامج وافتحه تاني، ولو المنفذ مشغول اقفل البرنامج التاني.',
      );
    }
  }

  void _onScreenChanged() {
    if (mounted) setState(() {});
  }

  @override
  void onWindowClose() {
    // Closing the window does not stop the office: the server keeps running,
    // which is the whole point of this program.
    unawaited(windowManager.hide());
  }

  Future<void> _quit() async {
    _tv?.dispose();
    await _server?.stop();
    await windowManager.destroy();
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    _tv?.removeListener(_onScreenChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AssistantServer? server = _server;
    final TvController? tv = _tv;
    final int openCalls = server == null
        ? 0
        : server.state.calls.where((c) => c.isOpen).length;
    return Scaffold(
      backgroundColor: Brand.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Text(
                'خادم كيان',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: Brand.navy,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'البرنامج ده بيفضل شغال في الخلفية. هو اللي بيوصل المدير '
                'بالسكرتارية، وهو اللي بينادي شاشة الريسبشن.',
                style: TextStyle(fontSize: 13, color: Brand.textSecondary),
              ),
              const SizedBox(height: 16),
              _line(
                'السيرفر',
                _ready ? 'شغال على المنفذ ${server?.port ?? '-'}' : 'بيبدأ…',
              ),
              _line(
                'الشاشة',
                tv == null
                    ? 'مش متحددة'
                    : !tv.isPaired
                    ? 'مقترنة؟ لأ — الاقتران من برنامج السكرتارية'
                    : tv.connected
                    ? 'موصولة'
                    : 'مقترنة ومش موصولة دلوقتي',
              ),
              _line('استدعاءات مستنية', '$openCalls'),
              if (_error != null) ...<Widget>[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: const TextStyle(fontSize: 13, color: Brand.danger),
                ),
              ],
              const Spacer(),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => unawaited(windowManager.hide()),
                      child: const Text('إخفاء النافذة'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => unawaited(_quit()),
                      child: const Text('خروج'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _line(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: <Widget>[
        SizedBox(
          width: 130,
          child: Text(
            label,
            style: const TextStyle(fontSize: 14, color: Brand.textSecondary),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(fontSize: 14, color: Brand.navy),
          ),
        ),
      ],
    ),
  );
}
