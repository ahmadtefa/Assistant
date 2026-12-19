import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/client.dart';
import '../core/discovery.dart';
import '../core/file_mime.dart';
import '../core/format.dart';
import '../core/startup_log.dart';
import '../core/models.dart';
import '../tv/tv_client.dart';
import '../tv/tv_controller.dart';
import '../presentation/image_size.dart';
import '../presentation/live_capture.dart';
import '../presentation/playlist.dart';
import '../tv/kiosk_exit.dart';
import '../tv/tv_screen.dart';
import '../tv/video_prep.dart';
import 'alert_service.dart';
import 'brand_name_block.dart';
import 'conversation.dart';
import 'sounds.dart';
import 'pairing.dart';
import 'picture_convert.dart';
import 'permissions.dart';
import 'layout_card.dart';
import 'model_field.dart';
import 'settings.dart';
import 'ticker_card.dart';
import 'theme.dart';
import 'version.dart';
import 'views.dart';
import 'widgets.dart';

/// The manager program: a list of the devices on the office network, the bell,
/// the tasks, and his own name.
class ManagerApp extends StatefulWidget {
  const ManagerApp({super.key, this.connectPort, this.tvController});

  /// When set, the program talks to a program on this machine instead of
  /// searching the network. Used by the screenshot test.
  final int? connectPort;

  /// When set, the program uses this screen controller instead of searching
  /// the network. Used by the screenshot test.
  final TvController? tvController;

  @override
  State<ManagerApp> createState() => _ManagerAppState();
}

class _ManagerAppState extends State<ManagerApp> with WidgetsBindingObserver {
  AppSettings? _settings;
  PresentationStore? _show;
  LiveCapture? _live;
  bool _liveBusy = false;
  int? _brightness;
  bool _sending = false;
  TvController? _tv;
  ManagerClient? _client;
  int _tab = 0;
  String? _shownAck;
  final TextEditingController _composer = TextEditingController();
  final TextEditingController _taskTitle = TextEditingController();
  DevicePermissions? _perm;
  bool _showPermissions = false;
  Timer? _permTimer;
  final TextEditingController _taskDetails = TextEditingController();
  final TextEditingController _screenIp = TextEditingController();

  /// The folder this program keeps its own settings in, shown on the screen
  /// tab so the file can be found without hunting for it.
  String? _settingsPath;
  DateTime? _taskDue;
  bool _newTaskOpen = false;

  /// True for the first seconds after the program opens, so the screen says it
  /// is still getting ready instead of looking broken.
  bool _settling = true;
  Timer? _settleTimer;

  /// The watch on the reception screen. It runs on every tab, because the
  /// office looks at the tasks and the announcements as much as at the screen.
  Timer? _watchTimer;
  bool _screenDown = false;

  /// The show page scrolls, and the reason a send failed sits at its top.
  final ScrollController _showScroll = ScrollController();

  /// One rebuild for a burst of events. The office sends something every couple
  /// of seconds, and rebuilding the page for each one made typing in a field on
  /// it heavy; the events are collected and drawn once instead.
  Timer? _rebuildTimer;

  static const List<String> _phrases = <String>[
    'تعالي',
    'القهوة',
    'الملف',
    'اتصال',
  ];

