import 'package:intl/intl.dart';

final _rs = NumberFormat.decimalPattern('en');
String rs(num? v) => v == null ? '—' : 'Rs. ${_rs.format(v)}';

String whenText(DateTime? d) => d == null ? 'Not scheduled' : DateFormat('EEE d MMM, h:mm a').format(d.toLocal());
String dateOnly(DateTime? d) => d == null ? '—' : DateFormat('d MMM yyyy').format(d.toLocal());
String ago(DateTime? d) {
  if (d == null) return '';
  final diff = DateTime.now().difference(d);
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} h ago';
  return '${diff.inDays} d ago';
}

DateTime? parseDt(dynamic v) => v == null ? null : DateTime.tryParse(v.toString());

/// Lead-fee slabs. Mirrors internal.lead_fee_for() on the server; display only.
int leadFeeFor(int rate) => rate <= 1500 ? 350 : (rate <= 2500 ? 600 : 1000);

/// Accepts 03001234567 / 3001234567 / +923001234567 / 923001234567 → +923001234567. Null if invalid.
String? normalizePkMobile(String input) {
  var d = input.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.startsWith('0092')) d = d.substring(4);
  if (d.startsWith('92')) d = d.substring(2);
  if (d.startsWith('0')) d = d.substring(1);
  if (!RegExp(r'^3\d{9}$').hasMatch(d)) return null;
  return '+92$d';
}
