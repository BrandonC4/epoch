import 'package:intl/intl.dart';

final _whole = NumberFormat('#,##0', 'en_US');
final _one = NumberFormat('#,##0.0', 'en_US');

/// Amounts are floored: showing 60 when the player has 59.8 would invite a refused purchase.
String amount(num v) {
  final a = v.abs();
  if (a >= 1e9) return '${((v / 1e7).truncate() / 100).toStringAsFixed(2)}B';
  if (a >= 1e6) return '${((v / 1e4).truncate() / 100).toStringAsFixed(2)}M';
  return _whole.format(v < 0 ? v.ceil() : v.floor());
}

String rate(num v) {
  final a = v.abs();
  final body = a >= 1e6 ? amount(a) : (a < 100 && a % 1 != 0 ? _one.format(a) : _whole.format(a.round()));
  return v == 0 ? '0' : '${v > 0 ? '+' : '\u2212'}$body';
}

String plain(num v) => v % 1 == 0 ? _whole.format(v) : _one.format(v);

String percent(num ratio) => '${(ratio * 100).floor()}%';

String duration(Duration d) {
  if (d.isNegative) d = Duration.zero;
  final s = d.inSeconds;
  if (s < 60) return '${s}s';
  if (s < 3600) return s % 60 == 0 ? '${d.inMinutes}m' : '${d.inMinutes}m ${s % 60}s';
  if (s < 86400) return d.inMinutes % 60 == 0 ? '${d.inHours}h' : '${d.inHours}h ${d.inMinutes % 60}m';
  return d.inHours % 24 == 0 ? '${d.inDays}d' : '${d.inDays}d ${d.inHours % 24}h';
}

String ago(DateTime at, DateTime now) {
  final d = now.difference(at);
  if (d.inMinutes < 1) return 'now';
  if (d.inHours < 1) return '${d.inMinutes}m';
  if (d.inDays < 1) return '${d.inHours}h';
  if (d.inDays < 7) return '${d.inDays}d';
  return DateFormat(at.year == now.year ? 'd MMM' : 'd MMM y').format(at.toLocal());
}

String date(DateTime at) => DateFormat('d MMMM y').format(at.toLocal());
String dateTime(DateTime at) => DateFormat('d MMM y, HH:mm').format(at.toLocal());

String count(int n, String one, [String? many]) => '${_whole.format(n)} ${n == 1 ? one : many ?? '${one}s'}';

/// Counts beside an action: 999, 1.2K, 34K, 1.1M.
String compact(int n) {
  String short(double v, String unit) => '${v < 10 ? (v * 10).floor() / 10 : v.floor()}'.replaceAll(RegExp(r'\.0$'), '') + unit;
  return n < 1000 ? '$n' : n < 1000000 ? short(n / 1000, 'K') : short(n / 1000000, 'M');
}
