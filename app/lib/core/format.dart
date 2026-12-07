import 'package:intl/intl.dart';

import 'i18n.dart';

final _rs = NumberFormat.decimalPattern('en');
String rs(num? v) => v == null ? '—' : 'Rs. ${_rs.format(v)}';

/// Locale for dates (Urdu names need initializeDateFormatting(), called in main).
String _loc() => AppLang.isUrdu ? 'ur' : 'en';
String whenText(DateTime? d) {
  if (d == null) return tr('Not scheduled', 'وقت طے نہیں');
  final l = d.toLocal();
  if (!AppLang.isUrdu) return DateFormat('EEE d MMM, h:mm a', 'en').format(l);
  // Urdu day/month names; time with صبح/دوپہر/شام, kept left-to-right inside the sentence.
  final part = l.hour < 12 ? 'صبح' : (l.hour < 16 ? 'دوپہر' : (l.hour < 19 ? 'شام' : 'رات'));
  return '${DateFormat('EEE d MMM', 'ur').format(l)}، $part \u200E${DateFormat('h:mm', 'en').format(l)}\u200F';
}
String dateOnly(DateTime? d) => d == null ? '—' : DateFormat('d MMM yyyy', _loc()).format(d.toLocal());
String ago(DateTime? d) {
  if (d == null) return '';
  final diff = DateTime.now().difference(d);
  if (diff.inMinutes < 1) return tr('just now', 'ابھی ابھی');
  if (diff.inMinutes < 60) return tr('${diff.inMinutes} min ago', '${diff.inMinutes} منٹ پہلے');
  if (diff.inHours < 24) return tr('${diff.inHours} h ago', '${diff.inHours} گھنٹے پہلے');
  return tr('${diff.inDays} d ago', '${diff.inDays} دن پہلے');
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