  @override
  void initState() {
    super.initState();
    _settleTimer = Timer(const Duration(seconds: 8), () {
      if (mounted) setState(() => _settling = false);
    });
    _watchTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => unawaited(_watchScreen()),
    );
    unawaited(
      AppSettings.dataDir().then((Directory d) {
        if (mounted) setState(() => _settingsPath = d.path);
      }),
    );
    _boot();
  }

  @override
  void dispose() {
    _settleTimer?.cancel();
    _watchTimer?.cancel();
    _permTimer?.cancel();
    _showScroll.dispose();
    _rebuildTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _composer.dispose();
    _taskTitle.dispose();
    _taskDetails.dispose();
    _screenIp.dispose();
    _client?.stop();
    _tv?.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    unawaited(AlertService.warmUp());
    await AlertService.fitWindow();
    await AlertService.setWindowTitle('مدير كيان');
    // The manager program keeps its own identity: on a machine that also runs
    // the secretary, the shared one is the secretary's.
    final AppSettings settings = await AppSettings.load(manager: true);
    final PresentationStore show = await PresentationStore.load();
    final ManagerClient client = ManagerClient(
      deviceId: settings.deviceId,
      name: settings.name,
      device: Platform.isWindows ? Platform.localHostname : 'Android',
    );
    client.chosenServerId = settings.chosenServerId;
    client.chosenServerName = settings.chosenServerName;
    client.onMessageArrived = (ChatMessage _) => MessageSound.play();
    client.onCallScreen = _onCallScreen;
    client.onCallEnded = _onCallEnded;
    client.addListener(_onChange);
    final TvController tv =
        widget.tvController ??
        TvController(clientName: settings.name, role: 'manager');
    tv.addListener(_onChange);
    if (widget.tvController == null) unawaited(tv.start());
    // A screen this program already paired with is picked up again by itself,
    // with the token kept on the device. No PIN is asked twice.
    if (widget.tvController == null &&
        settings.tvToken != null &&
        settings.tvScreenId != null) {
      final String savedId = settings.tvScreenId!;
      final String savedToken = settings.tvToken!;
      void restore() {
        if (tv.isPaired) return;
        unawaited(
          tv.restorePairing(
            savedId: savedId,
            token: savedToken,
            savedName: settings.tvScreenName,
          ),
        );
      }

      tv.addListener(restore);
      restore();
    }
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _show = show;
      _client = client;
      _tv = tv;
    });
    if (Platform.isAndroid) {
      final DevicePermissions p = await PermissionsBridge.status();
      if (mounted) {
        setState(() {
          _perm = p;
          _showPermissions = !settings.permissionsSeen;
        });
        _watchPermissions();
      }
    }
    final int? port = widget.connectPort;
    if (port == null) {
      client.start();
    } else {
      await client.connectDirect('127.0.0.1', port);
    }
    if (!settings.named) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _askFirstName(settings, client),
      );
    }
  }

  /// The first time the program opens it asks what this phone or computer is
  /// called, because the secretariat and the other managers see that name.
  Future<void> _askFirstName(AppSettings settings, ManagerClient client) async {
    if (!mounted) return;
    final TextEditingController c = TextEditingController(text: settings.name);
    c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length);
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('اسم الجهاز'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'الاسم ده هو اللي بيظهر للسكرتاريا وفي قايمة الأجهزة عند المديرين التانيين. تقدر تغيره في أي وقت من تاب «اسمي».',
              style: TextStyle(fontSize: 13, color: Brand.textSecondary),
            ),
            const SizedBox(height: 10),
            TextField(controller: c, autofocus: true),
          ],
        ),
        actions: <Widget>[
          FilledButton(
            onPressed: () {
              final String name = c.text.trim();
              final String finalName = name.isEmpty ? settings.name : name;
              client.setName(finalName);
              settings
                ..name = finalName
                ..named = true;
              settings.save();
              Navigator.of(ctx).pop();
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    c.dispose();
  }

  void _onChange() {
    if (!mounted) return;
    _rebuildSoon();
    final CallRequest? call = _client?.myOpenCall;
    if (call != null && call.ack != CallAck.none && _shownAck != call.id) {
      _shownAck = call.id;
      // The office server tells the screen what the secretary answered, so the
      // program only shows the answer to the manager.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (call.ack == CallAck.stopped) return;
        _toast(call.ack == CallAck.coming ? 'الرد: في الطريق' : 'الرد: مشغول');
      });
    }
  }

  /// Draws the page once for a burst of events instead of once for each one.
  void _rebuildSoon() {
    if (_rebuildTimer?.isActive ?? false) return;
    _rebuildTimer = Timer(const Duration(milliseconds: 150), () {
      _rebuildTimer = null;
      if (mounted) setState(() {});
    });
  }

  /// The office server says whether the reception screen rang. A screen the
  /// office could not ring is rung from here when this program is paired with
  /// it, and the person is told plainly either way.
  /// The call is over everywhere. The manager is told whether the reception
  /// screen let go of it too, and never that it did when it did not.
  void _onCallEnded(CallAck ack, bool screenEnded) {
    if (!mounted) return;
    if (ack == CallAck.stopped) {
      _toast(
        screenEnded
            ? 'الاستدعاء اتلغى، وشاشة الريسبشن قفلته.'
            : 'الاستدعاء اتلغى عند السكرتاريا، بس شاشة الريسبشن لسه ماردتش. '
                  'هتقفل لوحدها بعد ٤٥ ثانية.',
      );
    }
  }

  /// Stops the call this program placed, on the office and on the screen. A
  /// screen this program rang by itself is stopped from here too.
  void _stopCall(CallRequest call) {
    _client?.stopCall(call.id);
    final TvController? tv = _tv;
    if (tv != null && tv.isPaired && tv.callState == TvCallState.ringing) {
      unawaited(tv.cancelCall());
    }
  }

  void _onCallScreen(bool rung, String reason) {
    if (!mounted) return;
    if (rung) {
      _toast('شاشة الريسبشن رنت واسمك ظاهر عليها.');
      return;
    }
    final TvController? tv = _tv;
    if (tv != null && tv.isPaired) {
      unawaited(tv.ring(from: _settings?.name ?? 'المدير'));
      _toast('المكتب مقدرش يرن الشاشة، فرنيتها من هنا. السبب: $reason');
      return;
    }
    _toast('شاشة الريسبشن ماسمعتش الاستدعاء. $reason');
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final ManagerClient? client = _client;
    if (client == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_showPermissions) {
      return PermissionsScreen(onDone: _finishPermissions);
    }
    if (client.needsPairing) {
      return PairingScreen(
        secretaryName: client.state?.secretaryName,
        onSubmit: client.pairWith,
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('مدير كيان'),
        actions: <Widget>[
          if (client.phase == 'online')
            HeaderPill(
              text: 'متصل بالسكرتاريا',
              color: Brand.green,
              bg: Brand.greenSoft,
            )
          else
            HeaderPill(
              text: 'مش متصل بالسكرتاريا لسه',
              color: Brand.danger,
              bg: Brand.dangerSoft,
            ),
          const SizedBox(width: 12),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: <Widget>[
          _home(client),
          _announcements(client),
          _tasks(client),
          _screen(client),
          if (_presentation) _showTab(client),
          _myName(client),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (int i) {
          setState(() => _tab = i);
          // The announcements page is read while it is open, exactly like an
          // open conversation: without this the badge above its icon never
          // clears, and the messages badge counts the same announcement again.
          client.setOpenConversation(i == 1 ? announcementsId : null);
          if (i == 1) unawaited(_adoptScreenShow());
          // The stick and the free space are read when the show is opened, so
          // the line under the send button is about now and not about an hour
          // ago.
          if (_presentation && i == 4) unawaited(_tv?.refreshStatus());
        },
        destinations: <Widget>[
          NavigationDestination(
            icon: Badge(
              isLabelVisible: client.myUnread > 0,
              label: Text('${client.myUnread}'),
              child: const Icon(Icons.chat_bubble_outline),
            ),
            selectedIcon: const Icon(Icons.chat_bubble),
            label: 'الرسائل',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: client.unreadAnnouncements > 0,
              label: Text('${client.unreadAnnouncements}'),
              child: const Icon(Icons.campaign_outlined),
            ),
            selectedIcon: const Icon(Icons.campaign),
            label: 'الإعلانات',
          ),
          const NavigationDestination(
            icon: Icon(Icons.checklist_outlined),
            selectedIcon: Icon(Icons.checklist),
            label: 'المهام',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: _tv?.callState == TvCallState.ringing,
              child: const Icon(Icons.tv_outlined),
            ),
            selectedIcon: const Icon(Icons.tv),
            label: 'الشاشة',
          ),
          if (_presentation)
            const NavigationDestination(
              icon: Icon(Icons.slideshow_outlined),
              selectedIcon: Icon(Icons.slideshow),
              label: 'العرض',
            ),
          const NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'اسمي',
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ home

  /// The phone's settings can change while the program is open, so the state
  /// is read again when the program comes back to the front and every few
  /// seconds. The warning bar disappears by itself; nobody restarts anything.
  void _watchPermissions() {
    if (!Platform.isAndroid) return;
    WidgetsBinding.instance.addObserver(this);
    _permTimer = Timer.periodic(
      const Duration(seconds: 8),
      (_) => _refreshPermissions(),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshPermissions();
  }

  Future<void> _refreshPermissions() async {
    final DevicePermissions p = await PermissionsBridge.status();
    if (!mounted) return;
    if (p.sameAs(_perm)) return;
    setState(() => _perm = p);
  }

  Future<void> _finishPermissions() async {
    _settings
      ?..permissionsSeen = true
      ..save();
    final DevicePermissions p = await PermissionsBridge.status();
    if (!mounted) return;
    setState(() {
      _showPermissions = false;
      _perm = p;
    });
  }

  /// The list of secretariats that answered, by name and state. Choosing one
  /// here is the only way this phone moves to a different machine.
  Future<void> _chooseSecretary(ManagerClient client) async {
    final List<DiscoveredServer> found = List<DiscoveredServer>.from(
      client.servers,
    );
    if (found.isEmpty) {
      await client.rescan();
      _toast('مفيش سكرتاريا على الشبكة دلوقتي. بدوّر تاني...');
      return;
    }
    final DiscoveredServer? picked =
        await showModalBottomSheet<DiscoveredServer>(
          context: context,
          builder: (BuildContext ctx) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: <Widget>[
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Text(
                    'السكرتاريا',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: Brand.navy,
                    ),
                  ),
                ),
                for (final DiscoveredServer s in found)
                  ListTile(
                    leading: Icon(
                      s.id == client.chosenServerId
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      color: Brand.navy,
                    ),
                    title: Text(s.secretaryName),
                    subtitle: Text(
                      s.id == client.chosenServerId
                          ? 'اللي بتتعامل معاها دلوقتي'
                          : 'سكرتاريا على الشبكة',
                      style: const TextStyle(fontSize: 12),
                    ),
                    onTap: () => Navigator.of(ctx).pop(s),
                  ),
              ],
            ),
          ),
        );
    if (picked == null) return;
    await client.chooseServer(picked);
    final AppSettings? s = _settings;
    if (s != null) {
      s.chosenServerId = picked.id;
      s.chosenServerName = picked.secretaryName;
      await s.save();
    }
    if (mounted) setState(() {});
  }

  Widget _home(ManagerClient client) {
    final ServerState? state = client.state;
    final List<Device> others = client.otherDevices;
    final Device? secretary = others.cast<Device?>().firstWhere(
      (Device? d) => d?.isSecretary ?? false,
      orElse: () => null,
    );
    final List<Device> rest = others
        .where((Device d) => !d.isSecretary)
        .toList();
    final CallRequest? call = client.myOpenCall;

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
      children: <Widget>[
        if (_perm != null && !_perm!.notifications)
          PermissionsWarning(
            onOpen: () => setState(() => _showPermissions = true),
          ),
        if (client.phase != 'online')
          DisconnectedBanner(
            title: 'الاتصال مقطوع',
            subtitle:
                client.problem ??
                (client.blocked
                    ? 'الجهاز ده موقوف من شاشة السكرتاريا.'
                    : _settling
                    ? 'بيجهّز... بيدوّر على السكرتاريا'
                    : 'بيدور على السكرتاريا على الشبكة الداخلية...'),
          ),
        if (client.chosenServerId == null)
          client.servers.isEmpty
              ? EmptyHint(
                  icon: Icons.wifi_tethering_off,
                  title: _settling ? 'بيجهّز...' : 'مفيش سكرتير متصل',
                  hint: _settling
                      ? 'البرنامج بيفتح وبيدوّر على السكرتاريا على نفس الشبكة.'
                      : 'بيدوّر لوحده كل ثانيتين. اتأكد إن برنامج السكرتارية شغال '
                            'على نفس الشبكة، وبعدين اضغط «دوّر تاني».',
                )
              : const EmptyHint(
                  icon: Icons.wifi_tethering,
                  title: 'اختار السكرتاريا',
                  hint:
                      'فيه سكرتاريا على الشبكة. اختيار واحدة بيخلي الجهاز ده '
                      'عليها لحد ما تتغير من هنا.',
                )
        else
          SecretaryCard(
            name: client.chosenServerName ?? secretary?.name ?? 'سكرتاريا كيان',
            online: client.online,
            onTap: secretary == null
                ? null
                : () => _openConversation(client, secretary),
          ),
        Wrap(
          alignment: WrapAlignment.start,
          spacing: 4,
          children: <Widget>[
            TextButton.icon(
              onPressed: () => _chooseSecretary(client),
              icon: const Icon(Icons.swap_horiz, size: 18),
              label: Text(
                client.chosenServerId == null
                    ? 'اختار من القايمة'
                    : 'غيّر السكرتاريا',
              ),
            ),
            TextButton.icon(
              onPressed: () => client.rescan(),
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('دوّر تاني'),
            ),
          ],
        ),
        for (final Device d in rest) ...<Widget>[
          const SizedBox(height: 10),
          SecretaryCard(
            name: d.name,
            online: client.isOnline(d.id),
            onTap: () => _openConversation(client, d),
          ),
        ],
        const SizedBox(height: 12),
        if (call != null) ...<Widget>[
          _callCard(
            call,
            missed: state != null && state.isMissed(call, DateTime.now()),
          ),
          const SizedBox(height: 12),
        ],
        BellCard(
          enabled: client.online,
          waitingText: client.online ? null : 'في انتظار الاتصال بالسكرتاريا',
          caption: client.online ? 'ضغطة واحدة' : 'أول ما الاتصال يرجع',
          onTap: () {
            // One press for the whole office. The office server rings the
            // reception screen itself, so the call arrives even when the
            // screen was away for a moment, and it is not rung twice.
            client.placeCall();
            _toast('تم الاستدعاء للسكرتاريا. بتأكد من شاشة الريسبشن…');
          },
        ),
        const SizedBox(height: 12),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            'زرار الجرس بيوصل للسكرتاريا على طول، واسمك بيظهر على شاشة السكرتاريا.',
            style: TextStyle(fontSize: 13, color: Brand.textSecondary),
          ),
        ),
        const SizedBox(height: 12),
        if (state != null) SecretaryStatusCard(status: state.status),
      ],
    );
  }

  /// Lets the screen go: the token this program kept is dropped from the
  /// device, so the next six digits typed are a new pairing. Everything else
  /// the program remembers (the name, the company, the kiosk password) stays.
  Future<void> _unpairScreen() async {
    await _tv?.unpair();
    final AppSettings? settings = _settings;
    if (settings != null) {
      settings.tvScreenId = null;
      settings.tvScreenName = null;
      settings.tvToken = null;
      await settings.save();
    }
    if (!mounted) return;
    setState(() {});
    _toast(
      'اتفك الربط بالشاشة. اضغط «اقتران بالكود» واكتب الستة أرقام اللي '
      'عليها.',
    );
  }

  /// The one pairing step: the six digits on the screen are traded for a
  /// token that is kept on this device from then on.
  Future<void> _pairScreen(TvScreen screen) async {
    final TextEditingController pin = TextEditingController();
    final String? entered = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('كود الشاشة'),
        content: TextField(
          controller: pin,
          autofocus: true,
          maxLength: 6,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'الستة أرقام اللي على الشاشة',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('رجوع'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(pin.text.trim()),
            child: const Text('اقتران'),
          ),
        ],
      ),
    );
    if (entered == null || entered.isEmpty) return;
    try {
      // This tab drives the show, so it pairs as a display.
      await _tv?.pair(screen, entered, clientRole: 'display');
    } on TvError {
      return; // The card shows the line with the cause and the fix.
    }
    final AppSettings? settings = _settings;
    final String? token = _tv?.token;
    if (settings != null && token != null) {
      settings.tvScreenId = screen.id;
      settings.tvScreenName = screen.name;
      settings.tvToken = token;
      await settings.save();
    }
    if (mounted) setState(() {});
  }

  Widget _callCard(CallRequest call, {bool missed = false}) {
    final bool waiting = call.ack == CallAck.none;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Brand.hair),
      ),
      child: Column(
        children: <Widget>[
          Container(
            width: 84,
            height: 84,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Brand.navy,
            ),
            child: const Icon(
              Icons.notifications_active,
              size: 40,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            missed
                ? 'استدعاء فات'
                : waiting
                ? 'تم الاستدعاء، في انتظار الرد'
                : call.ack == CallAck.coming
                ? 'الرد: في الطريق'
                : call.ack == CallAck.stopped
                ? 'الاستدعاء اتلغى'
                : 'الرد: مشغول',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: waiting
                  ? Brand.navy
                  : call.ack == CallAck.coming
                  ? Brand.green
                  : Brand.amber,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'الاستدعاء ${fmtWhen(call.at)}',
            style: const TextStyle(fontSize: 12, color: Brand.textSecondary),
          ),
          if (waiting && !missed) ...<Widget>[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => _stopCall(call),
              icon: const Icon(Icons.notifications_off_outlined, size: 18),
              label: const Text('وقف الاستدعاء'),
            ),
          ],
        ],
      ),
    );
  }

  // -------------------------------------------------------------- messages

  void _openConversation(ManagerClient client, Device other) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => ConversationScreen(
          title: deviceLabel(other, client.otherDevices),
          subtitle: other.isSecretary ? 'سكرتاريا' : 'جهاز على الشبكة',
          listenable: client,
          messages: () => client.messagesWith(other.id),
          selfId: client.deviceId,
          online: client.online,
          peerId: other.id,
          peerBlocked: other.blocked,
          onOpen: () {
            client.setOpenConversation(
              conversationIdFor(client.deviceId, other.id),
            );
            client.markRead(conversationIdFor(client.deviceId, other.id));
          },
          onClose: () => client.setOpenConversation(null),
          onSend: (String text) =>
              client.sendTo(other.id, text: text, queuedAt: nowIso()),
          pending: client.waiting,
          onRetry: client.flushNow,
          onAttach: () => _attachTo(client, other.id),
          onOpenFile: (ChatMessage m) => _download(client, m),
          phrases: _phrases,
          hint: 'اكتب رسالة للسكرتاريا...',
          composer: _composer,
        ),
      ),
    );
  }

  // ---------------------------------------------------------- announcements

  Widget _announcements(ManagerClient client) {
    final List<ChatMessage> messages = client.announcements;
    return Column(
      children: <Widget>[
        Container(
          color: Brand.amberSoft,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Brand.amber,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.campaign,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'الإعلانات',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: Brand.amber,
                      ),
                    ),
                    Text(
                      'الرسالة بتوصل لكل الأجهزة على الشبكة',
                      style: TextStyle(
                        fontSize: 12,
                        color: Brand.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: messages.isEmpty
              ? const EmptyHint(
                  icon: Icons.campaign_outlined,
                  title: 'مفيش إعلانات',
                  hint: 'أول إعلان هيوصل لكل الأجهزة.',
                )
              : ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(12),
                  itemCount: messages.length,
                  itemBuilder: (BuildContext c, int i) {
                    final ChatMessage m = messages[messages.length - 1 - i];
                    return _announcementCard(client, m);
                  },
                ),
        ),
        Composer(
          controller: _composer,
          hint: 'اكتب إعلان...',
          amber: true,
          onSend: () {
            final String text = _composer.text.trim();
            if (text.isEmpty) return;
            _composer.clear();
            client.announce(text: text);
          },
          onAttach: () => _attachAnnouncement(client),
        ),
      ],
    );
  }

  /// Whether every other device on the network has this announcement, or has
  /// opened it. A device that has not said so yet leaves the mark where it
  /// was instead of guessing.
  bool _allOthers(ManagerClient client, ChatMessage m, {required bool read}) {
    final List<Device> others = client.otherDevices;
    if (others.isEmpty) return false;
    for (final Device d in others) {
      final bool ok = read ? m.readByDevice(d.id) : m.deliveredToDevice(d.id);
      if (!ok) return false;
    }
    return true;
  }

  Widget _announcementCard(ManagerClient client, ChatMessage m) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: BoxDecoration(
        color: Brand.amberSoft,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Brand.amberLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  m.fromName,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Brand.amber,
                  ),
                ),
              ),
              Text(
                fmtTime(m.at),
                style: const TextStyle(
                  fontSize: 12,
                  color: Brand.textSecondary,
                ),
              ),
              if (m.fromId == client.deviceId) ...<Widget>[
                const SizedBox(width: 6),
                AnnouncementTicks(
                  delivered: _allOthers(client, m, read: false),
                  read: _allOthers(client, m, read: true),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Text(
            m.text,
            style: const TextStyle(
              fontSize: 15,
              color: Brand.navy,
              height: 1.5,
            ),
          ),
          if (m.hasFile) ...<Widget>[
            const SizedBox(height: 8),
            FileRow(
              name: m.fileName ?? 'ملف',
              size: m.fileSize,
              mime: m.fileMime,
              onTap: () => _download(client, m),
            ),
          ],
        ],
      ),
    );
  }

  // ----------------------------------------------------------------- tasks

  Widget _tasks(ManagerClient client) {
    final List<WorkTask> tasks = client.myTasks;
    return Column(
      children: <Widget>[
        Container(
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: const Row(
            children: <Widget>[
              Text(
                'مهامك للسكرتاريا',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: Brand.navy,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: <Widget>[
              for (final WorkTask t in tasks) ...<Widget>[
                _taskCard(t),
                const SizedBox(height: 10),
              ],
              if (_newTaskOpen) _newTaskCard(client),
              if (!_newTaskOpen)
                FilledButton(
                  onPressed: () => setState(() => _newTaskOpen = true),
                  style: FilledButton.styleFrom(
                    backgroundColor: Brand.navy,
                    minimumSize: const Size(double.infinity, 52),
                  ),
                  child: const Text('مهمة جديدة'),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _taskCard(WorkTask t) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Brand.hair),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  t.title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Brand.navy,
                    decoration: t.isDone ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
            ],
          ),
          if (t.details.isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              t.details,
              style: const TextStyle(fontSize: 13, color: Brand.textSecondary),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              StatusChip(
                text: t.dueAt == null
                    ? 'من غير موعد'
                    : 'الساعة ${fmtTime(t.dueAt)}',
                color: Brand.textSecondary,
                bg: const Color(0xFFEDF1F6),
              ),
              if (t.isDone)
                StatusChip(
                  text: 'خلصت ${fmtWhen(t.doneAt)}',
                  color: Brand.green,
                  bg: Brand.greenSoft,
                )
              else
                StatusChip(
                  text: isOverdue(t.dueAt) ? 'فات موعدها' : 'منتظر',
                  color: Brand.amber,
                  bg: Brand.amberSoft,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _newTaskCard(ManagerClient client) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Brand.hair),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Text(
                'مهمة جديدة',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: Brand.navy,
                ),
              ),
              const Spacer(),
              const Text(
                'مهمة للسكرتاريا',
                style: TextStyle(fontSize: 12, color: Brand.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _taskTitle,
            autofocus: true,
            decoration: const InputDecoration(hintText: 'المهمة'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _taskDetails,
            decoration: const InputDecoration(hintText: 'تفاصيل'),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final DateTime? d = await showDatePicker(
                      context: context,
                      initialDate: _taskDue ?? DateTime.now(),
                      firstDate: DateTime.now().subtract(
                        const Duration(days: 1),
                      ),
                      lastDate: DateTime.now().add(const Duration(days: 730)),
                    );
                    if (d == null) return;
                    setState(
                      () => _taskDue = DateTime(
                        d.year,
                        d.month,
                        d.day,
                        _taskDue?.hour ?? 10,
                        _taskDue?.minute ?? 0,
                      ),
                    );
                  },
                  icon: const Icon(Icons.calendar_today, size: 18),
                  label: Text(
                    _taskDue == null
                        ? 'الموعد'
                        : fmtDate(_taskDue!.toIso8601String()),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final TimeOfDay? t = await showTimePicker(
                      context: context,
                      initialTime: _taskDue == null
                          ? const TimeOfDay(hour: 10, minute: 0)
                          : TimeOfDay.fromDateTime(_taskDue!),
                    );
                    if (t == null) return;
                    final DateTime base = _taskDue ?? DateTime.now();
                    setState(
                      () => _taskDue = DateTime(
                        base.year,
                        base.month,
                        base.day,
                        t.hour,
                        t.minute,
                      ),
                    );
                  },
                  icon: const Icon(Icons.schedule, size: 18),
                  label: Text(
                    _taskDue == null
                        ? 'الساعة'
                        : fmtTime(_taskDue!.toIso8601String()),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: () {
                    if (_taskTitle.text.trim().isEmpty) return;
                    client.createTask(
                      title: _taskTitle.text,
                      details: _taskDetails.text,
                      dueAt: _taskDue?.toIso8601String(),
                    );
                    _taskTitle.clear();
                    _taskDetails.clear();
                    setState(() {
                      _taskDue = null;
                      _newTaskOpen = false;
                    });
                  },
                  style: FilledButton.styleFrom(backgroundColor: Brand.navy),
                  child: const Text('حفظ'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => setState(() {
                    _newTaskOpen = false;
                    _taskTitle.clear();
                    _taskDetails.clear();
                    _taskDue = null;
                  }),
                  child: const Text('إلغاء'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ name

  // ---------------------------------------------------------------- screen

  /// The reception screen on the office network: the bell, and the kiosk
  /// exit. Both are controlled from here, not from the screen.
  Widget _screen(ManagerClient client) {
    final TvController? tv = _tv;
    final List<TvScreen> screens = tv?.screens ?? <TvScreen>[];
    final bool set = (_settings?.kioskExitHash ?? '').isNotEmpty;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        _screensStatus(tv, screens),
        const SizedBox(height: 12),
        if (tv != null && screens.isNotEmpty)
          TvScreenCard(
            screenName: tv.screen?.name ?? screens.first.name,
            paired: tv.isPaired,
            state: tv.callState,
            problem: tv.problem,
            onPair: () => _pairScreen(tv.screen ?? screens.first),
            // The bell goes through the office server, exactly like the bell in
            // the messages tab: the server keeps the call, shows it on the
            // secretary's screen with the manager's name, and rings the
            // reception screen itself. Ringing the screen straight from here
            // lit the screen and told the secretary nothing.
            onRing: () {
              if (client.online) {
                client.placeCall();
                _toast('تم الاستدعاء للسكرتاريا. بتأكد من شاشة الريسبشن…');
                return;
              }
              // The secretary program is not on the network, so the screen is
              // rung on its own: somebody at reception hears it, nobody can
              // answer it, and the button says so.
              unawaited(tv.ring(from: _settings?.name ?? 'المدير'));
              _toast('السكرتاريا مش متصلة. الشاشة رنت بس، ومحدش هيرد.');
            },
            onAnswer: () => tv.answer(),
            onUnpair: _unpairScreen,
            // With the secretary on the network the bell is an office call, and
            // its reply is shown in the messages page with every other call.
            showCall: !client.online,
          )
        else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Brand.hair),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'مفيش شاشات',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Brand.navy,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  'اكتب IP الشاشة تحت، أو اسمح للبرنامج في الفايروول عشان '
                  'البحث يلاقيها لوحده.',
                  style: TextStyle(fontSize: 13, color: Brand.textSecondary),
                ),
              ],
            ),
          ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            client.online
                ? 'زرار الجرس بيبعت الاستدعاء للسكرتاريا، وهي اللي بترن الشاشة. '
                      'الرد بيوصل من شاشة السكرتاريا.'
                : 'السكرتاريا مش متصلة. الجرس هيرن الشاشة بس ومحدش هيرد.',
            style: const TextStyle(fontSize: 12, color: Brand.textSecondary),
          ),
        ),
        const SizedBox(height: 12),
        _screenAddressCard(tv),
        const SizedBox(height: 10),
        _diagnosticsCard(tv),
        if (_settingsPath != null) ...<Widget>[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              'إعدادات الربط محفوظة في: ${_settingsPath!}',
              style: const TextStyle(fontSize: 11, color: Brand.mute),
            ),
          ),
        ],
        const SizedBox(height: 14),
        _kioskCard(set: set, paired: tv?.isPaired ?? false),
      ],
    );
  }

  /// The screen's own numbers, read from its machine: whether it is dropping
  /// frames, how much memory is left, where the files are. «اعرضها على
  /// التلفزيون» opens the same panel on the TV for a minute.
  Widget _diagnosticsCard(TvController? tv) {
    final bool paired = tv?.isPaired ?? false;
    final Map<String, dynamic>? d = tv?.diagnostics;
    String line(String label, Object? v) => '$label: ${v ?? '-'}';
    final List<String> lines = <String>[];
    if (d != null) {
      Object? storage = d['storage'];
      if (storage is List) storage = storage.join(' | ');
      lines.addAll(<String>[
        line('الإطارات', d['frames']),
        line('إطار في الثانية', d['fps']),
        line('إطارات متقطعة', d['jankyFrames']),
        line('أطول إطار (ملّي ثانية)', d['worstFrameMs']),
        line('الذاكرة (ميجا)', d['memoryMb']),
        line('التخزين', storage),
        line('مكان الملفات', d['contentPath']),
        line(
          'مكان التخزين',
          switch (storageModeFrom(
            d,
            usb: d['usbPresent'] == true,
            free: (d['usbFreeBytes'] as num?)?.toInt() ??
                (d['freeBytes'] as num?)?.toInt() ??
                0,
            total: (d['usbTotalBytes'] as num?)?.toInt() ??
                (d['totalBytes'] as num?)?.toInt() ??
                0,
          )) {
            'flash' => 'فلاشة',
            'internal' => 'ذاكرة الشاشة',
            'none' => 'مفيش',
            _ => 'الشاشة مقالتش',
          },
        ),
        line('المساحة الفاضية (بايت)', d['freeBytes']),
        line('المساحة الكلية (بايت)', d['totalBytes']),
        line('شغال دلوقتي', d['nowTitle']),
        line('بيتشغل', d['nowPlaying']),
      ]);
    }
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Brand.hair),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const Text(
            'تشخيص الشاشة',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: Brand.navy,
            ),
          ),
          // The number of the build, so which copy is running is never a
          // question nobody can answer from the program itself.
          Text(
            'نسخة البرنامج $kayanVersion',
            style: const TextStyle(fontSize: 12, color: Brand.mute),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              OutlinedButton(
                onPressed: paired ? () => tv!.readDiagnostics() : null,
                child: const Text('تشخيص الشاشة'),
              ),
              OutlinedButton(
                onPressed: paired
                    ? () => tv!.showDiagnosticsOnScreen(seconds: 60)
                    : null,
                child: const Text('اعرضها على التلفزيون'),
              ),
            ],
          ),
          if (!paired)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'الشاشة مش مقترنة. اقترن بالكود الأول.',
                style: TextStyle(fontSize: 12, color: Brand.mute),
              ),
            ),
          if (tv?.diagnosticsError != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                tv!.diagnosticsError!,
                style: const TextStyle(fontSize: 12, color: Brand.danger),
              ),
            ),
          if (tv?.diagnosticsNote != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                tv!.diagnosticsNote!,
                style: const TextStyle(fontSize: 12, color: Brand.mute),
              ),
            ),
          for (final String l in lines)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                l,
                style: const TextStyle(fontSize: 12, color: Brand.navy),
              ),
            ),
        ],
      ),
    );
  }

  /// Every screen the program can see, with a dot and the time it last
  /// answered, and one line that adds them up. A screen that is out stays in
  /// the list with its old time: a screen that disappears from the list looks
  /// like a screen that was never there.
  Widget _screensStatus(TvController? tv, List<TvScreen> screens) {
    final TvScreen? connected = tv?.screen;
    final bool online = connected != null && tv!.problem == null;
    final bool reconnecting = tv?.reconnecting ?? false;
    final int total = screens.isEmpty
        ? (connected == null ? 0 : 1)
        : screens.length;
    final int up = online ? 1 : 0;
    final int percent = total == 0 ? 0 : (up * 100 / total).round();
    final DateTime? last = tv?.lastOkAt;
    final String lastLine = last == null
        ? 'آخر اتصال: لسه مفيش'
        : 'آخر اتصال: ${_clock(last)}';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Brand.hair),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: online
                      ? Brand.green
                      : (reconnecting ? Brand.amber : Brand.danger),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                online
                    ? 'متصلة $up من $total ($percent%)'
                    : (reconnecting
                          ? 'جاري إعادة الاتصال بالشاشة…'
                          : 'متصلة $up من $total ($percent%)'),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Brand.navy,
                ),
              ),
              const Spacer(),
              Text(
                lastLine,
                style: const TextStyle(fontSize: 12, color: Brand.mute),
              ),
            ],
          ),
          if (total > 0) ...<Widget>[
            const SizedBox(height: 8),
            for (final TvScreen one in screens)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color:
                            connected != null &&
                                connected.ip == one.ip &&
                                connected.port == one.port &&
                                online
                            ? Brand.green
                            : Brand.mute,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${one.name} — ${one.ip}:${one.port}',
                        style: const TextStyle(
                          fontSize: 13,
                          color: Brand.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  static const int _screenDownNotice = 7301;
  static const int _screenBackNotice = 7302;

  /// Starts the show tab from what the screen is showing now.
  ///
  /// A manager that just connected, or that was closed and opened again, must
  /// not begin from empty fields: sending from empty fields wipes the office's
  /// show. The screen is the one that remembers what was last applied.
  Future<void> _adoptScreenShow() async {
    final PresentationStore? store = _show;
    final TvController? tv = _tv;
    if (store == null || tv == null || !tv.isPaired) return;
    final Map<String, dynamic>? saved = await tv.fetchSavedShow();
    if (saved == null) return;
    final Playlist? shown = Playlist.fromManifest(
      saved,
      local: store.presentation.playlist.items,
    );
    if (shown == null || !mounted) return;
    final Ticker? strip = Playlist.tickerFromManifest(saved);
    setState(() {
      store.presentation.playlist
        ..layout = shown.layout
        ..gap = shown.gap
        ..background = shown.background
        ..slotShadow = shown.slotShadow;
      store.presentation.playlist.slots
        ..clear()
        ..addAll(shown.slots);
      if (strip != null) store.presentation.ticker = strip;
    });
    await store.save();
  }

  /// Asks the screen whether it is still there, and says it once when it goes
  /// and once when it comes back. Nothing is said again while the state stays
  /// the same, so a screen that is out for an hour rings once, not 360 times.
  Future<void> _watchScreen() async {
    final TvController? tv = _tv;
    if (tv == null || !tv.isPaired) return;
    final bool up = await tv.checkReachable();
    if (!mounted) return;
    final String name = tv.screen?.name ?? 'شاشة الريسبشن';
    // The screen is only called down after three tries in a row failed: one
    // quiet socket on an office network is not a screen that is gone.
    if (!up && tv.problem != null && !_screenDown) {
      _screenDown = true;
      await AlertService.notify(
        id: _screenDownNotice,
        title: 'الشاشة وقعت',
        body: '$name — وقعت الساعة ${_clock(DateTime.now())}',
      );
      await AlertService.startScreenRing();
      if (mounted) setState(() {});
    } else if (up && _screenDown) {
      _screenDown = false;
      AlertService.stopScreenRing();
      await AlertService.clearNotice(_screenDownNotice);
      await AlertService.notify(
        id: _screenBackNotice,
        title: 'الشاشة رجعت',
        body: '$name — رجعت الساعة ${_clock(DateTime.now())}',
      );
      if (mounted) setState(() {});
    }
  }

  /// The clock as the office reads it, in western digits.
  String _clock(DateTime at) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(at.hour)}:${two(at.minute)}:${two(at.second)}';
  }

  /// The address box and the state of the line to the screen.
  ///
  /// Discovery is the part a firewall and a network that isolates its clients
  /// break, and it is the part nobody can see. This card says which address
  /// this machine is talking from, whether a screen answered, and takes the
  /// screen's address when the search cannot find it.
  Widget _screenAddressCard(TvController? tv) {
    final List<String> local = tv?.localAddresses ?? <String>[];
    final TvScreen? connected = tv?.screen;
    final String state;
    final Color stateColor;
    if (connected == null) {
      state = 'مش متصلة بأي شاشة';
      stateColor = Brand.amber;
    } else if (tv!.isPaired) {
      state = 'متصلة ومقترنة بـ ${connected.ip}:${connected.port}';
      stateColor = Brand.green;
    } else {
      state =
          'لاقيتها على ${connected.ip}:${connected.port} — محتاجة اقتران بالكود';
      stateColor = Brand.amber;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Brand.hair),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const Text(
            'شاشة الريسبشن',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Brand.navy,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            local.isEmpty
                ? 'IP الجهاز: مش معروف — الجهاز مش على الشبكة'
                : 'IP الجهاز: ${local.join(' / ')}',
            style: const TextStyle(fontSize: 13, color: Brand.textSecondary),
          ),
          const SizedBox(height: 2),
          Text(state, style: TextStyle(fontSize: 13, color: stateColor)),
          const SizedBox(height: 2),
          Text(
            _heardLine(tv),
            style: TextStyle(
              fontSize: 13,
              color: (tv?.heardCount ?? 0) > 0
                  ? Brand.textSecondary
                  : Brand.amber,
            ),
          ),
          if (tv?.problem != null) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              tv!.problem!,
              style: const TextStyle(fontSize: 12, color: Brand.amber),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: _screenIp,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'IP الشاشة',
                    hintText: '192.168.1.20',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () => _connectScreenByAddress(tv),
                style: FilledButton.styleFrom(backgroundColor: Brand.navy),
                child: const Text('اتصال'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => tv?.rescan(),
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('دوّر تاني'),
            ),
          ),
        ],
      ),
    );
  }

  /// What came back on the discovery port, in one line.
  ///
  /// A network that eats the answers and a screen that is not running look the
  /// same from the outside. This line tells the two apart.
  String _heardLine(TvController? tv) {
    final int count = tv?.heardCount ?? 0;
    if (count == 0) {
      return 'بورت 47801: مفيش أي رد لحد دلوقتي — يا إما الفايروول قافل '
          'البورت، يا إما الشاشة مش شغالة.';
    }
    final String from = tv?.lastHeardFrom ?? '';
    final String how = count == 1 ? 'رد واحد' : '$count ردود';
    final DateTime? at = tv?.lastHeardAt;
    final String time = at == null
        ? ''
        : ' (${at.hour.toString().padLeft(2, '0')}:'
              '${at.minute.toString().padLeft(2, '0')})';
    return 'بورت 47801: وصل $how، آخر واحد من $from$time';
  }

  /// Connects to the address in the box, and says what happened.
  Future<void> _connectScreenByAddress(TvController? tv) async {
    if (tv == null) return;
    final String typed = _screenIp.text.trim();
    if (typed.isEmpty) {
      _toast('اكتب IP الشاشة الأول');
      return;
    }
    final TvScreen? found = await tv.connectToAddress(typed);
    if (!mounted) return;
    if (found == null) {
      _toast(tv.problem ?? 'مش قادر أوصل للشاشة');
      setState(() {});
      return;
    }
    _toast('الشاشة ردت على ${found.ip}:${found.port}. اقترن بكود الستة أرقام.');
    setState(() {});
    // A screen that answered at this address with another name is another
    // screen, and the code it shows is a new one: ask for it instead of
    // leaving a pairing that will never work.
    if ((_settings?.tvScreenId ?? '') != found.id) {
      await _pairScreen(found);
    }
  }

  /// The kiosk exit: one command from here, checked with a password that
  /// lives in this program. The screen runs it without asking anybody.
  Widget _kioskCard({required bool set, required bool paired}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Brand.hair),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const Text(
            'قفل الكشك',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Brand.navy,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            set
                ? 'الخروج من الكشك بكلمة سر من هنا. الشاشة بتنفذ الأمر من غير '
                      'ما تسأل حد، ومفيش إعداد للخروج على الشاشة نفسها.'
                : 'الخروج من الكشك بيتحكم منه هنا، مش من الشاشة. حط كلمة سر '
                      'الخروج الأول، وبعدها الشاشة تخرج بكلمة السر دي من غير '
                      'ما تسأل حد.',
            style: const TextStyle(fontSize: 13, color: Brand.textSecondary),
          ),
          const SizedBox(height: 12),
          if (!set)
            FilledButton.icon(
              onPressed: _setKioskPassword,
              style: FilledButton.styleFrom(backgroundColor: Brand.navy),
              icon: const Icon(Icons.lock_outline, size: 18),
              label: const Text('حط كلمة سر الخروج'),
            )
          else ...<Widget>[
            FilledButton.icon(
              onPressed: paired ? _exitKiosk : null,
              style: FilledButton.styleFrom(backgroundColor: Brand.navy),
              icon: const Icon(Icons.lock_open, size: 18),
              label: const Text('خروج من الكشك'),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: _setKioskPassword,
              child: const Text('غيّر كلمة السر'),
            ),
          ],
        ],
      ),
    );
  }

  /// Sets the exit password. Only its fingerprint stays on this device.
  Future<void> _setKioskPassword() async {
    final TextEditingController first = TextEditingController();
    final TextEditingController again = TextEditingController();
    final String? chosen = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) {
        String? line;
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setLocal) => AlertDialog(
            title: const Text('كلمة سر الخروج من الكشك'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                TextField(
                  controller: first,
                  autofocus: true,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'كلمة السر'),
                ),
                TextField(
                  controller: again,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'كلمة السر تاني',
                  ),
                ),
                if (line != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      line!,
                      style: const TextStyle(fontSize: 12, color: Brand.danger),
                    ),
                  ),
              ],
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('رجوع'),
              ),
              FilledButton(
                onPressed: () {
                  final String? p = kioskExitProblem(first.text, again.text);
                  if (p != null) {
                    setLocal(() => line = p);
                    return;
                  }
                  Navigator.of(ctx).pop(first.text);
                },
                child: const Text('حفظ'),
              ),
            ],
          ),
        );
      },
    );
    first.dispose();
    again.dispose();
    if (chosen == null || chosen.isEmpty) return;
    final AppSettings? s = _settings;
    if (s == null) return;
    s.kioskExitHash = kioskExitFingerprint(chosen);
    await s.save();
    if (mounted) setState(() {});
    _toast('كلمة سر الخروج اتحفظت');
  }

  /// Asks for the password, checks it here, and only then tells the screen.
  Future<void> _exitKiosk() async {
    final TextEditingController typed = TextEditingController();
    final String? entered = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('خروج من الكشك'),
        content: TextField(
          controller: typed,
          autofocus: true,
          obscureText: true,
          decoration: const InputDecoration(labelText: 'كلمة سر الخروج'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('رجوع'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(typed.text),
            child: const Text('خروج'),
          ),
        ],
      ),
    );
    typed.dispose();
    if (entered == null) return;
    if (!kioskExitMatches(entered, _settings?.kioskExitHash)) {
      _toast('كلمة السر غلط. الشاشة زي ما هي، وجرب تاني.');
      return;
    }
    final bool done = await (_tv?.exitKiosk() ?? Future<bool>.value(false));
    if (!mounted) return;
    _toast(
      done
          ? 'الشاشة خرجت من الكشك'
          : 'مش قادر أخرج الشاشة من الكشك. السبب مكتوب في كارت الشاشة.',
    );
    setState(() {});
  }

  // ----------------------------------------------------------- presentation

  /// The show lives on the Windows manager program: the files, their order,
  /// how long each picture stays, the shape, the hours, and what was sent.
  /// The Android version calls the desk and follows the screen only.
  bool get _presentation => Platform.isWindows || widget.tvController != null;

  Widget _showTab(ManagerClient client) {
    final PresentationStore? store = _show;
    if (store == null) return const SizedBox.shrink();
    final Presentation show = store.presentation;
    final Playlist list = show.playlist;
    final TvScreenStatus? status = _tv?.screenStatus;
    final bool paired = _tv?.isPaired ?? false;
    final List<String> problems = list.problems;

    return ListView(
      controller: _showScroll,
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        if (_tv?.problem != null) ...<Widget>[
          _card(<Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Icon(Icons.error_outline, size: 20, color: Brand.danger),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _tv!.problem!,
                    style: const TextStyle(fontSize: 13, color: Brand.danger),
                  ),
                ),
              ],
            ),
          ]),
          const SizedBox(height: 12),
        ],
        _card(<Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.tv, size: 20, color: Brand.navy),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'الشاشة: ${_tv?.screen?.name ?? _settings?.tvScreenName ?? 'مش مقترنة'}',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Brand.navy,
                  ),
                ),
              ),
              TextButton(
                onPressed: () async {
                  await _tv?.refreshStatus();
                  if (mounted) setState(() {});
                },
                child: const Text('تحديث'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            status?.line ??
                (paired
                    ? 'الشاشة مقترنة. اضغط «تحديث» علشان تشوف التخزين والمساحة.'
                    : 'الشاشة مش مقترنة. اقترن بيها من تاب «الشاشة» الأول.'),
            style: const TextStyle(fontSize: 12, color: Brand.textSecondary),
          ),
        ]),
        const SizedBox(height: 12),
        _card(<Widget>[
          Row(
            children: <Widget>[
              const Expanded(
                child: Text(
                  'ملفات العرض',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Brand.navy,
                  ),
                ),
              ),
              Text(
                '${list.items.length} ملف',
                style: const TextStyle(fontSize: 12, color: Brand.mute),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (list.items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Text(
                'مفيش ملفات لسه. ضيف صور أو فيديوهات، ورتبهم بالسحب.',
                style: TextStyle(fontSize: 13, color: Brand.textSecondary),
              ),
            )
          else
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              itemCount: list.items.length,
              onReorder: (int from, int to) {
                setState(() {
                  if (to > from) to -= 1;
                  final MediaItem item = list.items.removeAt(from);
                  list.items.insert(to, item);
                });
                store.save();
              },
              itemBuilder: (BuildContext ctx, int i) {
                final MediaItem item = list.items[i];
                return Padding(
                  key: ValueKey<String>(item.path),
                  padding: const EdgeInsets.only(bottom: 6),
                  child: _mediaRow(store, list, item, i),
                );
              },
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _addMedia(store),
            icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
            label: const Text('ضيف صور أو فيديوهات'),
          ),
        ]),
        const SizedBox(height: 12),
        LayoutCard(
          playlist: list,
          onChanged: () {
            setState(() {});
            store.save();
          },
          onAddFiles: (PlaylistSlot slot) => _addMediaToSlot(store, slot),
          onSplit: () => _splitIntoSlots(store),
          onSingleImage: () => _oneImage(store),
          onAddMedia: () => _addMedia(store),
          onNote: _toast,
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            list.items.isEmpty
                ? 'لسه مفيش ملفات، فمفيش لفة. ضيف صور أو فيديوهات، وكل صورة '
                      'بتاخد $defaultImageSeconds ثواني إلا لو غيّرتها.'
                : 'الصور بتاخد ${list.roundSeconds} ثانية في اللفة'
                      '${list.videoCount > 0 ? '، و${list.videoCount} فيديو بيلعب لآخره' : ''}.',
            style: const TextStyle(fontSize: 12, color: Brand.mute),
          ),
        ),
        const SizedBox(height: 12),
        _card(<Widget>[
          Row(
            children: <Widget>[
              const Expanded(
                child: Text(
                  'جدول التشغيل',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Brand.navy,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => _addWindow(store),
                child: const Text('ضيف موعد'),
              ),
            ],
          ),
          if (show.windows.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                'من غير مواعيد، العرض بيشتغل طول اليوم.',
                style: TextStyle(fontSize: 12, color: Brand.textSecondary),
              ),
            ),
          for (final ShowWindow w in show.windows)
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'من ${w.start} لـ ${w.end}',
                    style: TextStyle(
                      fontSize: 13,
                      color: w.valid ? Brand.textSecondary : Brand.danger,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () {
                    setState(() => show.windows.remove(w));
                    store.save();
                  },
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
        ]),
        const SizedBox(height: 12),
        if (problems.isNotEmpty)
          _card(<Widget>[
            for (final String line in problems)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  line,
                  style: const TextStyle(fontSize: 12, color: Brand.danger),
                ),
              ),
          ]),
        if (_sending) ...<Widget>[
          _card(<Widget>[
            Text(
              (_tv?.preparing ?? false)
                  ? 'بيجهّز الفيديو: ${_tv?.uploadingFile ?? ''}'
                  : 'بيتبعت: ${_tv?.uploadingFile ?? 'بيبدأ'}',
              style: const TextStyle(fontSize: 13, color: Brand.navy),
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: _tv?.uploadProgress,
              backgroundColor: Brand.hair,
              color: Brand.navy,
            ),
            const SizedBox(height: 6),
            Text(
              _tv?.uploadProgress == null
                  ? 'بيحسب المساحة الأول.'
                  : (_tv?.preparing ?? false)
                  ? 'التحويل خلص ${((_tv!.uploadProgress!) * 100).round()}٪. '
                        'الفيديو بيتحوّل مرة واحدة لشكل الشاشة.'
                  : 'خلص ${((_tv!.uploadProgress!) * 100).round()}٪',
              style: const TextStyle(fontSize: 12, color: Brand.mute),
            ),
            if (_tv?.preparing ?? false) ...<Widget>[
              const SizedBox(height: 4),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () => _tv?.cancelPrep(),
                  icon: const Icon(Icons.stop_circle_outlined, size: 18),
                  label: const Text('إلغاء التحويل'),
                ),
              ),
            ],
          ]),
          const SizedBox(height: 12),
        ],
        FilledButton.icon(
          onPressed: (_sending || problems.isNotEmpty || !paired)
              ? null
              : () => _sendShow(store),
          style: FilledButton.styleFrom(backgroundColor: Brand.navy),
          icon: const Icon(Icons.send, size: 18),
          label: Text(_sending ? 'بيتبعت…' : 'إرسال للشاشة'),
        ),
        const SizedBox(height: 12),
        _brightnessCard(),
        const SizedBox(height: 12),
        _brandCard(store),
        const SizedBox(height: 12),
        _tickerCard(store),
        const SizedBox(height: 12),
        _powerCard(store),
        const SizedBox(height: 12),
        _onScreenCard(),
        const SizedBox(height: 12),
        _liveCard(),
        const SizedBox(height: 16),
        _card(<Widget>[
          const Text(
            'سجل الإرسال',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Brand.navy,
            ),
          ),
          const SizedBox(height: 6),
          if (show.log.isEmpty)
            const Text(
              'لسه مفيش حاجة اتبعتت.',
              style: TextStyle(fontSize: 12, color: Brand.textSecondary),
            ),
          for (final SendEntry e in show.log.take(8))
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '${e.at} — ${e.count} ملف لـ ${e.screen} (${e.layout})',
                style: const TextStyle(
                  fontSize: 12,
                  color: Brand.textSecondary,
                ),
              ),
            ),
        ]),
      ],
    );
  }

  /// The screen's brightness. It reads the value the screen is on now and
  /// settles on what the screen answers, which may be inside a narrower range.
  Widget _brightnessCard() {
    final int shown = _brightness ?? _tv?.screenStatus?.brightness ?? 0;
    final bool known = shown > 0;
    final int value = known ? shown.clamp(10, 100) : 60;
    return _card(<Widget>[
      const Text(
        'سطوع الشاشة',
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: Brand.navy,
        ),
      ),
      const SizedBox(height: 6),
      Text(
        known
            ? 'الشاشة على $shown٪ دلوقتي.'
            : 'اضغط «اقرأ من الشاشة» الأول علشان السطوع الحالي يبان.',
        style: const TextStyle(fontSize: 12, color: Brand.textSecondary),
      ),
      Row(
        children: <Widget>[
          const Text('١٠', style: TextStyle(fontSize: 11, color: Brand.mute)),
          Expanded(
            child: Slider(
              value: value.toDouble(),
              min: 10,
              max: 100,
              divisions: 18,
              label: '$value٪',
              onChanged: (double v) => setState(() => _brightness = v.round()),
              onChangeEnd: (double v) async {
                final int? settled = await _tv?.setBrightness(v.round());
                if (!mounted) return;
                setState(() => _brightness = settled ?? v.round());
                if (settled == null) {
                  _toast('السطوع مش اتبعت. السبب مكتوب تحت.');
                }
              },
            ),
          ),
          const Text('١٠٠', style: TextStyle(fontSize: 11, color: Brand.mute)),
        ],
      ),
    ]);
  }

  /// The scrolling line along the bottom of the screen. It goes out on its
  /// own command, so the words change without sending the files again.
  /// The company's face on the screen: its name and its logo, with the picture
  /// of how they will look, and one button that puts them on the screen.
  Widget _brandCard(PresentationStore store) {
    final CompanyBrand brand = store.presentation.brand;
    final bool shipped = brand.usesShippedLogo;
    return _card(<Widget>[
      const Text(
        'اسم الشركة واللوجو',
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: Brand.navy,
        ),
      ),
      const SizedBox(height: 8),
      // The same picture the screen will show, following the name as it is
      // typed, with the field right under it.
      BrandNameBlock(
        brand: brand,
        hideHeader: store.presentation.hideHeader,
        onChanged: (String v) => brand.name = v,
        onSave: store.save,
      ),
      const SizedBox(height: 6),
      Row(
        children: <Widget>[
          const Expanded(
            child: Text(
              'اخفاء الشريط العلوي',
              style: TextStyle(fontSize: 13, color: Brand.textSecondary),
            ),
          ),
          Switch(
            value: store.presentation.hideHeader,
            onChanged: (bool v) async {
              setState(() => store.presentation.hideHeader = v);
              await store.save();
              // The screen has its own switch for this, so the picture on the
              // wall changes now and not when the whole show is sent again.
              final bool ok =
                  await (_tv?.setHeaderVisible(!v) ??
                      Future<bool>.value(false));
              if (!mounted) return;
              if (!ok) {
                _toast(
                  'الإخفاء مش اتبعت للشاشة. السبب مكتوب تحت زرار الإرسال.',
                );
              }
              setState(() {});
            },
          ),
        ],
      ),
      const SizedBox(height: 8),
      Row(
        children: <Widget>[
          const Expanded(
            child: Text(
              'كتم صوت الفيديو',
              style: TextStyle(fontSize: 13, color: Brand.textSecondary),
            ),
          ),
          Switch(
            value: store.presentation.muteVideo,
            onChanged: (bool v) async {
              setState(() => store.presentation.muteVideo = v);
              await store.save();
              if (!mounted) return;
              _toast(
                v
                    ? 'الفيديو هيشتغل على الشاشة من غير صوت. ابعت العرض عشان يتطبق.'
                    : 'صوت الفيديو هيرجع على الشاشة. ابعت العرض عشان يتطبق.',
              );
            },
          ),
        ],
      ),
      const Padding(
        padding: EdgeInsets.symmetric(horizontal: 4),
        child: Text(
          'الإعداد بيتحفظ وبيتبعت مع كل إرسال، وبيفضل بعد ما الشاشة تتقفل وتفتح.',
          style: TextStyle(fontSize: 12, color: Brand.textSecondary),
        ),
      ),
      const SizedBox(height: 8),
      Row(
        children: <Widget>[
          OutlinedButton.icon(
            onPressed: () => _pickLogo(store),
            icon: const Icon(Icons.image_outlined, size: 18),
            label: const Text('اختار صورة اللوجو'),
          ),
          const SizedBox(width: 8),
          if (!shipped)
            TextButton(
              onPressed: () async {
                setState(() => brand.logoPath = '');
                await store.save();
              },
              child: const Text('رجّع لوجو البرنامج'),
            ),
        ],
      ),
      const SizedBox(height: 2),
      Text(
        shipped
            ? 'اللوجو الحالي هو لوجو البرنامج. اختار صورة لو عايز تغيّره.'
            : 'اللوجو: ${brand.logoFileName}',
        style: const TextStyle(fontSize: 11, color: Brand.textSecondary),
      ),
      const SizedBox(height: 10),
      FilledButton.icon(
        onPressed: () => _applyBrand(store),
        style: FilledButton.styleFrom(backgroundColor: Brand.navy),
        icon: const Icon(Icons.check_circle_outline, size: 18),
        label: const Text('طبّق على الشاشة'),
      ),
    ]);
  }

  /// Picks the picture the company signs with, from the machine's own files.
  Future<void> _pickLogo(PresentationStore store) async {
    final List<PlatformFile> picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: imageExtensions,
    );
    if (picked.isEmpty) return;
    final PlatformFile file = picked.first;
    final String? path = file.path;
    if (path == null) {
      _toast(
        'البرنامج مش قادر يوصل للصورة اللي اخترتها. انقلها لمجلد على الجهاز '
        'أو على الفلاشة، وبعدها اختارها تاني.',
      );
      return;
    }
    final String kept = await _keepCopy(path, file.name);
    setState(() => store.presentation.brand.logoPath = kept);
    await store.save();
  }

  /// Sends the show again with the name and the logo on it.
  Future<void> _applyBrand(PresentationStore store) async {
    final TvController? tv = _tv;
    if (tv == null) return;
    final CompanyBrand brand = store.presentation.brand;
    setState(() => _sending = true);
    final bool done = await tv.applyBrand(
      brand,
      readLogo: brand.usesShippedLogo
          ? null
          : () => File(brand.logoPath).readAsBytes(),
    );
    if (!mounted) return;
    setState(() => _sending = false);
    _toast(
      done
          ? 'اسم الشركة واللوجو اتبعتوا للشاشة'
          : 'اللوجو مش اتبعت. السبب مكتوب تحت زرار الإرسال.',
    );
    setState(() {});
  }

  Widget _tickerCard(PresentationStore store) => TickerCard(
    ticker: store.presentation.ticker,
    onChanged: store.save,
    onProblem: () => _tv?.problem,
    onSend: (Ticker t) async {
      final bool ok =
          await (_tv?.setTicker(
                enabled: t.enabled,
                text: t.text.trim(),
                speed: t.speed,
                direction: t.direction,
                noBackground: t.noBackground,
                background: t.background,
                textColor: t.textColor,
                fontFamily: t.fontFamily,
                bold: t.bold,
                fontSize: t.fontSize,
                x: t.x,
                y: t.y,
                width: t.width,
              ) ??
              Future<bool>.value(false));
      if (mounted) setState(() {});
      return ok;
    },
  );

  /// The hours the screen turns itself on and off. They travel with the show,
  /// because the screen has to keep them after a power cut.
  Widget _powerCard(PresentationStore store) {
    final Power power = store.presentation.power;
    return _card(<Widget>[
      Row(
        children: <Widget>[
          const Expanded(
            child: Text(
              'إطفاء وتشغيل بمواعيد',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: Brand.navy,
              ),
            ),
          ),
          Switch(
            value: power.enabled,
            onChanged: (bool v) {
              setState(() => power.enabled = v);
              store.save();
            },
          ),
        ],
      ),
      if (power.enabled) ...<Widget>[
        const SizedBox(height: 6),
        Row(
          children: <Widget>[
            Expanded(
              child: ModelField(
                value: power.onTime,
                labelText: 'تشغيل',
                onChanged: (String v) => power.onTime = v.trim(),
                onSave: store.save,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ModelField(
                value: power.offTime,
                labelText: 'إطفاء',
                onChanged: (String v) => power.offTime = v.trim(),
                onSave: store.save,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          power.valid
              ? 'الشاشة هتشتغل ${power.onTime} وتطفي ${power.offTime} كل يوم، وده بيفضل محفوظ عندها بعد الكهرباء.'
              : 'الوقت مش مقبول. اكتبه زي 08:30 و23:00، وخلي الإطفاء بعد التشغيل.',
          style: TextStyle(
            fontSize: 12,
            color: power.valid ? Brand.textSecondary : Brand.danger,
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () async {
            if (!power.valid) {
              _toast('الوقت مش مقبول. اكتبه زي 08:30 و23:00.');
              return;
            }
            await store.save();
            if (!mounted) return;
            setState(() {});
            _toast('المواعيد اتحفظت، وهتتبعت مع العرض في الإرسال الجاي.');
          },
          child: const Text('حفظ المواعيد'),
        ),
      ],
    ]);
  }

  /// What the screen actually has: the show it saved (so it plays after a
  /// power cut too) and the files on its stick. Read from the screen, not from
  /// what this program last sent.
  Widget _onScreenCard() {
    final TvMediaList? media = _tv?.media;
    final Map<String, dynamic>? saved = _tv?.savedShow;
    return _card(<Widget>[
      Row(
        children: <Widget>[
          const Expanded(
            child: Text(
              'اللي على الشاشة',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: Brand.navy,
              ),
            ),
          ),
          TextButton(
            onPressed: () async {
              await _tv?.refreshStatus();
              if (mounted) setState(() {});
            },
            child: const Text('اقرأ من الشاشة'),
          ),
        ],
      ),
      if (media == null && saved == null)
        const Text(
          'لسه مقريتش من الشاشة. اضغط «اقرأ من الشاشة» تشوف العرض المحفوظ '
          'والملفات اللي عليها.',
          style: TextStyle(fontSize: 12, color: Brand.textSecondary),
        )
      else ...<Widget>[
        Text(
          saved == null
              ? 'مفيش عرض محفوظ على الشاشة.'
              : 'العرض المحفوظ: ${saved['images'] is List ? (saved['images'] as List).length : 0} صورة و'
                    '${saved['videos'] is List ? (saved['videos'] as List).length : 0} فيديو'
                    '${(saved['sentBy'] as String?)?.isNotEmpty == true ? '، بعته ${saved['sentBy']}' : ''}'
                    ' (${saved['mode'] ?? ''}).',
          style: const TextStyle(fontSize: 12, color: Brand.textSecondary),
        ),
        if (media != null) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            '${media.files.length} ملف. ${media.line}',
            style: const TextStyle(fontSize: 12, color: Brand.textSecondary),
          ),
          for (final String f in media.files.take(6))
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '• $f',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Brand.mute),
              ),
            ),
        ],
      ],
    ]);
  }

  /// The live mirror: this machine's screen, with its sound, in the video
  /// part of the reception screen. Office network only, small delay.
  Widget _liveCard() {
    final bool running = _live?.running ?? false;
    return _card(<Widget>[
      const Text(
        'البث الحي',
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: Brand.navy,
        ),
      ),
      const SizedBox(height: 6),
      Text(
        running
            ? 'الشاشة بتعرض شاشتك دلوقتي. البث بيقف لوحده لو الاتصال قطع.'
            : 'يبعت شاشتك أو النافذة اللي تختارها بالصوت، وتظهر في جزء الفيديو '
                  'على شاشة الريسبشن. الشبكة الداخلية بس.',
        style: const TextStyle(fontSize: 13, color: Brand.textSecondary),
      ),
      const SizedBox(height: 10),
      if (running)
        FilledButton.icon(
          onPressed: _liveBusy ? null : _stopLive,
          style: FilledButton.styleFrom(backgroundColor: Brand.danger),
          icon: const Icon(Icons.stop_circle_outlined, size: 18),
          label: const Text('وقف البث'),
        )
      else
        FilledButton.icon(
          onPressed: (_liveBusy || !(_tv?.isPaired ?? false))
              ? null
              : _startLive,
          style: FilledButton.styleFrom(backgroundColor: Brand.navy),
          icon: const Icon(Icons.podcasts, size: 18),
          label: Text(_liveBusy ? 'بيبدأ…' : 'ابث الشاشة'),
        ),
    ]);
  }

  Future<void> _startLive() async {
    final TvController? tv = _tv;
    if (tv == null) return;
    setState(() => _liveBusy = true);
    final LiveCapture capture = LiveCapture();
    try {
      final Map<String, dynamic> offer = await capture.start();
      final Map<String, dynamic>? answer = await tv.startLive(
        sessionId: capture.sessionId ?? 'live',
        title: 'شاشة ${_settings?.name ?? ''}',
        offer: offer,
      );
      if (answer == null) {
        await capture.stop();
        if (!mounted) return;
        setState(() => _liveBusy = false);
        _toast('الشاشة ما ردتش على البث. السبب مكتوب في كارت الشاشة.');
        return;
      }
      await capture.accept(answer);
      if (!mounted) return;
      setState(() {
        _live = capture;
        _liveBusy = false;
      });
      _toast('البث بدأ، وشاشتك ظاهرة عند الريسبشن');
    } catch (e) {
      await capture.stop();
      // The system's own words, in the line and in the log: a guess about a
      // permission Windows does not have sends the office looking in a place
      // that does not exist.
      StartupLog.write('live: $e');
      if (!mounted) return;
      setState(() => _liveBusy = false);
      _toast(liveFailureLine(e));
    }
  }

  Future<void> _stopLive() async {
    setState(() => _liveBusy = true);
    await _tv?.stopLive();
    await _live?.stop();
    if (!mounted) return;
    setState(() {
      _live = null;
      _liveBusy = false;
    });
    _toast('البث وقف');
  }

  Widget _card(List<Widget> children) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: Brand.hair),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );

  Widget _mediaRow(
    PresentationStore store,
    Playlist list,
    MediaItem item,
    int index,
  ) {
    final bool image = item.kind == MediaKind.image;
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Brand.background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: <Widget>[
          GestureDetector(
            onTap: () => _preview(item),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: image
                  ? Image.file(
                      File(item.path),
                      width: 56,
                      height: 44,
                      fit: BoxFit.cover,
                      errorBuilder: (BuildContext c, Object e, StackTrace? s) =>
                          const SizedBox(
                            width: 56,
                            height: 44,
                            child: Icon(Icons.broken_image_outlined, size: 20),
                          ),
                    )
                  : const SizedBox(
                      width: 56,
                      height: 44,
                      child: Icon(Icons.movie_outlined, size: 22),
                    ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Brand.navy,
                  ),
                ),
                if (image)
                  Row(
                    children: <Widget>[
                      IconButton(
                        onPressed: () {
                          setState(
                            () => item.seconds = item.seconds > 2
                                ? item.seconds - 1
                                : 2,
                          );
                          store.save();
                        },
                        icon: const Icon(Icons.remove_circle_outline, size: 18),
                      ),
                      Text(
                        '${item.seconds} ثانية',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Brand.textSecondary,
                        ),
                      ),
                      IconButton(
                        onPressed: () {
                          setState(
                            () => item.seconds = item.seconds < 600
                                ? item.seconds + 1
                                : 600,
                          );
                          store.save();
                        },
                        icon: const Icon(Icons.add_circle_outline, size: 18),
                      ),
                    ],
                  )
                else
                  const Text(
                    'فيديو — بيلعب لآخره',
                    style: TextStyle(fontSize: 12, color: Brand.textSecondary),
                  ),
              ],
            ),
          ),
          Column(
            children: <Widget>[
              ReorderableDragStartListener(
                index: index,
                child: const Icon(Icons.drag_handle, size: 20),
              ),
              IconButton(
                onPressed: () {
                  // Out of the show and out of every part that held it, or the
                  // screen keeps showing the picture that was removed.
                  setState(() => list.removeItem(item));
                  store.save();
                },
                icon: const Icon(Icons.delete_outline, size: 18),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _preview(MediaItem item) async {
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(item.name),
        content: item.kind == MediaKind.image
            ? Image.file(File(item.path))
            : const Text(
                'الفيديو بيلعب على الشاشة نفسها. المعاينة هنا للصور.',
                style: TextStyle(fontSize: 13),
              ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('رجوع'),
          ),
        ],
      ),
    );
  }

  /// Splits the files the person already added into parts: one for the
  /// pictures and one for the videos, which is what the screen would have done
  /// by itself, only now each part can be changed on its own.
  void _splitIntoSlots(PresentationStore store) {
    final Playlist list = store.presentation.playlist;
    final List<MediaItem> images = list.items
        .where((MediaItem i) => i.kind == MediaKind.image)
        .toList();
    final List<MediaItem> videos = list.items
        .where((MediaItem i) => i.kind == MediaKind.video)
        .toList();
    setState(() {
      list.singleImage = false;
      list.slots.clear();
      if (images.isNotEmpty) {
        list.slots.add(
          PlaylistSlot(
            id: list.nextSlotId(),
            files: <String>[for (final MediaItem i in images) i.path],
          ),
        );
      }
      if (videos.isNotEmpty) {
        list.slots.add(
          PlaylistSlot(
            id: list.nextSlotId(),
            kind: SlotKind.video,
            files: <String>[for (final MediaItem i in videos) i.path],
          ),
        );
      }
      list.layout = list.slots.length > 1
          ? PlaylistLayout.pair
          : PlaylistLayout.single;
    });
    store.save();
  }

  /// One picture on the whole screen: one part with one file. This is the
  /// shape the office uses most, and it must not grow into the other pictures.
  void _oneImage(PresentationStore store) {
    final Playlist list = store.presentation.playlist;
    final List<MediaItem> images = list.items
        .where((MediaItem i) => i.kind == MediaKind.image)
        .toList();
    if (images.isEmpty) {
      _toast('مفيش صور في العرض. ضيف صورة الأول.');
      return;
    }
    setState(() {
      list.layout = PlaylistLayout.single;
      list.singleImage = true;
      list.slots
        ..clear()
        ..add(PlaylistSlot(id: 'slot-1', files: <String>[images.first.path]));
    });
    store.save();
  }

  /// Opens the file picker and says why when the window does not open.
  ///
  /// A press that shows nothing at all is the worst answer: it looks like the
  /// program ignores him, and he has no way to tell what went wrong.
  Future<List<PlatformFile>?> _pickMedia(List<String> allowed) async {
    try {
      return await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: allowed,
      );
    } catch (e) {
      _toast('نافذة اختيار الملفات مش اتفتحت ($e). جرّب تاني.');
      return null;
    }
  }

  /// Adds files to one part only. The files join the show's list as well,
  /// because the program uploads everything it is asked to show.
  Future<void> _addMediaToSlot(
    PresentationStore store,
    PlaylistSlot slot,
  ) async {
    final List<PlatformFile>? picked = await _pickMedia(
      slot.kind == SlotKind.video
          ? <String>[...videoExtensions]
          : <String>[...imageExtensions],
    );
    if (picked == null || picked.isEmpty) return;
    final Playlist list = store.presentation.playlist;
    final List<MediaItem> ready = <MediaItem>[];
    for (final PlatformFile f in picked) {
      final String? path = f.path;
      if (path == null) continue;
      final SlotKind? kind = slotKindOfFile(path);
      if (kind != slot.kind) continue;
      final MediaKind media = kind == SlotKind.video
          ? MediaKind.video
          : MediaKind.image;
      final String kept = media == MediaKind.image
          ? await _pictureForShow(path, f.name)
          : await _keepCopy(path, f.name);
      ready.add(
        MediaItem(
          name: _shownName(f.name, kept),
          path: kept,
          kind: media,
          aspect: media == MediaKind.image ? await _aspectOf(kept) : 0,
        ),
      );
    }
    int added = 0;
    setState(() {
      for (final MediaItem item in ready) {
        // The same picture added twice is one picture: the show keeps one
        // copy of it, and the part points at that copy.
        final int at = list.items.indexWhere(
          (MediaItem i) => i.name == item.name,
        );
        if (at < 0) {
          list.items.add(item);
          if (!slot.files.contains(item.path)) slot.files.add(item.path);
        } else if (!slot.files.contains(list.items[at].path)) {
          slot.files.add(list.items[at].path);
        }
        added++;
      }
    });
    await store.save();
    final int skipped = picked.length - added;
    if (skipped > 0) {
      _toast('اتضاف $added، و$skipped ملف مش من نوع الجزء ده فاتخلى عنه.');
    }
  }

  Future<void> _addMedia(PresentationStore store) async {
    final List<PlatformFile>? picked = await _pickMedia(<String>[
      ...imageExtensions,
      ...videoExtensions,
    ]);
    if (picked == null || picked.isEmpty) return;
    final Playlist list = store.presentation.playlist;
    final List<MediaItem> ready = <MediaItem>[];
    for (final PlatformFile f in picked) {
      final String? path = f.path;
      if (path == null) continue;
      final MediaKind? kind = kindOf(f.name);
      if (kind == null) continue;
      final String kept = kind == MediaKind.image
          ? await _pictureForShow(path, f.name)
          : await _keepCopy(path, f.name);
      ready.add(
        MediaItem(
          name: _shownName(f.name, kept),
          path: kept,
          kind: kind,
          aspect: kind == MediaKind.image ? await _aspectOf(kept) : 0,
        ),
      );
    }
    int unfiled = 0;
    setState(() {
      for (final MediaItem item in ready) {
        list.items.add(item);
        // A show made of parts keeps its own files in each part, so a new file
        // has to go into one of them or the screen never hears about it.
        if (list.usesSlots && list.attachToSlot(item) == null) unfiled++;
      }
    });
    await store.save();
    final int skipped = picked
        .where((PlatformFile f) => kindOf(f.name) == null)
        .length;
    if (skipped > 0) {
      _toast(
        'اتضاف ${picked.length - skipped}، و$skipped ملف مش صورة ولا فيديو فاتخلى عنه.',
      );
    }
    if (unfiled > 0) {
      _toast(
        '$unfiled ملف اتضاف للعرض بس مش داخل أي جزء، والأجزاء ستة بالكتير. '
        'شيل جزء أو ضيف الملف من جوه الجزء نفسه.',
      );
    }
  }

  /// A picture's own width over its height, or 0 when it could not be read.
  Future<double> _aspectOf(String path) async {
    final PictureSize? size = await imageSizeOfFile(path);
    if (size == null || size.height <= 0) return 0;
    return size.width / size.height;
  }


  /// The name the show calls the file, which follows the copy it keeps.
  static String _shownName(String picked, String kept) {
    if (!kept.toLowerCase().endsWith('.jpg')) return picked;
    final int dot = picked.lastIndexOf('.');
    if (dot < 0) return '$picked.jpg';
    final String ext = picked.substring(dot + 1).toLowerCase();
    if (PictureConvert.plain.contains(ext)) return picked;
    return '${picked.substring(0, dot)}.jpg';
  }

  /// The picture the show keeps for a file the person picked.
  ///
  /// An iPhone's HEIC picture becomes a JPEG copy, with the converter beside
  /// the manager on Windows and with the phone's own decoder on Android. The
  /// original stays where it is; when no copy can be made the original goes
  /// as it is and the reason is said once, instead of an empty box on the
  /// screen with nothing to explain it.
  Future<String> _pictureForShow(String path, String name) async {
    if (!PictureConvert.needsCopy(path)) return _keepCopy(path, name);
    final Directory dir = Directory(
      '${(await AppSettings.dataDir()).path}${Platform.pathSeparator}media',
    );
    try {
      await dir.create(recursive: true);
    } catch (_) {}
    final String out =
        '${dir.path}${Platform.pathSeparator}'
        '${DateTime.now().microsecondsSinceEpoch}.jpg';
    bool done = false;
    if (Platform.isAndroid) {
      done = await PictureConvert.phoneToJpeg(path, out);
    } else if (Platform.isWindows) {
      final VideoPrep? prep = await VideoPrep.locate();
      if (prep != null) {
        final ProcessResult r = await Process.run(prep.ffmpeg, <String>[
          '-hide_banner',
          '-nostdin',
          '-y',
          '-i',
          path,
          '-frames:v',
          '1',
          '-q:v',
          '2',
          out,
        ]);
        done = r.exitCode == 0 && await File(out).exists();
      }
    }
    if (done) return out;
    _toast(
      'الصورة $name اتبعتت زي ما هي، لأن البرنامج مش قادر يعمل منها نسخة '
      'JPG على الجهاز ده. لو ماظهرتش على الشاشة، افتحها وحفظها JPG '
      'وضيفها تاني.',
    );
    return _keepCopy(path, name);
  }

  /// A copy of a picked file inside the program's own folder.
  ///
  /// A phone hands the program a file in a folder the system is free to
  /// empty, so a show that points at the picked place loses its pictures
  /// after a while. The copy is what the show keeps and what goes to the
  /// screen. When the copy cannot be made the file stays where it is, so the
  /// show still works while it lasts.
  Future<String> _keepCopy(String path, String name) async {
    try {
      final Directory dir = Directory(
        '${(await AppSettings.dataDir()).path}${Platform.pathSeparator}media',
      );
      await dir.create(recursive: true);
      final String safe = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final String target =
          '${dir.path}${Platform.pathSeparator}'
          '${DateTime.now().microsecondsSinceEpoch}-$safe';
      final File source = File(path);
      if (await source.exists()) {
        await source.copy(target);
        return target;
      }
    } catch (_) {}
    return path;
  }

  Future<void> _addWindow(PresentationStore store) async {
    final TextEditingController from = TextEditingController(text: '09:00');
    final TextEditingController to = TextEditingController(text: '17:00');
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('موعد تشغيل'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              controller: from,
              decoration: const InputDecoration(labelText: 'من (ساعة:دقيقة)'),
            ),
            TextField(
              controller: to,
              decoration: const InputDecoration(labelText: 'لـ (ساعة:دقيقة)'),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('رجوع'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    final ShowWindow w = ShowWindow(
      start: from.text.trim(),
      end: to.text.trim(),
    );
    from.dispose();
    to.dispose();
    if (ok != true) return;
    if (!w.valid) {
      _toast(
        'الموعد مش مقبول. اكتب الوقت زي 09:00 و17:30، وخلي النهاية بعد البداية.',
      );
      return;
    }
    setState(() => store.presentation.windows.add(w));
    await store.save();
  }

  Future<void> _sendShow(PresentationStore store) async {
    // The fit travels on a part, so a show with no parts is given them here:
    // without them the screen gets the old template, which has no fit and cuts
    // a portrait photo to fill the pane.
    store.presentation.playlist.ensureParts();
    if (mounted) setState(() {});
    await store.save();
    final TvController? tv = _tv;
    if (tv == null) {
      // Silence here would read as a send that worked.
      _toast('البرنامج لسه بيفتح. استنى لحظة واضغط «إرسال للشاشة» تاني.');
      return;
    }
    setState(() => _sending = true);
    // The screen refuses a revision it has already passed, so every send
    // carries a number newer than the last one this program used on that
    // screen, kept in the settings so a restart does not go back to one.
    final TvScreen? target = tv.screen;
    final String screenKey = (target?.id.isNotEmpty ?? false)
        ? target!.id
        : '${target?.ip}:${target?.port}';
    int usedRevision = (_settings?.screenRevisions[screenKey] ?? 0) + 1;
    final VideoPrep? prep = await VideoPrep.locate();
    final bool done = await tv.sendShow(
      store.presentation.playlist,
      (MediaItem item) => File(item.path).readAsBytes(),
      revision: usedRevision,
      onRevisionUsed: (int used) {
        // Kept the moment the screen took the show, not at the end of the
        // send: a send that stops later still moved the screen forward, and
        // the next one has to carry a newer number than that.
        usedRevision = used;
        _settings?.screenRevisions[screenKey] = used;
        unawaited(_settings?.save() ?? Future<void>.value());
      },
      windows: store.presentation.windows,
      ticker: store.presentation.ticker,
      power: store.presentation.power,
      brand: store.presentation.brand,
      readLogo: store.presentation.brand.usesShippedLogo
          ? null
          : () => File(store.presentation.brand.logoPath).readAsBytes(),
      hideHeader: store.presentation.hideHeader,
      muteVideo: store.presentation.muteVideo,
      videoPrep: prep,
      converterMissingIn: Platform.isWindows
          ? VideoPrep.expectedFolder()
          : null,
    );
    if (!mounted) return;
    setState(() => _sending = false);
    if (!done) {
      // The log is what someone reads when the words on the screen are not
      // enough, so the reason goes there as well.
      StartupLog.write('show not sent: ${tv.problem ?? 'unknown reason'}');
      // The reason is at the top of the page: take the person to it instead of
      // saying where it is.
      if (_showScroll.hasClients) {
        await _showScroll.animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
      _toast('العرض مش اتبعت. السبب فوق.');
      return;
    }
    _settings?.screenRevisions[screenKey] = usedRevision;
    await _settings?.save();
    final String at = DateTime.now()
        .toIso8601String()
        .substring(0, 16)
        .replaceFirst('T', ' ');
    store.presentation.record(
      SendEntry(
        at: at,
        screen: tv.screen?.name ?? '',
        count: store.presentation.playlist.items.length,
        layout: layoutId(store.presentation.playlist.shape),
      ),
    );
    await store.save();
    if (!mounted) return;
    setState(() {});
    final String? summary = tv.sendSummary;
    if (summary != null) StartupLog.write('show sent. $summary');
    // A send that worked can still carry something the office should read: a
    // video that went as it is, or the screen's own warning about one.
    final List<String> warnings = tv.warnings;
    if (warnings.isNotEmpty) StartupLog.write('show sent with: ${warnings.join(' | ')}');
    _toast(
      <String>[
        summary == null ? 'العرض اتبعت للشاشة' : 'العرض اتبعت للشاشة. $summary',
        ...warnings,
      ].join(' '),
    );
  }

  Widget _myName(ManagerClient client) {
    final AppSettings? s = _settings;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        const Text(
          'اسمك عند السكرتاريا',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: Brand.navy,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'الاسم ده هو اللي بيظهر على شاشة السكرتاريا وفي قايمة الأجهزة.',
          style: TextStyle(fontSize: 13, color: Brand.textSecondary),
        ),
        const SizedBox(height: 14),
        ModelField(
          value: s?.name ?? client.name,
          hintText: 'اسمك',
          onChanged: (String v) => s?.name = v,
          onSave: () {
            if (s == null) return;
            s
              ..named = s.name.trim().isNotEmpty
              ..save();
          },
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () {
            final String name = (s?.name ?? '').trim();
            if (name.isEmpty) return;
            client.setName(name);
            if (s != null) {
              s
                ..name = name
                ..named = true;
              s.save();
            }
            _toast('الاسم اتغير');
          },
          style: FilledButton.styleFrom(backgroundColor: Brand.navy),
          child: const Text('حفظ'),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- files

  /// Sends the files the person picked, one after another.
  ///
  /// Every file goes on its own: one that fails is named with its reason and
  /// the rest carry on, and the order is the order they were picked in.
  Future<void> _attachTo(ManagerClient client, String toId) async {
    if (!client.online) {
      _toast('الاتصال بالسكرتارية مقطوع. رجّع الشبكة وبعدها ابعت الملف.');
      return;
    }
    final List<PlatformFile> files = await _pickFiles();
    if (files.isEmpty) return;
    await _sendFiles(
      files,
      (Map<String, dynamic> up) => client.sendTo(
        toId,
        text: '',
        fileId: up['id'] as String?,
        fileName: up['name'] as String?,
        fileMime: up['mime'] as String?,
        fileSize: (up['size'] as num?)?.toInt(),
      ),
      client,
    );
  }

  Future<void> _attachAnnouncement(ManagerClient client) async {
    if (!client.online) {
      _toast('الاتصال بالسكرتارية مقطوع. رجّع الشبكة وبعدها ابعت الملف.');
      return;
    }
    final List<PlatformFile> files = await _pickFiles();
    if (files.isEmpty) return;
    await _sendFiles(
      files,
      (Map<String, dynamic> up) => client.announce(
        text: '',
        fileId: up['id'] as String?,
        fileName: up['name'] as String?,
        fileMime: up['mime'] as String?,
        fileSize: (up['size'] as num?)?.toInt(),
      ),
      client,
    );
  }

  /// Uploads each picked file and hands it to [deliver], saying where the
  /// send has got to and which files did not go.
  Future<void> _sendFiles(
    List<PlatformFile> files,
    Future<void> Function(Map<String, dynamic> uploaded) deliver,
    ManagerClient client,
  ) async {
    int sent = 0;
    final List<String> failed = <String>[];
    for (int i = 0; i < files.length; i++) {
      final PlatformFile file = files[i];
      if (files.length > 1) {
        _toast('بيتبعت ${i + 1} من ${files.length}: ${file.name}');
      }
      final String? path = file.path;
      if (path == null) {
        failed.add(
          '${file.name}: البرنامج مش قادر يوصله من مكانه، انقله لمجلد على '
          'الجهاز وبعدها اختاره تاني',
        );
        continue;
      }
      final Map<String, dynamic>? uploaded = await client.uploadFile(
        path: path,
        name: file.name,
        mime: mimeForName(file.name),
      );
      if (uploaded == null) {
        failed.add('${file.name}: ${client.lastFileError ?? 'مش اتبعت'}');
        continue;
      }
      await deliver(uploaded);
      sent++;
    }
    if (failed.isEmpty) {
      _toast(
        files.length == 1 ? 'الملف اتبعت' : 'اتبعتوا ${files.length} ملف',
      );
      return;
    }
    _toast(
      'اتبعت $sent، وفشل ${failed.length}: ${failed.join(' — ')}',
    );
  }

  /// The files from the system dialog, in the order they were picked.
  ///
  /// A dialog that cannot open is said out loud: a paperclip that does
  /// nothing at all is what makes a program look broken.
  Future<List<PlatformFile>> _pickFiles() async {
    try {
      return await FilePicker.pickFiles();
    } catch (e) {
      _toast('نافذة اختيار الملفات مش اتفتحت ($e). جرّب تاني.');
      return <PlatformFile>[];
    }
  }

  Future<void> _download(ManagerClient client, ChatMessage m) async {
    final String? id = m.fileId;
    if (id == null) return;
    final Directory dir = await AppSettings.dataDir();
    final String target = '${dir.path}${Platform.pathSeparator}downloads';
    final String? saved = await client.downloadFile(
      fileId: id,
      name: m.fileName ?? 'ملف',
      directory: target,
    );
    if (!mounted) return;
    _toast(
      saved == null
          ? 'الملف مش اتنزل. جرب تاني، ولو المشكلة فضلت اتأكد إن الاتصال شغال.'
          : 'الملف اتحفظ في: $saved',
    );
  }
}
