/// All currency is integer sen (MYR). Display: RM1,234.50
String formatSen(int sen, {bool demoMark = false}) {
  final neg = sen < 0;
  final abs = sen.abs();
  final whole = (abs ~/ 100).toString();
  final buf = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) buf.write(',');
    buf.write(whole[i]);
  }
  final cents = (abs % 100).toString().padLeft(2, '0');
  return '${neg ? '-' : ''}RM$buf.$cents${demoMark ? '*' : ''}';
}

/// UTC -> Asia/Kuala_Lumpur (UTC+8, no DST) display.
DateTime toMy(DateTime utc) => utc.toUtc().add(const Duration(hours: 8));

String formatMyDate(DateTime utc, {bool time = false}) {
  final d = toMy(utc);
  const m = ['Jan', 'Feb', 'Mac', 'Apr', 'Mei', 'Jun', 'Jul', 'Ogo', 'Sep', 'Okt', 'Nov', 'Dis'];
  final base = '${d.day} ${m[d.month - 1]} ${d.year}';
  if (!time) return base;
  return '$base, ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}
