String formatClock(double seconds) {
  if (!seconds.isFinite || seconds < 0) return '0:00';
  final total = seconds.floor();
  final m = total ~/ 60;
  final s = total % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

String formatDurationCn(int seconds) {
  if (seconds <= 0) return '';
  final h = seconds ~/ 3600;
  final m = ((seconds % 3600) / 60).round();
  if (h > 0) return '$h 小时 $m 分钟';
  return '${m < 1 ? 1 : m} 分钟';
}

String greeting([DateTime? now]) {
  final h = (now ?? DateTime.now()).hour;
  if (h < 6) return '夜深了';
  if (h < 12) return '早上好';
  if (h < 14) return '中午好';
  if (h < 18) return '下午好';
  return '晚上好';
}

String initialOf(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return '♪';
  return String.fromCharCode(trimmed.runes.first).toUpperCase();
}

String formatDateIso(DateTime d) {
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '${d.year}-$m-$day';
}

String formatLocalTimestamp([DateTime? now]) {
  final d = now ?? DateTime.now();
  final hh = d.hour.toString().padLeft(2, '0');
  final mm = d.minute.toString().padLeft(2, '0');
  final ss = d.second.toString().padLeft(2, '0');
  return '${formatDateIso(d)} $hh:$mm:$ss';
}

String formatEndTime(dynamic value) {
  if (value == null) return '';
  final s = value.toString().trim();
  if (s.isEmpty) return '';
  int? ts;
  if (value is num) {
    final n = value.toInt();
    ts = n > 1000000000000 ? n : n * 1000;
  } else if (RegExp(r'^\d{10}$').hasMatch(s)) {
    ts = int.parse(s) * 1000;
  } else if (RegExp(r'^\d{13}$').hasMatch(s)) {
    ts = int.parse(s);
  } else {
    return s;
  }
  final d = DateTime.fromMillisecondsSinceEpoch(ts);
  final hh = d.hour.toString().padLeft(2, '0');
  final mm = d.minute.toString().padLeft(2, '0');
  return '${formatDateIso(d)} $hh:$mm';
}
