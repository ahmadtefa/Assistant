import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../core/server.dart';
import '../core/store.dart';
import 'alert_service.dart';
import 'settings.dart';
import 'theme.dart';
import 'widgets.dart';

/// The secretary program. It is the hub of the office: managers find it on the
/// local network and everything passes through it.
class SecretaryApp extends StatefulWidget {
  const SecretaryApp({super.key});

  @override
  State<SecretaryApp> createState() => _SecretaryAppState();
}

class _SecretaryAppState extends State<SecretaryApp> {
  Store? _store;
  AssistantServer? _server;
  bool _ready = false;
  String? _error;
  String _ip = '';
  int _tab = 0;
  String? _selectedManager;
  String? _shownCallId;
  int _visitorsSegment = 0;
  final TextEditingController _composer = TextEditingController();

  static const List<String> _phrases = <String>[
    'حاضر',
    'جاية',
    'دقيقة',
    'تمام',
    'الملف جاهز',
  ];

  @override
  void initState() {
    super.initState();
    _boot();
  }

  @override
  void dispose() {
    _composer.dispose();
    _server?.stop();
    super.dispose();
  }

  Future<void> _boot() async {
    try {
      await AlertService.init();
      await AlertService.setWindowTitle('سكرتيرة كيان');
      final Directory base = await AppSettings.dataDir();
      final Directory data =
          Directory('${base.path}${Platform.pathSeparator}secretary');
      final Store store = await Store.open(data);
      final AssistantServer server = AssistantServer(store);
      server.onEvent = _onEvent;
      await server.start();
      final String ip = await _localIp();
      if (!mounted) return;
      setState(() {
        _store = store;
        _server = server;
        _ip = ip;
        _ready = true;
        _error = server.lastError;
      });
      _checkCall();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    }
  }

