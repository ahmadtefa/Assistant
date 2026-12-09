import 'models.dart';

/// Small Arabic date and time formatters.
///
/// Written by hand so the programs do not depend on locale data being loaded
/// before the first frame.
const List<String> _months = <String>[
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

const List<String> _weekdays = <String>[
  'الاثنين',
  'الثلاثاء',
  'الأربعاء',
  'الخميس',
  'الجمعة',
  'السبت',
  'الأحد',
];

String two(int n) => n.toString().padLeft(2, '0');

/// A message that waited more than half an hour before it went out says so,
/// with the real time it left, so it never looks as if it arrived on time.
const Duration lateSendAfter = Duration(minutes: 30);

bool wasSentLate(ChatMessage m) {
  final DateTime? queued = DateTime.tryParse(m.queuedAt ?? '');
  final DateTime? sent = DateTime.tryParse(m.at);
  if (queued == null || sent == null) return false;
  return sent.difference(queued) > lateSendAfter;
}

String fmtTime(String? iso) {
  final DateTime? d = iso == null ? null : DateTime.tryParse(iso)?.toLocal();
  if (d == null) return '';
  final int h12 = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final String suffix = d.hour < 12 ? 'ص' : 'م';
  return '$h12:${two(d.minute)} $suffix';
}

String fmtDate(String? iso) {
  final DateTime? d = iso == null ? null : DateTime.tryParse(iso)?.toLocal();
  if (d == null) return '';
  return '${d.day} ${_months[d.month - 1]} ${d.year}';
}

String fmtDateTime(String? iso) {
  if (iso == null) return '';
  final DateTime? d = DateTime.tryParse(iso)?.toLocal();
  if (d == null) return '';
  return '${fmtDate(iso)} - ${fmtTime(iso)}';
}

String fmtWeekday(String? iso) {
  final DateTime? d = iso == null ? null : DateTime.tryParse(iso)?.toLocal();
  if (d == null) return '';
  return _weekdays[d.weekday - 1];
}

/// A count with the right Arabic word: 1, 2, 3-10, and 11 and up each take a
/// different form, so the number is never left next to the wrong one.
String counted(int n, String one, String two, String few, String many) {
  if (n == 1) return one;
  if (n == 2) return two;
  if (n >= 3 && n <= 10) return few;
  return many;
}

/// "دقيقة واحدة", "دقيقتين", "5 دقايق", "25 دقيقة".
String fmtDuration(int minutes) => counted(
  minutes,
  'دقيقة واحدة',
  'دقيقتين',
  '$minutes دقايق',
  '$minutes دقيقة',
);

/// "جهاز واحد", "جهازين", "3 أجهزة".
String fmtDeviceCount(int n) =>
    counted(n, 'جهاز واحد', 'جهازين', '$n أجهزة', '$n جهاز');

/// "دلوقتي", "من 5 دقايق", "امبارح 3:20 م".
String fmtWhen(String? iso) {
  final DateTime? d = iso == null ? null : DateTime.tryParse(iso)?.toLocal();
  if (d == null) return '';
  final DateTime now = DateTime.now();
  final Duration diff = now.difference(d);
  if (diff.inMinutes < 1) return 'دلوقتي';
  if (diff.inMinutes < 60) {
    return counted(
      diff.inMinutes,
      'من دقيقة',
      'من دقيقتين',
      'من ${diff.inMinutes} دقايق',
      'من ${diff.inMinutes} دقيقة',
    );
  }
  final DateTime today = DateTime(now.year, now.month, now.day);
  final DateTime day = DateTime(d.year, d.month, d.day);
  final int days = today.difference(day).inDays;
  if (days == 0) return 'النهاردة ${fmtTime(iso)}';
  if (days == 1) return 'امبارح ${fmtTime(iso)}';
  if (days < 7) return '${fmtWeekday(iso)} ${fmtTime(iso)}';
  return fmtDateTime(iso);
}

/// "287.5 كيلوبايت", "2.3 ميجا".
String fmtSize(int? bytes) {
  if (bytes == null || bytes <= 0) return '';
  if (bytes < 1024) return '$bytes بايت';
  if (bytes < 1024 * 1024) {
    final double kb = bytes / 1024;
    return '${kb.toStringAsFixed(kb < 10 ? 1 : 0)} كيلوبايت';
  }
  final double mb = bytes / (1024 * 1024);
  return '${mb.toStringAsFixed(1)} ميجا';
}

/// Clock time for a due date, or empty when there is none.
String fmtDue(String? iso) => iso == null ? 'من غير موعد' : fmtDateTime(iso);

bool isOverdue(String? iso) {
  if (iso == null) return false;
  final DateTime? d = DateTime.tryParse(iso)?.toLocal();
  if (d == null) return false;
  return d.isBefore(DateTime.now());
}

bool isToday(String? iso) {
  if (iso == null) return false;
  final DateTime? d = DateTime.tryParse(iso)?.toLocal();
  if (d == null) return false;
  final DateTime now = DateTime.now();
  return d.year == now.year && d.month == now.month && d.day == now.day;
}
