import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';
import 'views.dart';

/// What the phone itself must allow before the bell or the message sound can
/// reach the secretary. A refused permission is not a program error: it is a
/// setting on the device, and the program says so in plain words.
class DevicePermissions {
  const DevicePermissions({
    required this.notifications,
    required this.fullScreen,
    required this.battery,
  });

  final bool notifications;
  final bool fullScreen;
  final bool battery;

  bool get allGood => notifications && fullScreen && battery;

  bool sameAs(DevicePermissions? other) =>
      other != null &&
      other.notifications == notifications &&
      other.fullScreen == fullScreen &&
      other.battery == battery;

  /// Windows has no such permissions, so nothing is ever blocked there.
  static const DevicePermissions fine = DevicePermissions(
    notifications: true,
    fullScreen: true,
    battery: true,
  );
}

/// The bridge to the phone's own settings screens.
class PermissionsBridge {
  static const MethodChannel _channel = MethodChannel('kayan/permissions');

  static Future<DevicePermissions> status() async {
    try {
      final Map<Object?, Object?>? r =
          await _channel.invokeMapMethod<Object?, Object?>('status');
      if (r == null) return DevicePermissions.fine;
      return DevicePermissions(
        notifications: r['notifications'] == true,
        fullScreen: r['fullScreen'] == true,
        battery: r['battery'] == true,
      );
    } catch (_) {
      return DevicePermissions.fine;
    }
  }

  static Future<void> askNotifications() => _invoke('askNotifications');

  static Future<void> openNotificationSettings() =>
      _invoke('openNotificationSettings');

  static Future<void> openFullScreenSettings() =>
      _invoke('openFullScreenSettings');

  static Future<void> askBattery() => _invoke('askBattery');

  static Future<void> _invoke(String method) async {
    try {
      await _channel.invokeMethod<void>(method);
    } catch (_) {}
  }
}

/// A bar that stays inside the program while notifications are refused, so
/// nobody wonders why the bell is silent.
class PermissionsWarning extends StatelessWidget {
  const PermissionsWarning({super.key, required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Brand.dangerSoft,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Row(
            children: <Widget>[
              const Icon(Icons.notifications_off_outlined,
                  size: 20, color: Brand.danger),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'الصوت مقفول على الجهاز ده، فالجرس مش هيوصل. '
                  'الإعدادات، وبعدها الإشعارات، وبعدها الصوت.',
                  style: TextStyle(fontSize: 13, color: Brand.danger),
                ),
              ),
              TextButton(
                onPressed: onOpen,
                child: const Text('افتح'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The first screen on a new phone: three device settings that the bell and
/// the message sound depend on, each with the one button that fixes it.
class PermissionsScreen extends StatefulWidget {
  const PermissionsScreen({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  State<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends State<PermissionsScreen> {
  DevicePermissions? _p;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final DevicePermissions p = await PermissionsBridge.status();
    if (!mounted) return;
    setState(() => _p = p);
  }

  Future<void> _act(Future<void> Function() action) async {
    await action();
    // The user comes back from the phone's settings screen; re-reading the
    // real state is the only honest way to know what they allowed.
    await Future<void>.delayed(const Duration(milliseconds: 400));
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final DevicePermissions p = _p ?? DevicePermissions.fine;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
          children: <Widget>[
            const Text(
              'قبل ما نبدأ',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: Brand.navy,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'تلات إعدادات في الموبايل لازم تسمح بها عشان الجرس وصوت الرسالة '
              'يوصلوا. كل واحدة ليها زرار واحد.',
              style: TextStyle(fontSize: 14, color: Brand.textSecondary),
            ),
            const SizedBox(height: 18),
            _PermissionRow(
              icon: Icons.notifications_active_outlined,
              title: 'الإشعارات',
              subtitle: 'من غيرها الجرس مش هيوصلك خالص.',
              allowed: p.notifications,
              actionLabel: p.notifications ? 'مفتوحة' : 'اسمح بالإشعارات',
              onTap: p.notifications
                  ? null
                  : () => _act(PermissionsBridge.askNotifications),
              onOpenSettings: p.notifications
                  ? null
                  : () => _act(PermissionsBridge.openNotificationSettings),
            ),
            const SizedBox(height: 12),
            _PermissionRow(
              icon: Icons.fullscreen,
              title: 'الاستدعاء بملء الشاشة',
              subtitle: 'عشان شاشة الاستدعاء تظهر فوق أي برنامج مفتوح.',
              allowed: p.fullScreen,
              actionLabel: p.fullScreen ? 'مفتوح' : 'افتح الإعداد',
              onTap: p.fullScreen
                  ? null
                  : () => _act(PermissionsBridge.openFullScreenSettings),
            ),
            const SizedBox(height: 12),
            _PermissionRow(
              icon: Icons.battery_saver_outlined,
              title: 'البطارية',
              subtitle: 'التطبيق من غير تقييد، عشان الاتصال ما يتقطعش '
                  'والجهاز ساكن.',
              allowed: p.battery,
              actionLabel: p.battery ? 'مفتوح' : 'غير التقييد',
              onTap: p.battery ? null : () => _act(PermissionsBridge.askBattery),
            ),
            const SizedBox(height: 22),
            FilledButton(
              onPressed: widget.onDone,
              child: const Text('تمام'),
            ),
            const SizedBox(height: 10),
            const Text(
              'تقدر ترجع للشاشة دي من الإعدادات في أي وقت.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Brand.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _PermissionRow extends StatelessWidget {
  const _PermissionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.allowed,
    required this.actionLabel,
    this.onTap,
    this.onOpenSettings,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool allowed;
  final String actionLabel;
  final VoidCallback? onTap;
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: allowed ? Brand.greenSoft : const Color(0xFFE3E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: 22, color: Brand.navy),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Brand.navy,
                  ),
                ),
              ),
              StatusChip(
                text: allowed ? 'مسموح' : 'مقفول',
                color: allowed ? Brand.green : Brand.danger,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            style: const TextStyle(fontSize: 13, color: Brand.textSecondary),
          ),
          if (!allowed) ...<Widget>[
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                FilledButton(
                  onPressed: onTap,
                  child: Text(actionLabel),
                ),
                if (onOpenSettings != null) ...<Widget>[
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: onOpenSettings,
                    child: const Text('إعدادات النظام'),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}
