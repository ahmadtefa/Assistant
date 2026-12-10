import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/file_mime.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../tv/tv_client.dart';
import '../tv/tv_controller.dart';
import '../tv/tv_screen.dart';
import '../core/server.dart';
import '../core/brand_migration.dart';
import '../core/store.dart';
import '../core/backup.dart';
import 'alert_service.dart';
import 'backup_page.dart';
import 'permissions.dart';
import 'sounds.dart';
import 'settings.dart';
import 'theme.dart';
import 'views.dart';
import 'widgets.dart';

/// The secretary program: it is the one that listens on the office network,
/// and it holds the conversations, the bell calls, the tasks, the visitors and
/// the appointments.
class SecretaryApp extends StatefulWidget {
  /// When set, the program uses this screen controller instead of searching
  /// the network. Used by the screenshot test.
  final TvController? tvController;

  const SecretaryApp({super.key, this.tvController});

  @override
  State<SecretaryApp> createState() => _SecretaryAppState();
}

class _SecretaryAppState extends State<SecretaryApp>
    with WidgetsBindingObserver {
  Store? _store;
  AssistantServer? _server;
  bool _ready = false;
  String? _error;
  int _tab = 0;
  int _visitorsSegment = 0;
  String? _selectedDevice;
  String? _shownCallId;
  final TextEditingController _composer = TextEditingController();
  final ValueNotifier<int> _tick = ValueNotifier<int>(0);
  AppSettings? _settings;
  Directory? _dataDir;
  String? _corruptPath;
  Timer? _backupTimer;
  DevicePermissions? _perm;
  bool _showPermissions = false;
  Timer? _permTimer;
  Timer? _callTimer;
  Timer? _pairRetry;
  TvController? _tv;
  String? _tvAlertId;

  static const List<String> _phrases = <String>[
    'حاضر',
    'جاي',
    'دقيقة',
    'تمام',
    'الملف جاهز',
  ];

  static const List<SideEntry> _side = <SideEntry>[
    SideEntry('الرسائل', Icons.chat_bubble_outline),
    SideEntry('الإعلانات', Icons.campaign_outlined),
    SideEntry('المهام', Icons.checklist_outlined),
    SideEntry('الزوار', Icons.people_outline),
    SideEntry('السجل', Icons.history),
    SideEntry('المديرون', Icons.admin_panel_settings_outlined),
    SideEntry('الإعدادات', Icons.settings_outlined),
  ];

  @override
  void initState() {
    super.initState();
    _boot();
  }

  @override
  void dispose() {
    _backupTimer?.cancel();
    _permTimer?.cancel();
    _callTimer?.cancel();
    _pairRetry?.cancel();
    _server?.attachScreen(null);
    _tv?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _composer.dispose();
    _tick.dispose();
    _server?.stop();
    super.dispose();
  }

  Future<void> _boot() async {
    try {
      await AlertService.init();
      unawaited(AlertService.warmUp());
      await AlertService.setWindowTitle('سكرتاريا كيان');
      final Directory base = await AppSettings.dataDir();
      final Directory data = Directory(
        '${base.path}${Platform.pathSeparator}secretary',
      );
      final Store store = await Store.open(data);
      final AppSettings settings = await AppSettings.load();
      _settings = settings;
      _dataDir = data;
      if (store.corruptCopy != null) {
        // Stop and ask: an empty office that looks normal is worse than a
        // question.
        if (!mounted) return;
        setState(() {
          _store = store;
          _corruptPath = store.corruptCopy;
          _error = null;
        });
        return;
      }
      // A build that carried the wrong brand name left it in the office's own
      // file: the name is put back once, here.
      if (repairOfficeName(settings: settings, state: store.state)) {
        await settings.save();
        await store.save();
      }
      final AssistantServer server = AssistantServer(
        store,
        selfId: settings.deviceId,
        selfName: store.state.secretaryName,
      );
      server.onEvent = _onEvent;
      await server.start();
      if (!mounted) return;
      setState(() {
        _store = store;
        _server = server;
        _ready = true;
        _error = server.lastError;
      });
      if (Platform.isAndroid) {
        final DevicePermissions p = await PermissionsBridge.status();
        if (!mounted) return;
        setState(() {
          _perm = p;
          _showPermissions = !settings.permissionsSeen;
        });
        _watchPermissions();
      }
      final TvController tv =
          widget.tvController ??
          TvController(clientName: settings.name, role: 'secretary');
      tv.addListener(_onTvChange);
      if (widget.tvController == null) unawaited(tv.start());
      _tv = tv;
      // The office server rings the reception screen for every manager's bell,
      // so it has to hold the screen this program is paired with. Without this
      // a call reached the secretary and never the TV.
      server.attachScreen(tv);
      if (widget.tvController == null &&
          settings.tvToken != null &&
          settings.tvScreenId != null) {
        // The screen is found by its saved address when discovery does not
        // hear it, and tried again every few seconds until it answers.
        void useStoredToken() {
          if (tv.isPaired) {
            _pairRetry?.cancel();
            _pairRetry = null;
            return;
          }
          for (final TvScreen x in tv.screens) {
            if (x.id == settings.tvScreenId) {
              unawaited(tv.pair(x, '', token: settings.tvToken));
              return;
            }
          }
          unawaited(
            tv.restorePairing(
              savedId: settings.tvScreenId!,
              token: settings.tvToken!,
            ),
          );
        }

        _pairRetry?.cancel();
        _pairRetry = Timer.periodic(
          const Duration(seconds: 10),
          (Timer _) => useStoredToken(),
        );
        tv.addListener(useStoredToken);
        useStoredToken();
      }
      _scheduleDailyBackup();
      _checkCall();
      // A call nobody answers stops ringing after a while and becomes a missed
      // call, so the red screen has to clear itself.
      _callTimer = Timer.periodic(
        const Duration(seconds: 15),
        (_) => _checkCall(),
      );
      if (!settings.named) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _askFirstName(settings),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    }
  }

  /// One backup a day at 3 in the morning, and the seven newest are kept.
  /// The timer is set for the next 3 am, so a program left running for days
  /// still backs up every night.
  void _scheduleDailyBackup() {
    final DateTime now = DateTime.now();
    DateTime next = DateTime(now.year, now.month, now.day, 3);
    if (!next.isAfter(now)) next = next.add(const Duration(days: 1));
    _backupTimer?.cancel();
    _backupTimer = Timer(next.difference(now), () async {
      await _runDailyBackup();
      if (mounted) _scheduleDailyBackup();
    });
  }

  Future<void> _runDailyBackup() async {
    final Directory? data = _dataDir;
    final AppSettings? settings = _settings;
    if (data == null || settings == null) return;
    try {
      final Directory folder = await BackupService.folder(
        data,
        chosen: settings.backupFolder,
      );
      await BackupService.make(data, folder);
    } catch (_) {
      // A missing flash drive or a locked folder must not stop the office;
      // the next night tries again and the button stays available.
    }
  }

  /// After a restore the program reads what is on disk again.
  Future<void> _reloadAfterRestore() async {
    await _server?.stop();
    if (!mounted) return;
    setState(() {
      _server = null;
      _store = null;
      _ready = false;
      _error = null;
    });
    await _boot();
  }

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

  /// The permission screen is shown once, but the warning bar stays until the
  /// phone really allows notifications.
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

  /// The first time the program opens it asks what this secretariat is
  /// called, because managers see that name in their list.
  Future<void> _askFirstName(AppSettings settings) async {
    if (!mounted) return;
    final TextEditingController c = TextEditingController(
      text: 'سكرتاريا كيان',
    );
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
              'الاسم ده هو اللي المديرين هيشوفوه في قايمة الأجهزة عندهم.',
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
              _server!.setSecretaryName(name.isEmpty ? 'سكرتاريا كيان' : name);
              settings
                ..name = name.isEmpty ? 'سكرتاريا كيان' : name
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

  /// The messages that already made a sound, so a delivery or read update
  /// of the same message stays quiet.
  final Set<String> _rangFor = <String>{};

  void _onEvent(String event, Map<String, dynamic> data) {
    if (!mounted) return;
    _checkCall();
    if (event == 'message.new' && data['message'] is Map) {
      final ChatMessage m = ChatMessage.fromJson(
        Map<String, dynamic>.from(data['message'] as Map),
      );
      final String? open = _selectedDevice;
      final String? openConversation = open == null
          ? null
          : conversationIdFor(_selfId(), open);
      final bool forThisDevice = MessageSound.shouldRingFor(
        m,
        selfId: _selfId(),
        openConversationId: openConversation,
      );
      // One sound per message: the same message comes back when the other
      // side confirms it was delivered and when it is read.
      if (forThisDevice && _rangFor.add(m.id)) {
        if (_rangFor.length > 300) _rangFor.clear();
        MessageSound.play();
      }
    }
    setState(() {});
    _tick.value++;
  }

  String _selfId() => _server?.selfId ?? '';

  /// The reception screen's bell rings here too, with the same alert, so the
  /// secretary hears it on the computer or the phone as well.
  void _onTvChange() {
    final TvController? tv = _tv;
    if (tv == null) return;
    final bool ringing = tv.callState == TvCallState.ringing;
    final String? callId = tv.call?.id;
    if (ringing && callId != null && _tvAlertId != callId) {
      _tvAlertId = callId;
      AlertService.callAlert(
        managerName: tv.call?.from ?? 'المدير',
        callId: 'tv-$callId',
      );
    } else if (!ringing && _tvAlertId != null) {
      final String shown = _tvAlertId!;
      _tvAlertId = null;
      AlertService.cancelAlert('tv-$shown');
    }
    if (mounted) setState(() {});
  }

  void _checkCall() {
    final ServerState? state = _store?.state;
    if (state == null) return;
    final CallRequest? open = state.openCall;
    if (open == null) {
      final String? shown = _shownCallId;
      if (shown != null) {
        _shownCallId = null;
        AlertService.cancelAlert(shown);
      }
      return;
    }
    if (_shownCallId != open.id) {
      _shownCallId = open.id;
      AlertService.callAlert(managerName: open.managerName, callId: open.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_corruptPath != null) {
      return RecoveryScreen(
        dataDir: _dataDir!,
        brokenPath: _corruptPath!,
        settings: _settings!,
        onDone: () async {
          setState(() => _corruptPath = null);
          await _reloadAfterRestore();
        },
      );
    }
    if (!_ready) {
      return Scaffold(
        body: Center(
          child: _error == null
              ? const CircularProgressIndicator()
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'البرنامج مش قادر يبدأ. السبب: $_error. المطلوب قفل '
                    'البرنامج وفتحه تاني، ولو الرسالة ظهرت تاني، تبليغ المهندس '
                    'بيها زي ما هي.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 16),
                  ),
                ),
        ),
      );
    }
    if (_showPermissions) {
      return PermissionsScreen(onDone: _finishPermissions);
    }
    final AssistantServer server = _server!;
    final ServerState state = server.state;
    final CallRequest? open = state.openCall;
    final String selfId = server.selfId;
    final List<Device> others = state.othersOf(selfId);

    return Scaffold(
      appBar: AppBar(
        title: const Text('سكرتاريا كيان'),
        actions: <Widget>[
          if (server.connectedDevices > 0)
            HeaderPill(
              text: 'متصل ${fmtDeviceCount(server.connectedDevices)}',
              color: Brand.green,
              bg: Brand.greenSoft,
            )
          else
            HeaderPill(
              text: 'الاتصال مقطوع',
              color: Brand.danger,
              bg: Brand.dangerSoft,
            ),
          const SizedBox(width: 12),
        ],
      ),
      body: Stack(
        children: <Widget>[
          Column(
            children: <Widget>[
              if (_perm != null && !_perm!.notifications)
                PermissionsWarning(
                  onOpen: () => setState(() => _showPermissions = true),
                ),
              TopStrip(
                online: server.connectedDevices > 0,
                deviceCount: server.connectedDevices,
                status: state.status,
                onStatus: (SecretaryStatus s) => server.setSecretaryStatus(s),
              ),
              const Divider(height: 1),
              Expanded(
                child: Row(
                  children: <Widget>[
                    SideBar(
                      items: _side,
                      index: _tab,
                      onTap: (int i) => setState(() => _tab = i),
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(child: _body(state, selfId, others)),
                  ],
                ),
              ),
            ],
          ),
          if (open != null)
            Positioned.fill(
              child: CallOverlay(
                name: open.managerName,
                onComing: () async {
                  await server.ackCall(open.id, CallAck.coming);
                  _checkCall();
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _body(ServerState state, String selfId, List<Device> others) {
    switch (_tab) {
      case 1:
        return _announcements(state, selfId);
      case 2:
        return _tasks(state);
      case 3:
        return _visitors(state);
      case 4:
        return _log(state);
      case 5:
        return _devices(state, selfId);
      case 6:
        return BackupPage(
          dataDir: _dataDir!,
          settings: _settings!,
          onRestored: _reloadAfterRestore,
        );
      default:
        return _messages(state, selfId, others);
    }
  }

  // -------------------------------------------------------------- messages

  Widget _messages(ServerState state, String selfId, List<Device> others) {
    if (others.isEmpty) {
      return const EmptyHint(
        icon: Icons.wifi_tethering,
        title: 'لسه مفيش مدير متصل',
        hint:
            'فتح برنامج المدير على جهاز تاني على نفس الشبكة الداخلية. '
            'هيتلاقي البرنامج ده لوحده، من غير أي عنوان أو إعداد.',
      );
    }
    final String selectedId = others.any((Device d) => d.id == _selectedDevice)
        ? _selectedDevice!
        : others.first.id;
    final Device selected = state.deviceById(selectedId) ?? others.first;
    final String conversationId = conversationIdFor(selfId, selected.id);
    final List<ChatMessage> thread = state.messagesIn(conversationId);
    final List<CallRequest> calls = state.calls
        .where((CallRequest c) => c.managerId == selected.id)
        .toList();

    return Row(
      children: <Widget>[
        SizedBox(
          width: 250,
          child: Container(
            color: Colors.white,
            child: Column(
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  alignment: Alignment.centerRight,
                  child: const Text(
                    'المديرون',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Brand.textSecondary,
                    ),
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView(
                    children: <Widget>[
                      for (final Device d in others)
                        DeviceTile(
                          name: deviceLabel(d, others),
                          subtitle: _server!.onlineIds.contains(d.id)
                              ? 'متصل'
                              : (d.lastSeen == null
                                    ? 'مش متصل دلوقتي'
                                    : 'آخر ظهور ${fmtWhen(d.lastSeen)}'),
                          online: _server!.onlineIds.contains(d.id),
                          unread: state.unreadIn(
                            selfId,
                            conversationIdFor(selfId, d.id),
                          ),
                          selected: d.id == selectedId,
                          letter: deviceNameIsShared(d, others) ? 'م' : null,
                          onTap: () {
                            setState(() => _selectedDevice = d.id);
                            _server!.markRead(
                              selfId,
                              conversationIdFor(selfId, d.id),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(
          child: Column(
            children: <Widget>[
              Container(
                color: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: <Widget>[
                    Text(
                      selected.name,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: Brand.navy,
                      ),
                    ),
                    const SizedBox(width: 10),
                    if (_server!.onlineIds.contains(selected.id))
                      StatusChip(text: 'متصل', color: Brand.green),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: thread.isEmpty
                    ? const EmptyHint(
                        icon: Icons.forum_outlined,
                        title: 'مفيش رسائل',
                        hint: 'كتابة رسالة أو اختيار عبارة جاهزة من تحت.',
                      )
                    : AnimatedBuilder(
                        animation: _tick,
                        builder: (BuildContext c, Widget? _) {
                          final List<ChatMessage> list = state.messagesIn(
                            conversationId,
                          );
                          return ListView(
                            reverse: true,
                            padding: const EdgeInsets.all(12),
                            children: _threadItems(
                              list,
                              calls,
                              selected,
                              selfId,
                            ),
                          );
                        },
                      ),
              ),
              Composer(
                controller: _composer,
                hint: 'الرد على ${selected.name}',
                phrases: _phrases,
                onSend: () {
                  final String text = _composer.text.trim();
                  if (text.isEmpty) return;
                  _composer.clear();
                  _server!.sendMessageFromSecretary(selected.id, text: text);
                },
                onAttach: () => _attachAsSecretary(selected.id),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// The thread, newest last, with a day line before each day and a line for
  /// every bell call.
  List<Widget> _threadItems(
    List<ChatMessage> messages,
    List<CallRequest> calls,
    Device selected,
    String selfId,
  ) {
    final List<Widget> out = <Widget>[];
    String? lastDay;
    for (final ChatMessage m in messages) {
      final String day = fmtDate(m.at);
      if (day != lastDay) {
        lastDay = day;
        out.add(DateDivider('النهاردة ${fmtTime(m.at)}'));
      }
      out.add(
        Bubble(
          message: m,
          mine: m.fromId == selfId,
          delivered: m.deliveredToDevice(selected.id),
          read: m.readByDevice(selected.id),
          blocked: selected.blocked,
          onOpenFile: () => _openStoredFile(m),
        ),
      );
    }
    for (final CallRequest c in calls) {
      out.add(
        BellLine(
          name: selected.name,
          at: c.at,
          missed: isMissedCall(c, DateTime.now()),
          answer: c.ack == CallAck.coming
              ? 'في الطريق'
              : c.ack == CallAck.busy
              ? 'مشغول'
              : c.ack == CallAck.stopped
              ? 'اتلغى'
              : null,
        ),
      );
    }
    return out.reversed.toList();
  }

  // ---------------------------------------------------------- announcements

  /// Who read this announcement and who did not, by name.
  void _showReaders(ChatMessage m, List<Device> managers) {
    showModalBottomSheet<void>(
      context: context,
      builder: (BuildContext ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: <Widget>[
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                'مين قرا الإعلان',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Brand.navy,
                ),
              ),
            ),
            for (final Device d in managers)
              ListTile(
                leading: Icon(
                  m.readByDevice(d.id) ? Icons.done_all : Icons.schedule,
                  color: m.readByDevice(d.id) ? Brand.green : Brand.mute,
                ),
                title: Text(d.name),
                subtitle: Text(
                  m.readByDevice(d.id) ? 'قرأه' : 'لسه مقراش',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _announcements(ServerState state, String selfId) {
    final List<ChatMessage> messages = state.messagesIn(announcementsId);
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
                    final List<Device> managers = state.devices
                        .where((Device d) => !d.isSecretary)
                        .toList();
                    final int readers = managers
                        .where((Device d) => m.readByDevice(d.id))
                        .length;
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
                              onTap: () => _openStoredFile(m),
                            ),
                          ],
                          const SizedBox(height: 8),
                          InkWell(
                            onTap: managers.isEmpty
                                ? null
                                : () => _showReaders(m, managers),
                            child: Row(
                              children: <Widget>[
                                const Icon(
                                  Icons.done_all,
                                  size: 16,
                                  color: Brand.amber,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'قرأه $readers من ${managers.length}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Brand.textSecondary,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                const Icon(
                                  Icons.expand_more,
                                  size: 16,
                                  color: Brand.textSecondary,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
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
            _server!.announceFromSecretary(text: text);
          },
          onAttach: _attachAnnouncement,
        ),
      ],
    );
  }

  // ----------------------------------------------------------------- tasks

  Widget _tasks(ServerState state) {
    return Column(
      children: <Widget>[
        Container(
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: const Row(
            children: <Widget>[
              Text(
                'المهام',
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
          child: state.tasks.isEmpty
              ? const EmptyHint(
                  icon: Icons.checklist,
                  title: 'مفيش مهام',
                  hint: 'المدير بيبعت المهمة من برنامجه، وبتظهر هنا بموعدها.',
                )
              : ListView(
                  padding: const EdgeInsets.all(12),
                  children: <Widget>[
                    for (final WorkTask t in state.tasks.reversed)
                      Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Brand.hair),
                        ),
                        child: Row(
                          children: <Widget>[
                            IconButton(
                              onPressed: () =>
                                  _server!.setTaskDone(t.id, !t.isDone),
                              icon: Icon(
                                t.isDone
                                    ? Icons.check_circle
                                    : Icons.radio_button_unchecked,
                                color: t.isDone ? Brand.green : Brand.mute,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    t.title,
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      color: Brand.navy,
                                      decoration: t.isDone
                                          ? TextDecoration.lineThrough
                                          : null,
                                    ),
                                  ),
                                  if (t.details.isNotEmpty)
                                    Text(
                                      t.details,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        color: Brand.textSecondary,
                                      ),
                                    ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 8,
                                    children: <Widget>[
                                      StatusChip(
                                        text: t.managerName,
                                        color: Brand.navy,
                                        bg: Brand.soft,
                                      ),
                                      StatusChip(
                                        text: t.dueAt == null
                                            ? 'من غير موعد'
                                            : fmtDue(t.dueAt),
                                        color: isOverdue(t.dueAt) && !t.isDone
                                            ? Brand.danger
                                            : Brand.textSecondary,
                                        bg: const Color(0xFFEDF1F6),
                                      ),
                                      if (t.isDone)
                                        StatusChip(
                                          text: 'خلصت ${fmtWhen(t.doneAt)}',
                                          color: Brand.green,
                                          bg: Brand.greenSoft,
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  /// Clears one visitor off the list, after asking: the row is the office's
  /// record of who came in, so it does not go on a single wrong tap.
  Future<void> _deleteVisitor(Visitor v) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('مسح الزائر'),
        content: Text(
          'هيتشال «${v.name}» من قايمة الزوار خالص. السجل بيفضل فيه إنه اتسجل '
          'وإنه اتمسح.',
          style: const TextStyle(fontSize: 13),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('رجوع'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(backgroundColor: Brand.danger),
            child: const Text('امسح'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    _server?.deleteVisitor(v.id);
  }

  // ------------------------------------------------------ visitors & dates

  Widget _visitors(ServerState state) {
    final bool visitors = _visitorsSegment == 0;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'الزوار والمواعيد',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: Brand.navy,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            FilledButton.icon(
              onPressed: visitors ? _addVisitorDialog : _addAppointmentDialog,
              icon: const Icon(Icons.add, size: 20),
              label: Text(visitors ? 'زائر جديد' : 'موعد جديد'),
              style: FilledButton.styleFrom(backgroundColor: Brand.navy),
            ),
            const SizedBox(width: 10),
            OutlinedButton(
              onPressed: visitors ? _addAppointmentDialog : _addVisitorDialog,
              child: Text(visitors ? 'موعد جديد' : 'زائر جديد'),
            ),
            const Spacer(),
            SegmentedButton<int>(
              segments: const <ButtonSegment<int>>[
                ButtonSegment<int>(value: 0, label: Text('الزوار')),
                ButtonSegment<int>(value: 1, label: Text('المواعيد')),
              ],
              selected: <int>{_visitorsSegment},
              onSelectionChanged: (Set<int> s) =>
                  setState(() => _visitorsSegment = s.first),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (visitors) ...<Widget>[
          SectionTitle('الزوار'),
          state.visitors.isEmpty
              ? const EmptyHint(
                  icon: Icons.people_outline,
                  title: 'مفيش زوار',
                  hint: 'تسجيل الزائر لما يوصل، وتحديد المدير المطلوب.',
                )
              : SimpleTable(
                  columns: const <TableColumn>[
                    TableColumn('الاسم', 3),
                    TableColumn('التليفون', 3),
                    TableColumn('الشركة', 3),
                    TableColumn('الزيارة لمين؟', 2),
                    TableColumn('الحالة', 2),
                  ],
                  rows: <List<Widget>>[
                    for (final Visitor v in state.visitors.reversed)
                      <Widget>[
                        Text(v.name, style: const TextStyle(fontSize: 13.5)),
                        Text(
                          v.phone.isEmpty ? '—' : v.phone,
                          style: const TextStyle(fontSize: 13),
                        ),
                        Text(
                          v.company.isEmpty ? '—' : v.company,
                          style: const TextStyle(fontSize: 13),
                        ),
                        Text(
                          v.hostManagerName ?? '—',
                          style: const TextStyle(fontSize: 13),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: <Widget>[
                            StatusChip(
                              text: visitorStatusLabels[v.status] ?? '',
                              color: v.status == VisitorStatus.waiting
                                  ? Brand.amber
                                  : v.status == VisitorStatus.inside
                                  ? Brand.accent
                                  : Brand.mute,
                              bg: v.status == VisitorStatus.waiting
                                  ? Brand.amberSoft
                                  : v.status == VisitorStatus.inside
                                  ? Brand.soft
                                  : const Color(0xFFEDF1F6),
                            ),
                            IconButton(
                              tooltip: 'مسح الزائر',
                              onPressed: () => _deleteVisitor(v),
                              icon: const Icon(Icons.delete_outline, size: 18),
                            ),
                          ],
                        ),
                      ],
                  ],
                ),
        ] else ...<Widget>[
          SectionTitle('المواعيد'),
          state.appointments.isEmpty
              ? const EmptyHint(
                  icon: Icons.event_outlined,
                  title: 'مفيش مواعيد',
                  hint: 'تسجيل المواعيد بيوضح شكل اليوم.',
                )
              : SimpleTable(
                  columns: const <TableColumn>[
                    TableColumn('الموعد', 4),
                    TableColumn('مع مين', 3),
                    TableColumn('المدة', 2),
                    TableColumn('ملاحظات', 3),
                  ],
                  rows: <List<Widget>>[
                    for (final Appointment a in state.appointments.reversed)
                      <Widget>[
                        Text(
                          '${fmtDate(a.at)} ${fmtTime(a.at)}',
                          style: const TextStyle(fontSize: 13),
                        ),
                        Text(
                          a.managerName ?? a.withWhom,
                          style: const TextStyle(fontSize: 13),
                        ),
                        Text(
                          fmtDuration(a.minutes),
                          style: const TextStyle(fontSize: 13),
                        ),
                        Text(
                          a.notes.isEmpty ? '—' : a.notes,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ],
                  ],
                ),
        ],
      ],
    );
  }

  // ------------------------------------------------------------------- log

  Widget _log(ServerState state) {
    return Column(
      children: <Widget>[
        Container(
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: const Row(
            children: <Widget>[
              Text(
                'السجل',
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
          child: state.log.isEmpty
              ? const EmptyHint(
                  icon: Icons.history,
                  title: 'السجل فاضي',
                  hint: 'كل رسالة واستدعاء ومهمة بتتسجل هنا لوحدها.',
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: state.log.length,
                  separatorBuilder: (BuildContext c, int i) =>
                      const SizedBox(height: 6),
                  itemBuilder: (BuildContext c, int i) {
                    final LogEntry e = state.log[state.log.length - 1 - i];
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Brand.hair),
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              '${e.actor} — ${e.text}',
                              style: const TextStyle(fontSize: 13.5),
                            ),
                          ),
                          Text(
                            fmtWhen(e.at),
                            style: const TextStyle(
                              fontSize: 12,
                              color: Brand.mute,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // -------------------------------------------------------------- devices

  /// The one pairing step with the reception screen: the six digits on it are
  /// traded for a token kept on this device.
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
      await _tv?.pair(screen, entered);
    } on TvError {
      return;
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

  Widget _devices(ServerState state, String selfId) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          decoration: BoxDecoration(
            color: Brand.soft,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: <Widget>[
              const Icon(Icons.link, color: Brand.navy),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'كود الاقتران',
                      style: TextStyle(
                        fontSize: 13,
                        color: Brand.textSecondary,
                      ),
                    ),
                    Text(
                      state.pairingCode,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 6,
                        color: Brand.navy,
                      ),
                    ),
                    const Text(
                      'أي مدير جديد بيكتب الكود ده مرة واحدة.',
                      style: TextStyle(
                        fontSize: 12,
                        color: Brand.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () => _server?.regeneratePairingCode(),
                child: const Text('كود جديد'),
              ),
            ],
          ),
        ),
        if (_tv != null && _tv!.screens.isNotEmpty) ...<Widget>[
          TvScreenCard(
            screenName: _tv!.screen?.name ?? _tv!.screens.first.name,
            paired: _tv!.isPaired,
            state: _tv!.callState,
            problem: _tv!.problem,
            onPair: () => _pairScreen(_tv!.screen ?? _tv!.screens.first),
            // The bell is the managers' way of calling the desk, so the desk
            // does not ring it.
            onAnswer: () => _tv!.answer(),
          ),
          const SizedBox(height: 12),
        ],
        SectionTitle('المديرون'),
        for (final Device d in state.devices.where(
          (Device d) => !d.isSecretary,
        ))
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Brand.hair),
            ),
            child: Row(
              children: <Widget>[
                CircleAvatar(
                  backgroundColor: d.blocked ? Brand.hair : Brand.soft,
                  child: Icon(
                    d.blocked ? Icons.block : Icons.person,
                    color: d.blocked ? Brand.mute : Brand.navy,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        d.name,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Brand.navy,
                        ),
                      ),
                      Text(
                        _server!.onlineIds.contains(d.id)
                            ? 'متصل دلوقتي'
                            : (d.lastSeen == null
                                  ? 'مش متصل'
                                  : 'آخر ظهور ${fmtWhen(d.lastSeen)}'),
                        style: const TextStyle(
                          fontSize: 12,
                          color: Brand.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => _renameDevice(d),
                  child: const Text('تغيير الاسم'),
                ),
                Switch(
                  value: !d.blocked,
                  onChanged: (bool allowed) =>
                      _server!.setDeviceBlocked(d.id, !allowed),
                ),
              ],
            ),
          ),
        const SizedBox(height: 10),
        SectionTitle('اسم السكرتاريا'),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Brand.hair),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: TextFormField(
                  initialValue: state.secretaryName,
                  onFieldSubmitted: (String v) => _server!.setSecretaryName(v),
                  decoration: const InputDecoration(
                    hintText: 'الاسم اللي المديرين هيشوفوه',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () => _editSecretaryName(state.secretaryName),
                style: FilledButton.styleFrom(backgroundColor: Brand.navy),
                child: const Text('غيّر'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // --------------------------------------------------------------- dialogs

  Future<void> _renameDevice(Device d) async {
    final TextEditingController c = TextEditingController(text: d.name);
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('اسم المدير'),
        content: TextField(controller: c, autofocus: true),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              _server!.renameDevice(d.id, c.text);
              Navigator.of(ctx).pop();
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    c.dispose();
  }

  Future<void> _editSecretaryName(String current) async {
    final TextEditingController c = TextEditingController(text: current);
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('اسم السكرتاريا'),
        content: TextField(controller: c, autofocus: true),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              _server!.setSecretaryName(c.text);
              Navigator.of(ctx).pop();
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    c.dispose();
  }

  Future<void> _addVisitorDialog() async {
    final TextEditingController name = TextEditingController();
    final TextEditingController phone = TextEditingController();
    final TextEditingController company = TextEditingController();
    final TextEditingController purpose = TextEditingController();
    String? hostId;
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setLocal) => AlertDialog(
          title: const Text('زائر جديد'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                TextField(
                  controller: name,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'الاسم'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: phone,
                  decoration: const InputDecoration(labelText: 'التليفون'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: company,
                  decoration: const InputDecoration(labelText: 'الشركة'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: purpose,
                  decoration: const InputDecoration(labelText: 'الغرض'),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'الزيارة لمين؟',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: Brand.navy.withValues(alpha: 0.9),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: _server!.state.devices
                      .where((Device d) => !d.isSecretary)
                      .map(
                        (Device d) => ChoiceChip(
                          label: Text(d.name),
                          selected: hostId == d.id,
                          onSelected: (_) => setLocal(() => hostId = d.id),
                        ),
                      )
                      .toList(),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () async {
                if (name.text.trim().isEmpty) return;
                final Device? host = hostId == null
                    ? null
                    : _server!.state.deviceById(hostId!);
                await _server!.addVisitor(
                  name: name.text,
                  phone: phone.text,
                  company: company.text,
                  purpose: purpose.text,
                  hostManagerId: hostId,
                  hostManagerName: host?.name,
                );
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    phone.dispose();
    company.dispose();
    purpose.dispose();
  }

  Future<void> _addAppointmentDialog() async {
    final TextEditingController title = TextEditingController();
    final TextEditingController withWhom = TextEditingController();
    final TextEditingController notes = TextEditingController();
    DateTime when = DateTime.now().add(const Duration(hours: 1));
    int minutes = 30;
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setLocal) => AlertDialog(
          title: const Text('موعد جديد'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                TextField(
                  controller: title,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'الموعد'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: withWhom,
                  decoration: const InputDecoration(labelText: 'مع مين'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: notes,
                  decoration: const InputDecoration(labelText: 'ملاحظات'),
                ),
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final DateTime? d = await showDatePicker(
                            context: ctx,
                            initialDate: when,
                            firstDate: DateTime.now().subtract(
                              const Duration(days: 1),
                            ),
                            lastDate: DateTime.now().add(
                              const Duration(days: 730),
                            ),
                          );
                          if (d == null) return;
                          setLocal(
                            () => when = DateTime(
                              d.year,
                              d.month,
                              d.day,
                              when.hour,
                              when.minute,
                            ),
                          );
                        },
                        icon: const Icon(Icons.calendar_today, size: 18),
                        label: Text(fmtDate(when.toIso8601String())),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final TimeOfDay? t = await showTimePicker(
                            context: ctx,
                            initialTime: TimeOfDay.fromDateTime(when),
                          );
                          if (t == null) return;
                          setLocal(
                            () => when = DateTime(
                              when.year,
                              when.month,
                              when.day,
                              t.hour,
                              t.minute,
                            ),
                          );
                        },
                        icon: const Icon(Icons.schedule, size: 18),
                        label: Text(fmtTime(when.toIso8601String())),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    const Text('المدة'),
                    const SizedBox(width: 8),
                    DropdownButton<int>(
                      value: minutes,
                      items: const <int>[15, 30, 45, 60, 90]
                          .map(
                            (int m) => DropdownMenuItem<int>(
                              value: m,
                              child: Text(fmtDuration(m)),
                            ),
                          )
                          .toList(),
                      onChanged: (int? v) => setLocal(() => minutes = v ?? 30),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () async {
                if (title.text.trim().isEmpty) return;
                await _server!.addAppointment(
                  title: title.text,
                  withWhom: withWhom.text,
                  at: when.toIso8601String(),
                  minutes: minutes,
                  notes: notes.text,
                );
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    title.dispose();
    withWhom.dispose();
    notes.dispose();
  }

  // ----------------------------------------------------------------- files

  Future<void> _openStoredFile(ChatMessage m) async {
    final String? id = m.fileId;
    if (id == null) return;
    final File f = _store!.fileFor(id);
    if (!await f.exists()) return;
    if (Platform.isWindows) {
      await Process.run('cmd', <String>['/c', 'start', '', f.path]);
    } else if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('الملف اتحفظ في: ${f.path}')));
    }
  }

  /// Says one line at the bottom of the window.
  void _say(String words) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(words)));
  }

  /// Picks the files and copies each one into the program's own folder.
  ///
  /// The copy is made on the disk, never through memory: a video from a
  /// phone is hundreds of megabytes. Files that cannot be read are named in
  /// the answer so the person knows which one did not go, and the rest carry
  /// on in the order they were picked.
  Future<List<({String id, String name, int size})>> _keepPickedFiles() async {
    final List<PlatformFile> picked;
    try {
      picked = await FilePicker.pickFiles();
    } catch (e) {
      _say('نافذة اختيار الملفات مش اتفتحت ($e). جرّب تاني.');
      return <({String id, String name, int size})>[];
    }
    final List<({String id, String name, int size})> kept =
        <({String id, String name, int size})>[];
    final List<String> failed = <String>[];
    for (final PlatformFile file in picked) {
      final String? path = file.path;
      if (path == null) {
        failed.add('${file.name}: مش قادر أوصل مكانه');
        continue;
      }
      final String id = newId('f');
      try {
        await _store!.copyFileInto(id, File(path));
      } catch (_) {
        failed.add('${file.name}: مش مقروء من مكانه');
        continue;
      }
      final int size = await _store!.fileFor(id).length();
      kept.add((id: id, name: file.name, size: size));
    }
    if (failed.isNotEmpty) {
      _say(
        'اتضاف ${kept.length}، وفشل ${failed.length}: ${failed.join(' — ')}',
      );
    }
    return kept;
  }

  Future<void> _attachAsSecretary(String deviceId) async {
    final List<({String id, String name, int size})> kept =
        await _keepPickedFiles();
    for (final ({String id, String name, int size}) file in kept) {
      await _server!.sendMessageFromSecretary(
        deviceId,
        text: '',
        fileId: file.id,
        fileName: file.name,
        fileMime: mimeForName(file.name),
        fileSize: file.size,
      );
    }
  }

  Future<void> _attachAnnouncement() async {
    final List<({String id, String name, int size})> kept =
        await _keepPickedFiles();
    for (final ({String id, String name, int size}) file in kept) {
      await _server!.announceFromSecretary(
        text: '',
        fileId: file.id,
        fileName: file.name,
        fileMime: mimeForName(file.name),
        fileSize: file.size,
      );
    }
  }
}

/// The red screen that covers the secretary's window until the call is
/// answered.
class CallOverlay extends StatelessWidget {
  const CallOverlay({super.key, required this.name, required this.onComing});

  final String name;
  final VoidCallback onComing;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFC21F1F),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 110,
                height: 110,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.22),
                ),
                child: const Icon(
                  Icons.notifications_active,
                  size: 58,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 22),
              const Text(
                'استدعاء من',
                style: TextStyle(fontSize: 24, color: Colors.white),
              ),
              const SizedBox(height: 8),
              Text(
                name,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 54,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 30),
              SizedBox(
                width: 320,
                height: 92,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFFC21F1F),
                    textStyle: const TextStyle(
                      fontFamily: Brand.family,
                      fontSize: 30,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onPressed: onComing,
                  child: const Text('جاي'),
                ),
              ),
              const SizedBox(height: 22),
              const Text(
                'الشاشة دي بتظهر فوق أي برنامج مفتوح، ومعاها صوت',
                style: TextStyle(fontSize: 14, color: Colors.white70),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