  Future<String> _localIp() async {
    try {
      final List<NetworkInterface> list = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final NetworkInterface ni in list) {
        for (final InternetAddress a in ni.addresses) {
          if (!a.isLoopback) return a.address;
        }
      }
    } catch (_) {}
    return '';
  }

  void _onEvent(String event, Map<String, dynamic> data) {
    if (!mounted) return;
    _checkCall();
    setState(() {});
  }

  /// Shows the bell alert once per call, and clears it when it is answered.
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
      AlertService.callAlert(
        managerName: open.managerName,
        callId: open.id,
      );
    }
  }

  Future<void> _ack(CallRequest call, CallAck ack) async {
    await _server!.ackCall(call.id, ack);
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return Scaffold(
        body: Center(
          child: _error == null
              ? const CircularProgressIndicator()
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'مش قادر أبدأ: $_error',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 16),
                  ),
                ),
        ),
      );
    }
    final ServerState state = _server!.state;
    final CallRequest? open = state.openCall;
    final bool wide = MediaQuery.sizeOf(context).width >= 820;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Text('سكرتيرة كيان'),
            Text(
              'على الشبكة الداخلية - منفذ ${_server!.port}'
              '${_ip.isEmpty ? '' : ' - $_ip'}',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w400,
                color: Color(0xFFCBD8EA),
              ),
            ),
          ],
        ),
        actions: <Widget>[
          ConnectionPill(
            label: _server!.connectedManagers > 0
                ? 'متوصل ${_server!.connectedManagers}'
                : 'الاتصال مقطوع',
            color: _server!.connectedManagers > 0 ? Brand.green : Brand.danger,
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: Stack(
        children: <Widget>[
          wide
              ? Row(
                  children: <Widget>[
                    NavigationRail(
                      extended: true,
                      selectedIndex: _tab,
                      onDestinationSelected: (int i) =>
                          setState(() => _tab = i),
                      labelType: NavigationRailLabelType.none,
                      destinations: _railDestinations(state),
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(child: _body(state)),
                  ],
                )
              : _body(state),
          if (open != null)
            Positioned.fill(
              child: _CallOverlay(
                call: open,
                onAck: (CallAck ack) => _ack(open, ack),
              ),
            ),
        ],
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: (int i) => setState(() => _tab = i),
              destinations: <Widget>[
                NavigationDestination(
                  icon: Badge(
                    isLabelVisible: state.unreadForSecretary() > 0,
                    label: Text('${state.unreadForSecretary()}'),
                    child: const Icon(Icons.chat_bubble_outline),
                  ),
                  label: 'الرسائل',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.checklist_outlined),
                  label: 'المهام',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.people_outline),
                  label: 'الزوار',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.history),
                  label: 'السجل',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.admin_panel_settings_outlined),
                  label: 'المديرون',
                ),
              ],
            ),
    );
  }

  List<NavigationRailDestination> _railDestinations(ServerState state) {
    final int unread = state.unreadForSecretary();
    return <NavigationRailDestination>[
      NavigationRailDestination(
        icon: Badge(
          isLabelVisible: unread > 0,
          label: Text('$unread'),
          child: const Icon(Icons.chat_bubble_outline),
        ),
        selectedIcon: const Icon(Icons.chat_bubble),
        label: const Text('الرسائل'),
      ),
      const NavigationRailDestination(
        icon: Icon(Icons.checklist_outlined),
        selectedIcon: Icon(Icons.checklist),
        label: Text('المهام'),
      ),
      const NavigationRailDestination(
        icon: Icon(Icons.people_outline),
        selectedIcon: Icon(Icons.people),
        label: Text('الزوار والمواعيد'),
      ),
      const NavigationRailDestination(
        icon: Icon(Icons.history),
        label: Text('السجل'),
      ),
      const NavigationRailDestination(
        icon: Icon(Icons.admin_panel_settings_outlined),
        label: Text('المديرون'),
      ),
    ];
  }

  Widget _body(ServerState state) {
    switch (_tab) {
      case 0:
        return _messagesTab(state);
      case 1:
        return _tasksTab(state);
      case 2:
        return _visitorsTab(state);
      case 3:
        return _logTab(state);
      default:
        return _managersTab(state);
    }
  }

  // -------------------------------------------------------------- messages

  Widget _messagesTab(ServerState state) {
    if (state.managers.isEmpty) {
      return const EmptyHint(
        icon: Icons.wifi_tethering,
        title: 'لسه مفيش مدير اتوصل',
        hint:
            'افتح برنامج المدير على جهاز تاني على نفس الشبكة الداخلية. هو هيلاقي البرنامج ده لوحده، من غير أي عنوان أو إعداد.',
      );
    }
    final String selectedId = _selectedManager ?? state.managers.first.id;
    final ManagerDevice selected =
        state.managerById(selectedId) ?? state.managers.first;
    final List<ChatMessage> thread = state.messages
        .where((ChatMessage m) => m.managerId == selected.id)
        .toList();
    return Column(
      children: <Widget>[
        SizedBox(
          height: 60,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            itemCount: state.managers.length,
            separatorBuilder: (BuildContext c, int i) =>
                const SizedBox(width: 8),
            itemBuilder: (BuildContext c, int i) {
              final ManagerDevice m = state.managers[i];
              final int unread = state.messages
                  .where((ChatMessage x) =>
                      x.managerId == m.id && x.fromManager && !x.read)
                  .length;
              final bool active = m.id == selected.id;
              return ChoiceChip(
                selected: active,
                onSelected: (_) {
                  setState(() => _selectedManager = m.id);
                  _server!.markReadForSecretary(m.id);
                },
                avatar: Icon(
                  Icons.person,
                  size: 18,
                  color: active ? Colors.white : Brand.navy,
                ),
                label: Text(
                  unread > 0 ? '${m.name} ($unread)' : m.name,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: active ? Colors.white : Brand.navy,
                  ),
                ),
                selectedColor: Brand.primary,
                backgroundColor: Brand.soft,
              );
            },
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: thread.isEmpty
              ? EmptyHint(
                  icon: Icons.forum_outlined,
                  title: 'مفيش رسائل مع ${selected.name}',
                  hint: 'ابعتيله رسالة أو استخدمي عبارة جاهزة من تحت.',
                )
              : ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(12),
                  itemCount: thread.length,
                  itemBuilder: (BuildContext c, int i) =>
                      _bubble(thread[thread.length - 1 - i]),
                ),
        ),
        _composerFor(
          hint: 'رد على ${selected.name}',
          onSend: (String text) async {
            await _server!.sendMessageFromSecretary(selected.id, text: text);
          },
          onAttach: () => _attachAsSecretary(selected.id),
        ),
      ],
    );
  }

  Widget _bubble(ChatMessage m) {
    final bool mine = !m.fromManager;
    return Align(
      alignment: mine ? Alignment.centerLeft : Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        constraints: const BoxConstraints(maxWidth: 520),
        decoration: BoxDecoration(
          color: mine ? Brand.soft : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Brand.hair),
        ),
        child: Column(
          crossAxisAlignment:
              mine ? CrossAxisAlignment.start : CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (m.text.isNotEmpty)
              Text(m.text, style: const TextStyle(fontSize: 15)),
            if (m.hasFile) ...<Widget>[
              const SizedBox(height: 6),
              AttachmentRow(
                message: m,
                onOpen: () => _openStoredFile(m),
              ),
            ],
            const SizedBox(height: 4),
            Text(
              fmtTime(m.at),
              style: const TextStyle(fontSize: 11, color: Brand.mute),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openStoredFile(ChatMessage m) async {
    final String? id = m.fileId;
    if (id == null) return;
    final File f = _store!.fileFor(id);
    if (!await f.exists()) return;
    if (Platform.isWindows) {
      await Process.run('cmd', <String>['/c', 'start', '', f.path]);
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('الملف محفوظ في ${f.path}')),
      );
    }
  }

  Widget _composerFor({
    required String hint,
    required Future<void> Function(String text) onSend,
    required Future<void> Function() onAttach,
  }) {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          QuickChips(
            phrases: _phrases,
            onTap: (String p) => _composer.text = p,
          ),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              IconButton(
                tooltip: 'ملف أو صورة',
                onPressed: () => onAttach(),
                icon: const Icon(Icons.attach_file),
              ),
              Expanded(
                child: TextField(
                  controller: _composer,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (String v) {
                    if (v.trim().isEmpty) return;
                    onSend(v);
                    _composer.clear();
                  },
                  decoration: InputDecoration(hintText: hint),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () {
                  final String text = _composer.text;
                  if (text.trim().isEmpty) return;
                  onSend(text);
                  _composer.clear();
                },
                child: const Text('إرسال'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _attachAsSecretary(String managerId) async {
    final FilePickerResult? result =
        await FilePicker.platform.pickFiles(withData: true);
    if (result == null || result.files.isEmpty) return;
    final PlatformFile file = result.files.first;
    List<int>? bytes = file.bytes;
    if (bytes == null && file.path != null) {
      bytes = await File(file.path!).readAsBytes();
    }
    if (bytes == null) return;
    final String id = newId('f');
    await _store!.writeFile(id, bytes);
    final String mime = file.extension == null || file.extension!.isEmpty
        ? 'application/octet-stream'
        : 'application/${file.extension}';
    await _server!.sendMessageFromSecretary(
      managerId,
      text: '',
      fileId: id,
      fileName: file.name,
      fileMime: mime,
      fileSize: bytes.length,
    );
  }

  // ----------------------------------------------------------------- tasks

  Widget _tasksTab(ServerState state) {
    final List<WorkTask> tasks = state.tasks.reversed.toList();
    if (tasks.isEmpty) {
      return const EmptyHint(
        icon: Icons.checklist,
        title: 'مفيش مهام',
        hint: 'المدير بيبعت المهمة من برنامجه، وبتظهر هنا بموعدها.',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: tasks.length,
      separatorBuilder: (BuildContext c, int i) => const SizedBox(height: 10),
      itemBuilder: (BuildContext c, int i) {
        final WorkTask t = tasks[i];
        final bool overdue = !t.isDone && isOverdue(t.dueAt);
        return SectionCard(
          child: Row(
            children: <Widget>[
              Checkbox(
                value: t.isDone,
                onChanged: (bool? v) =>
                    _server!.setTaskDone(t.id, v ?? false),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      t.title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        decoration:
                            t.isDone ? TextDecoration.lineThrough : null,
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
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 10,
                      runSpacing: 4,
                      children: <Widget>[
                        Text(
                          t.managerName,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: Brand.navy,
                          ),
                        ),
                        Text(
                          t.dueAt == null ? 'من غير موعد' : fmtDue(t.dueAt),
                          style: TextStyle(
                            fontSize: 12.5,
                            color: overdue ? Brand.danger : Brand.textSecondary,
                            fontWeight:
                                overdue ? FontWeight.w700 : FontWeight.w400,
                          ),
                        ),
                        if (t.isDone)
                          Text(
                            'خلصت ${fmtWhen(t.doneAt)}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: Brand.green,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ------------------------------------------------------ visitors & dates

  Widget _visitorsTab(ServerState state) {
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: Row(
            children: <Widget>[
              Expanded(
                child: SegmentedButton<int>(
                  segments: const <ButtonSegment<int>>[
                    ButtonSegment<int>(value: 0, label: Text('الزوار')),
                    ButtonSegment<int>(value: 1, label: Text('المواعيد')),
                  ],
                  selected: <int>{_visitorsSegment},
                  onSelectionChanged: (Set<int> s) =>
                      setState(() => _visitorsSegment = s.first),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: _visitorsSegment == 0 ? 'زائر جديد' : 'موعد جديد',
                onPressed: _visitorsSegment == 0
                    ? _addVisitorDialog
                    : _addAppointmentDialog,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
        ),
        Expanded(
          child: _visitorsSegment == 0
              ? _visitorsList(state)
              : _appointmentsList(state),
        ),
      ],
    );
  }

  Widget _visitorsList(ServerState state) {
    final List<Visitor> visitors = state.visitors.reversed.toList();
    if (visitors.isEmpty) {
      return const EmptyHint(
        icon: Icons.badge_outlined,
        title: 'مفيش زوار',
        hint: 'سجلي الزائر لما يوصل، وحددي المدير اللي جاي له.',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: visitors.length,
      separatorBuilder: (BuildContext c, int i) => const SizedBox(height: 10),
      itemBuilder: (BuildContext c, int i) {
        final Visitor v = visitors[i];
        return SectionCard(
          child: Row(
            children: <Widget>[
              CircleAvatar(
                backgroundColor: Brand.soft,
                child: Text(
                  v.name.isEmpty ? '؟' : v.name.substring(0, 1),
                  style: const TextStyle(
                    color: Brand.navy,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      v.name,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      <String>[
                        if (v.company.isNotEmpty) v.company,
                        if (v.purpose.isNotEmpty) v.purpose,
                        if (v.hostManagerName != null) 'لـ ${v.hostManagerName}',
                        fmtTime(v.at),
                      ].join(' - '),
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Brand.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              DropdownButtonHideUnderline(
                child: DropdownButton<VisitorStatus>(
                  value: v.status,
                  onChanged: (VisitorStatus? s) {
                    if (s != null) _server!.setVisitorStatus(v.id, s);
                  },
                  items: VisitorStatus.values
                      .map(
                        (VisitorStatus s) => DropdownMenuItem<VisitorStatus>(
                          value: s,
                          child: Text(
                            visitorStatusLabels[s] ?? '',
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _appointmentsList(ServerState state) {
    final List<Appointment> items = state.appointments.toList()
      ..sort((Appointment a, Appointment b) => a.at.compareTo(b.at));
    if (items.isEmpty) {
      return const EmptyHint(
        icon: Icons.event_outlined,
        title: 'مفيش مواعيد',
        hint: 'سجلي المواعيد عشان تفضلي عارفة اليوم شكله إيه.',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: items.length,
      separatorBuilder: (BuildContext c, int i) => const SizedBox(height: 10),
      itemBuilder: (BuildContext c, int i) {
        final Appointment a = items[i];
        final bool today = isToday(a.at);
        return SectionCard(
          child: Row(
            children: <Widget>[
              Checkbox(
                value: a.done,
                onChanged: (bool? v) =>
                    _server!.setAppointmentDone(a.id, v ?? false),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      a.title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        decoration:
                            a.done ? TextDecoration.lineThrough : null,
                      ),
                    ),
                    Text(
                      <String>[
                        if (a.withWhom.isNotEmpty) a.withWhom,
                        if (a.managerName != null) a.managerName!,
                        '${fmtDate(a.at)} - ${fmtTime(a.at)}',
                        '${a.minutes} دقيقة',
                      ].join(' - '),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: today ? Brand.primary : Brand.textSecondary,
                        fontWeight: today ? FontWeight.w700 : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _addVisitorDialog() async {
    final TextEditingController name = TextEditingController();
    final TextEditingController phone = TextEditingController();
    final TextEditingController company = TextEditingController();
    final TextEditingController purpose = TextEditingController();
    String? hostId;
    final ServerState state = _server!.state;
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setLocal) {
            return AlertDialog(
              title: const Text('زائر جديد'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    TextField(
                      controller: name,
                      decoration: const InputDecoration(labelText: 'الاسم'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: phone,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(labelText: 'التليفون'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: company,
                      decoration: const InputDecoration(labelText: 'الشركة'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: purpose,
                      decoration: const InputDecoration(labelText: 'الغرض'),
                    ),
                    const SizedBox(height: 14),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        'جاي لمين؟',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: Brand.navy.withValues(alpha: 0.9),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: state.managers
                          .map(
                            (ManagerDevice m) => ChoiceChip(
                              label: Text(m.name),
                              selected: hostId == m.id,
                              onSelected: (_) =>
                                  setLocal(() => hostId = m.id),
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
                    final ManagerDevice? host =
                        hostId == null ? null : state.managerById(hostId!);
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
            );
          },
        );
      },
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
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setLocal) {
            return AlertDialog(
              title: const Text('موعد جديد'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    TextField(
                      controller: title,
                      decoration:
                          const InputDecoration(labelText: 'الموعد'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: withWhom,
                      decoration:
                          const InputDecoration(labelText: 'مع مين'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: notes,
                      decoration:
                          const InputDecoration(labelText: 'ملاحظات'),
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
                                firstDate: DateTime.now()
                                    .subtract(const Duration(days: 1)),
                                lastDate: DateTime.now()
                                    .add(const Duration(days: 730)),
                              );
                              if (d == null) return;
                              setLocal(() => when = DateTime(
                                    d.year,
                                    d.month,
                                    d.day,
                                    when.hour,
                                    when.minute,
                                  ));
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
                              setLocal(() => when = DateTime(
                                    when.year,
                                    when.month,
                                    when.day,
                                    t.hour,
                                    t.minute,
                                  ));
                            },
                            icon: const Icon(Icons.schedule, size: 18),
                            label: Text(
                              fmtTime(when.toIso8601String()),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: <Widget>[
                        const Text('المدة:'),
                        const SizedBox(width: 8),
                        DropdownButton<int>(
                          value: minutes,
                          items: const <int>[15, 30, 45, 60, 90]
                              .map(
                                (int m) => DropdownMenuItem<int>(
                                  value: m,
                                  child: Text('$m دقيقة'),
                                ),
                              )
                              .toList(),
                          onChanged: (int? v) =>
                              setLocal(() => minutes = v ?? 30),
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
            );
          },
        );
      },
    );
    title.dispose();
    withWhom.dispose();
    notes.dispose();
  }

  // ------------------------------------------------------------------- log

  Widget _logTab(ServerState state) {
    final List<LogEntry> entries = state.log.reversed.toList();
    if (entries.isEmpty) {
      return const EmptyHint(
        icon: Icons.history,
        title: 'السجل فاضي',
        hint: 'كل رسالة واستدعاء ومهمة بتتسجل هنا لوحدها.',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: entries.length,
      separatorBuilder: (BuildContext c, int i) => const Divider(height: 1),
      itemBuilder: (BuildContext c, int i) {
        final LogEntry e = entries[i];
        return ListTile(
          dense: true,
          leading: Icon(_logIcon(e.kind), color: Brand.navy),
          title: Text(e.text, style: const TextStyle(fontSize: 14)),
          subtitle: Text(
            '${e.actor} - ${fmtWhen(e.at)}',
            style: const TextStyle(fontSize: 12, color: Brand.mute),
          ),
        );
      },
    );
  }

  IconData _logIcon(String kind) {
    switch (kind) {
      case 'call':
        return Icons.notifications_active_outlined;
      case 'message':
        return Icons.chat_bubble_outline;
      case 'task':
        return Icons.checklist;
      case 'visitor':
        return Icons.badge_outlined;
      case 'appointment':
        return Icons.event_outlined;
      case 'status':
        return Icons.circle_outlined;
      default:
        return Icons.info_outline;
    }
  }

  // -------------------------------------------------------------- managers

  Widget _managersTab(ServerState state) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        SectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'اسم السكرتيرة',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextFormField(
                      initialValue: state.secretaryName,
                      onFieldSubmitted: (String v) =>
                          _server!.setSecretaryName(v),
                      decoration: const InputDecoration(
                        hintText: 'الاسم اللي المديرين هيشوفوه',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => _editSecretaryName(state.secretaryName),
                    child: const Text('تغيير'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (state.managers.isEmpty)
          const SectionCard(
            child: Text(
              'مفيش مديرين متوصلين لسه. أول ما برنامج المدير يفتح على الشبكة هيظهر هنا.',
            ),
          )
        else
          ...state.managers.map(
            (ManagerDevice m) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SectionCard(
                child: Row(
                  children: <Widget>[
                    CircleAvatar(
                      backgroundColor:
                          m.blocked ? Brand.hair : Brand.soft,
                      child: Icon(
                        m.blocked ? Icons.block : Icons.person,
                        color: m.blocked ? Brand.mute : Brand.navy,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            m.name,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            m.lastSeen == null
                                ? m.device
                                : '${m.device} - آخر ظهور ${fmtWhen(m.lastSeen)}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Brand.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () => _renameManager(m),
                      child: const Text('تغيير الاسم'),
                    ),
                    Switch(
                      value: !m.blocked,
                      onChanged: (bool allowed) =>
                          _server!.setManagerBlocked(m.id, !allowed),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _editSecretaryName(String current) async {
    final TextEditingController c = TextEditingController(text: current);
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('اسم السكرتيرة'),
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

  Future<void> _renameManager(ManagerDevice m) async {
    final TextEditingController c = TextEditingController(text: m.name);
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
              _server!.renameManager(m.id, c.text);
              Navigator.of(ctx).pop();
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    c.dispose();
  }
}

/// The bell alert that covers the secretary's screen until she answers.
class _CallOverlay extends StatelessWidget {
  const _CallOverlay({required this.call, required this.onAck});

  final CallRequest call;
  final void Function(CallAck) onAck;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Brand.navyDeep.withValues(alpha: 0.97),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(
                Icons.notifications_active,
                size: 96,
                color: Color(0xFFFBBF24),
              ),
              const SizedBox(height: 18),
              const Text(
                'استدعاء من',
                style: TextStyle(fontSize: 22, color: Colors.white70),
              ),
              const SizedBox(height: 6),
              Text(
                call.managerName,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 46,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                fmtTime(call.at),
                style: const TextStyle(fontSize: 18, color: Colors.white70),
              ),
              const SizedBox(height: 28),
              Wrap(
                spacing: 14,
                runSpacing: 12,
                alignment: WrapAlignment.center,
                children: <Widget>[
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Brand.green,
                      minimumSize: const Size(200, 64),
                      textStyle: const TextStyle(
                        fontFamily: Brand.family,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onPressed: () => onAck(CallAck.coming),
                    icon: const Icon(Icons.directions_run, size: 26),
                    label: const Text('جاية'),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white54),
                      minimumSize: const Size(180, 64),
                      textStyle: const TextStyle(
                        fontFamily: Brand.family,
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onPressed: () => onAck(CallAck.busy),
                    icon: const Icon(Icons.do_not_disturb_on_outlined, size: 22),
                    label: const Text('مشغولة'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
