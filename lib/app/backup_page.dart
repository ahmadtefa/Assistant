import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/backup.dart';
import 'settings.dart';
import 'theme.dart';
import 'widgets.dart';

/// Backup and restore, on the machine that holds the data.
///
/// One button writes one zip that can be put on a flash drive, one folder is
/// where the daily copies go (and it can be a folder on the network), and a
/// restore only happens after the owner types the word.
class BackupPage extends StatefulWidget {
  const BackupPage({
    super.key,
    required this.dataDir,
    required this.settings,
    required this.onRestored,
  });

  final Directory dataDir;
  final AppSettings settings;

  /// Called after a restore, so the program can reload what it has in memory.
  final Future<void> Function() onRestored;

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  Directory? _folder;
  List<File> _backups = <File>[];
  bool _busy = false;
  String? _note;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final Directory folder = await BackupService.folder(
      widget.dataDir,
      chosen: widget.settings.backupFolder,
    );
    final List<File> list = await BackupService.list(folder);
    if (!mounted) return;
    setState(() {
      _folder = folder;
      _backups = list;
    });
  }

  Future<void> _make() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _note = null;
    });
    try {
      final Directory folder =
          _folder ??
          await BackupService.folder(
            widget.dataDir,
            chosen: widget.settings.backupFolder,
          );
      final File out = await BackupService.make(widget.dataDir, folder);
      final int size = await out.length();
      if (!mounted) return;
      setState(() {
        _note =
            'تمت النسخة: ${out.uri.pathSegments.last} '
            '(${(size / 1024).round()} كيلوبايت)';
      });
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _note = 'النسخة ما تمتش. السبب: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changeFolder() async {
    String? picked;
    try {
      picked = await FilePicker.getDirectoryPath(
        dialogTitle: 'مكان النسخ الاحتياطية',
      );
    } catch (_) {}
    if (picked == null || picked.trim().isEmpty) return;
    widget.settings.backupFolder = picked;
    await widget.settings.save();
    await _load();
  }

  Future<void> _restore(File backup) async {
    final bool? ok = await _confirmRestore(backup);
    if (ok != true) return;
    setState(() {
      _busy = true;
      _note = null;
    });
    try {
      await BackupService.restore(backup, widget.dataDir);
      await widget.onRestored();
      if (!mounted) return;
      setState(() => _note = 'تم الاسترجاع من ${backup.uri.pathSegments.last}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _note = 'الاسترجاع ما تمش. السبب: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// A restore replaces everything, so it needs the owner to type the word.
  Future<bool?> _confirmRestore(File backup) {
    final TextEditingController c = TextEditingController();
    return showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('استرجاع النسخة'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'هيتم استبدال كل اللي على الجهاز ده بملف '
              '${backup.uri.pathSegments.last}، ومفيش رجوع بعد كده.',
              style: const TextStyle(fontSize: 14),
            ),
            const SizedBox(height: 8),
            const Text(
              'اكتب كلمة «استرجاع» عشان نكمل.',
              style: TextStyle(fontSize: 13, color: Brand.textSecondary),
            ),
            const SizedBox(height: 10),
            TextField(controller: c, autofocus: true),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(c.text.trim() == 'استرجاع'),
            child: const Text('استرجع'),
          ),
        ],
      ),
    );
  }

  String _when(File f) {
    final String name = f.uri.pathSegments.last;
    final String stamp = name
        .replaceFirst('kayan-backup-', '')
        .replaceFirst('.zip', '');
    // 2026-12-06-031500
    if (stamp.length < 15) return stamp;
    return '${stamp.substring(0, 10)} · ${stamp.substring(11, 13)}:'
        '${stamp.substring(13, 15)}';
  }

  @override
  Widget build(BuildContext context) {
    final Directory? folder = _folder;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
      children: <Widget>[
        const Text(
          'النسخ الاحتياطي',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: Brand.navy,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'نسخة كل يوم الساعة 3 الفجر، وبيتحفظ آخر 7. تقدر تعمل نسخة في أي '
          'وقت، والملف الواحد تقدر تحطه على فلاشة أو مجلد على الشبكة.',
          style: TextStyle(fontSize: 13, color: Brand.textSecondary),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Brand.hair),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'مكان النسخ',
                style: TextStyle(fontSize: 13, color: Brand.textSecondary),
              ),
              const SizedBox(height: 4),
              // A path is written left to right even inside an Arabic screen.
              Directionality(
                textDirection: TextDirection.ltr,
                child: SelectableText(
                  folder?.path ?? '...',
                  textAlign: TextAlign.left,
                  style: const TextStyle(fontSize: 13, color: Brand.navy),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  FilledButton.icon(
                    onPressed: _busy ? null : _make,
                    icon: const Icon(Icons.save_outlined, size: 18),
                    label: const Text('اعمل نسخة'),
                  ),
                  const SizedBox(width: 10),
                  TextButton(
                    onPressed: _busy ? null : _changeFolder,
                    child: const Text('غيّر المكان'),
                  ),
                ],
              ),
              if (_note != null) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  _note!,
                  style: const TextStyle(fontSize: 13, color: Brand.navy),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          'آخر النسخ',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: Brand.navy,
          ),
        ),
        const SizedBox(height: 8),
        if (_backups.isEmpty)
          const EmptyHint(
            icon: Icons.inventory_2_outlined,
            title: 'لسه مفيش نسخة',
            hint: 'اضغط «اعمل نسخة» مرة واحدة، وبعدها هتلاقي النسخ هنا.',
          )
        else
          for (final File f in _backups)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Brand.hair),
                ),
                child: Row(
                  children: <Widget>[
                    const Icon(
                      Icons.archive_outlined,
                      size: 20,
                      color: Brand.navy,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text(
                          _when(f),
                          textAlign: TextAlign.left,
                          style: const TextStyle(
                            fontSize: 14,
                            color: Brand.navy,
                          ),
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _busy ? null : () => _restore(f),
                      child: const Text('استرجع'),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

/// Shown instead of the program when the state file is damaged: the owner
/// chooses between the newest backup and an empty office, knowingly.
class RecoveryScreen extends StatefulWidget {
  const RecoveryScreen({
    super.key,
    required this.dataDir,
    required this.brokenPath,
    required this.settings,
    required this.onDone,
  });

  final Directory dataDir;
  final String brokenPath;
  final AppSettings settings;

  /// Called when the office is ready to open: after a restore or on a fresh
  /// start.
  final Future<void> Function() onDone;

  @override
  State<RecoveryScreen> createState() => _RecoveryScreenState();
}

class _RecoveryScreenState extends State<RecoveryScreen> {
  File? _newest;
  bool _busy = false;
  String? _note;

  @override
  void initState() {
    super.initState();
    _find();
  }

  Future<void> _find() async {
    final Directory folder = await BackupService.folder(
      widget.dataDir,
      chosen: widget.settings.backupFolder,
    );
    final File? newest = await BackupService.newest(folder);
    if (!mounted) return;
    setState(() => _newest = newest);
  }

  Future<void> _restore() async {
    final File? f = _newest;
    if (f == null) return;
    setState(() {
      _busy = true;
      _note = null;
    });
    try {
      await BackupService.restore(f, widget.dataDir);
      await widget.onDone();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _note = 'الاسترجاع ما تمش. السبب: $e';
      });
    }
  }

  Future<void> _fresh() async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('مكتب فاضي'),
        content: const Text(
          'هيبدأ مكتب فاضي من غير رسائل ولا مديرين. النسخة التالفة محفوظة '
          'على الجهاز، وتقدر ترجع لها بعدين.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('ابدأ فاضي'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    await widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final File? newest = _newest;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 24, 18, 24),
          children: <Widget>[
            const Text(
              'ملف البيانات تالف',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: Brand.danger,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'البرنامج مش هيبدأ مكتب فاضي من غير ما تعرف. النسخة التالفة '
              'محفوظة، وتقدر ترجع أحدث نسخة احتياطية أو تبدأ من الأول.',
              style: TextStyle(fontSize: 14, color: Brand.textSecondary),
            ),
            const SizedBox(height: 12),
            SelectableText(
              widget.brokenPath,
              style: const TextStyle(fontSize: 12, color: Brand.textSecondary),
            ),
            const SizedBox(height: 18),
            if (newest != null) ...<Widget>[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Brand.hair),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'أحدث نسخة احتياطية',
                      style: TextStyle(
                        fontSize: 13,
                        color: Brand.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      newest.uri.pathSegments.last,
                      style: const TextStyle(fontSize: 14, color: Brand.navy),
                    ),
                    const SizedBox(height: 10),
                    FilledButton(
                      onPressed: _busy ? null : _restore,
                      child: const Text('استرجع النسخة دي'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ] else
              const Text(
                'مفيش نسخة احتياطية على الجهاز.',
                style: TextStyle(fontSize: 14, color: Brand.textSecondary),
              ),
            TextButton(
              onPressed: _busy ? null : _fresh,
              child: const Text('ابدأ مكتب فاضي'),
            ),
            if (_note != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(_note!, style: const TextStyle(color: Brand.danger)),
            ],
          ],
        ),
      ),
    );
  }
}
