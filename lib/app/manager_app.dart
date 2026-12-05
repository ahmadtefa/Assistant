import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/client.dart';
import '../core/discovery.dart';
import '../core/format.dart';
import '../core/models.dart';
import 'alert_service.dart';
import 'conversation.dart';
import 'settings.dart';
import 'theme.dart';
import 'widgets.dart';

/// The manager program. It finds the secretary program by itself on the local
/// network, and its bell is one press.
class ManagerApp extends StatefulWidget {
  const ManagerApp({super.key});

  @override
  State<ManagerApp> createState() => _ManagerAppState();
}

class _ManagerAppState extends State<ManagerApp> {
  AppSettings? _settings;
  ManagerClient? _client;
  int _tab = 0;
  String? _shownAck;
  final TextEditingController _composer = TextEditingController();

  static const List<String> _phrases = <String>[
    'القهوة',
    'الملف',
    'اتصال',
    'تعالي',
    'تمام',
  ];

  @override
  void initState() {
    super.initState();
    _boot();
  }

  @override
  void dispose() {
    _composer.dispose();
    _client?.stop();
    super.dispose();
  }

  Future<void> _boot() async {
    await AlertService.setWindowTitle('مدير كيان');
    final AppSettings settings = await AppSettings.load();
    final ManagerClient client = ManagerClient(
      deviceId: settings.deviceId,
      name: settings.name,
      device: Platform.isWindows ? Platform.localHostname : 'أندرويد',
    );
    client.addListener(_onChange);
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _client = client;
    });
    client.start();
  }

  void _onChange() {
    if (!mounted) return;
    setState(() {});
    final CallRequest? call = _client?.myOpenCall;
    if (call != null && call.ack != CallAck.none && _shownAck != call.id) {
      _shownAck = call.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _toast(call.ack == CallAck.coming
            ? 'السكرتيرة ردت: جاية'
            : 'السكرتيرة ردت: مشغولة');
      });
    }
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
    final String secretaryName = client.state?.secretaryName ?? 'السكرتيرة';
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Text('مدير كيان'),
            Text(
              secretaryName,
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
            label: _phaseLabel(client.phase),
            color: _phaseColor(client.phase),
          ),
          IconButton(
            tooltip: 'اسمي',
            onPressed: () => _editName(client),
            icon: const Icon(Icons.badge_outlined),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: <Widget>[
          _home(client),
          _messagesTab(client),
          _tasks(client),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (int i) => setState(() => _tab = i),
        destinations: <Widget>[
          const NavigationDestination(
            icon: Icon(Icons.notifications_active_outlined),
            selectedIcon: Icon(Icons.notifications_active),
            label: 'الجرس',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: client.myUnread > 0,
              label: Text('${client.myUnread}'),
              child: const Icon(Icons.chat_bubble_outline),
            ),
            label: 'الرسائل',
          ),
          const NavigationDestination(
            icon: Icon(Icons.checklist_outlined),
            selectedIcon: Icon(Icons.checklist),
            label: 'المهام',
          ),
        ],
      ),
    );
  }

  String _phaseLabel(String phase) {
    switch (phase) {
      case 'online':
        return 'متوصل';
      case 'connecting':
        return 'بيتوصل...';
      case 'blocked':
        return 'الجهاز موقوف';
      default:
        return 'الاتصال مقطوع';
    }
  }

  Color _phaseColor(String phase) {
    switch (phase) {
      case 'online':
        return Brand.green;
      case 'connecting':
        return Brand.amber;
      case 'blocked':
        return Brand.danger;
      default:
        return Brand.mute;
    }
  }

  // ------------------------------------------------------------------ home

  Widget _home(ManagerClient client) {
    final ServerState? state = client.state;
    final CallRequest? call = client.myOpenCall;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        if (client.phase != 'online')
          SectionCard(
            child: Row(
              children: <Widget>[
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    client.blocked
                        ? 'السكرتيرة موقفة الجهاز ده. كلمها تفكّه من شاشتها.'
                        : 'الاتصال مقطوع. البرنامج بيدور على أي جهاز على '
                            'الشبكة الداخلية... أول ما يلاقي واحد هيتوصل بيه '
                            'لوحده.',
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
              ],
            ),
          ),
        if (client.phase != 'online') const SizedBox(height: 16),
        if (state != null)
          SectionCard(
            child: Row(
              children: <Widget>[
                const Text(
                  'حالة السكرتيرة',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                ConnectionPill(
                  label: secretaryStatusLabels[state.status] ?? '',
                  color: statusColor(state.status.name),
                ),
              ],
            ),
          ),
        if (client.servers.length > 1) ...<Widget>[
          const SizedBox(height: 16),
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  'السكرتيرات اللي على الشبكة',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: client.servers
                      .map(
                        (DiscoveredServer s) => ChoiceChip(
                          label: Text(s.secretaryName.isEmpty
                              ? s.name
                              : s.secretaryName),
                          selected: client.serverId == s.id,
                          onSelected: (_) => client.connectTo(s),
                        ),
                      )
                      .toList(),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 20),
        _bell(client),
        const SizedBox(height: 20),
        if (call != null)
          SectionCard(
            child: Column(
              children: <Widget>[
                Text(
                  call.ack == CallAck.none
                      ? 'تم الاستدعاء، مستني رد السكرتيرة'
                      : call.ack == CallAck.coming
                          ? 'السكرتيرة ردت: جاية'
                          : 'السكرتيرة ردت: مشغولة',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: call.ack == CallAck.none
                        ? Brand.navy
                        : call.ack == CallAck.coming
                            ? Brand.green
                            : Brand.amber,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'الاستدعاء ${fmtWhen(call.at)}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: Brand.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 16),
        const SectionCard(
          child: Text(
            'زرار الجرس بيوصل للسكرتيرة على طول، واسمك بيظهر على شاشتها. '
            'الشغل كله على الشبكة الداخلية من غير إنترنت.',
            style: TextStyle(fontSize: 13, color: Brand.textSecondary),
          ),
        ),
      ],
    );
  }

  Widget _bell(ManagerClient client) {
    final bool enabled = client.online;
    return Center(
      child: Column(
        children: <Widget>[
          GestureDetector(
            onTap: enabled
                ? () {
                    client.placeCall();
                    _toast('تم الاستدعاء، اسمك ظهر على شاشة السكرتيرة');
                  }
                : null,
            child: Container(
              width: 230,
              height: 230,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                  colors: enabled
                      ? const <Color>[Color(0xFFE53935), Color(0xFFB71C1C)]
                      : const <Color>[Color(0xFF9AA3AF), Color(0xFF6B7280)],
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: (enabled ? Brand.danger : Brand.mute)
                        .withValues(alpha: 0.35),
                    blurRadius: 26,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: const Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(
                    Icons.notifications_active,
                    size: 86,
                    color: Colors.white,
                  ),
                  SizedBox(height: 6),
                  Text(
                    'استدعاء',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            enabled ? 'اضغط مرة واحدة' : 'مستني الاتصال',
            style: const TextStyle(fontSize: 13, color: Brand.textSecondary),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------- messages

  Widget _messagesTab(ManagerClient client) {
    final List<Device> devices = client.otherDevices;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        if (client.phase != 'online') ...<Widget>[
          const SectionCard(
            child: Text(
              'الاتصال مقطوع. البرنامج بيدور على أي جهاز على الشبكة الداخلية، '
              'وأول ما يلاقي واحد هيتوصل بيه لوحده.',
              style: TextStyle(fontSize: 13.5, color: Brand.danger),
            ),
          ),
          const SizedBox(height: 10),
        ],
        Card(
          child: ListTile(
            leading: const CircleAvatar(
              backgroundColor: Brand.soft,
              child: Icon(Icons.campaign_outlined, color: Brand.navy),
            ),
            title: const Text(
              'إعلانات عامة',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: const Text('بتوصل لكل الأجهزة، ومحدش يرد جواها'),
            trailing: _unreadBadge(client.unreadAnnouncements),
            onTap: () => _openAnnouncements(client),
          ),
        ),
        const SizedBox(height: 10),
        if (devices.isEmpty)
          const EmptyHint(
            icon: Icons.wifi_tethering,
            title: 'مفيش أجهزة على الشبكة',
            hint: 'افتح البرنامج على جهاز تاني على نفس الشبكة الداخلية. '
                'الأجهزة بتلاقي بعضها لوحدها، من غير أي عنوان أو إعداد.',
          )
        else
          for (final Device d in devices)
            Card(
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: Brand.soft,
                  child: Icon(
                    d.isSecretary ? Icons.badge_outlined : Icons.person_outline,
                    color: Brand.navy,
                  ),
                ),
                title: Text(
                  d.name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  d.isSecretary
                      ? 'السكرتيرة'
                      : (client.isOnline(d.id) ? 'متوصل' : 'مش متوصل دلوقتي'),
                ),
                trailing: _unreadBadge(client.unreadWith(d.id)),
                onTap: () => _openConversation(client, d),
              ),
            ),
      ],
    );
  }

  Widget _unreadBadge(int count) {
    if (count <= 0) {
      return const Icon(Icons.chevron_left, color: Brand.mute);
    }
    return Badge(
      label: Text('$count'),
      child: const Icon(Icons.chevron_left, color: Brand.mute),
    );
  }

  void _openConversation(ManagerClient client, Device other) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => ConversationScreen(
          title: other.name,
          subtitle: other.isSecretary ? 'السكرتيرة' : 'جهاز على الشبكة',
          listenable: client,
          messages: () => client.messagesWith(other.id),
          selfId: client.deviceId,
          online: client.online,
          onOpen: () =>
              client.markRead(conversationIdFor(client.deviceId, other.id)),
          onSend: (String text) => client.sendTo(other.id, text: text),
          onAttach: () => _attachTo(client, other.id),
          onOpenFile: (ChatMessage m) => _download(client, m),
          phrases: _phrases,
          hint: 'اكتب رسالة لـ ${other.name}...',
        ),
      ),
    );
  }

  void _openAnnouncements(ManagerClient client) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => ConversationScreen(
          title: 'إعلانات عامة',
          subtitle: 'بتوصل لكل الأجهزة',
          listenable: client,
          messages: () => client.announcements,
          selfId: client.deviceId,
          online: client.online,
          showSenderNames: true,
          onOpen: () => client.markRead(announcementsId),
          onSend: (String text) => client.announce(text: text),
          onOpenFile: (ChatMessage m) => _download(client, m),
          hint: 'اكتب إعلان لكل الأجهزة...',
        ),
      ),
    );
  }

  Future<void> _attachTo(ManagerClient client, String toId) async {
    if (!client.online) {
      _toast('الاتصال مقطوع. جرب تاني أول ما يرجع.');
      return;
    }
    final List<PlatformFile> picked = await FilePicker.pickFiles();
    if (picked.isEmpty) return;
    final PlatformFile file = picked.first;
    final String? path = file.path;
    if (path == null) return;
    final String mime = file.extension == null || file.extension!.isEmpty
        ? 'application/octet-stream'
        : 'application/${file.extension}';
    final Map<String, dynamic>? uploaded = await client.uploadFile(
      path: path,
      name: file.name,
      mime: mime,
    );
    if (uploaded == null) {
      _toast('الملف مش اتبعت. اتأكد إن الاتصال شغال وجرب تاني.');
      return;
    }
    await client.sendTo(
      toId,
      text: '',
      fileId: uploaded['id'] as String?,
      fileName: uploaded['name'] as String?,
      fileMime: uploaded['mime'] as String?,
      fileSize: (uploaded['size'] as num?)?.toInt(),
    );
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
    _toast(saved == null
        ? 'الملف مش اتنزل. جرب تاني، ولو المشكلة فضلت اتأكد إن الاتصال شغال.'
        : 'الملف اتحفظ في: $saved');
  }

  // ----------------------------------------------------------------- tasks

  Widget _tasks(ManagerClient client) {
    final List<WorkTask> tasks = client.myTasks.reversed.toList();
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: Row(
            children: <Widget>[
              const Expanded(
                child: Text(
                  'مهامك للسكرتيرة',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
              ),
              FilledButton.icon(
                onPressed: () => _addTask(client),
                icon: const Icon(Icons.add, size: 20),
                label: const Text('مهمة جديدة'),
              ),
            ],
          ),
        ),
        Expanded(
          child: tasks.isEmpty
              ? const EmptyHint(
                  icon: Icons.checklist,
                  title: 'مفيش مهام',
                  hint: 'اكتب المهمة وموعدها. السكرتيرة بتعلّمها خلصت لما تخلص.',
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: tasks.length,
                  separatorBuilder: (BuildContext c, int i) =>
                      const SizedBox(height: 10),
                  itemBuilder: (BuildContext c, int i) {
                    final WorkTask t = tasks[i];
                    final bool overdue = !t.isDone && isOverdue(t.dueAt);
                    return SectionCard(
                      child: Row(
                        children: <Widget>[
                          Icon(
                            t.isDone
                                ? Icons.check_circle
                                : Icons.radio_button_unchecked,
                            color: t.isDone ? Brand.green : Brand.mute,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  t.title,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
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
                                Text(
                                  t.isDone
                                      ? 'خلصت ${fmtWhen(t.doneAt)}'
                                      : t.dueAt == null
                                          ? 'من غير موعد'
                                          : fmtDue(t.dueAt),
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: t.isDone
                                        ? Brand.green
                                        : overdue
                                            ? Brand.danger
                                            : Brand.textSecondary,
                                    fontWeight: overdue
                                        ? FontWeight.w700
                                        : FontWeight.w400,
                                  ),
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
      ],
    );
  }

  Future<void> _addTask(ManagerClient client) async {
    final TextEditingController title = TextEditingController();
    final TextEditingController details = TextEditingController();
    DateTime? due;
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setLocal) {
            return AlertDialog(
              title: const Text('مهمة للسكرتيرة'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    TextField(
                      controller: title,
                      autofocus: true,
                      decoration: const InputDecoration(labelText: 'المهمة'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: details,
                      decoration: const InputDecoration(labelText: 'تفاصيل'),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final DateTime? d = await showDatePicker(
                                context: ctx,
                                initialDate:
                                    due ?? DateTime.now(),
                                firstDate: DateTime.now()
                                    .subtract(const Duration(days: 1)),
                                lastDate: DateTime.now()
                                    .add(const Duration(days: 730)),
                              );
                              if (d == null) return;
                              setLocal(() => due = DateTime(
                                    d.year,
                                    d.month,
                                    d.day,
                                    due?.hour ?? 10,
                                    due?.minute ?? 0,
                                  ));
                            },
                            icon: const Icon(Icons.calendar_today, size: 18),
                            label: Text(
                              due == null ? 'الموعد' : fmtDate(due!.toIso8601String()),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final TimeOfDay? t = await showTimePicker(
                                context: ctx,
                                initialTime: due == null
                                    ? const TimeOfDay(hour: 10, minute: 0)
                                    : TimeOfDay.fromDateTime(due!),
                              );
                              if (t == null) return;
                              final DateTime base = due ?? DateTime.now();
                              setLocal(() => due = DateTime(
                                    base.year,
                                    base.month,
                                    base.day,
                                    t.hour,
                                    t.minute,
                                  ));
                            },
                            icon: const Icon(Icons.schedule, size: 18),
                            label: Text(
                              due == null
                                  ? 'الساعة'
                                  : fmtTime(due!.toIso8601String()),
                            ),
                          ),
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
                  onPressed: () {
                    if (title.text.trim().isEmpty) return;
                    client.createTask(
                      title: title.text,
                      details: details.text,
                      dueAt: due?.toIso8601String(),
                    );
                    Navigator.of(ctx).pop();
                  },
                  child: const Text('إرسال'),
                ),
              ],
            );
          },
        );
      },
    );
    title.dispose();
    details.dispose();
  }

  Future<void> _editName(ManagerClient client) async {
    final TextEditingController c = TextEditingController(text: client.name);
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('اسمك عند السكرتيرة'),
        content: TextField(controller: c, autofocus: true),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              final String name = c.text.trim();
              client.setName(name);
              final AppSettings? s = _settings;
              if (s != null && name.isNotEmpty) {
                s.name = name;
                s.save();
              }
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
