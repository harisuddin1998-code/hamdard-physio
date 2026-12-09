import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'i18n.dart';

/// Backend RPCs raise short codes; map them to bilingual messages.
const _messages = <String, Bi>{
  'NOT_AUTHENTICATED': ('Please log in again.', 'دوبارہ لاگ ان کریں۔'),
  'FORBIDDEN': ('You are not allowed to do this.', 'آپ کو اس کی اجازت نہیں۔'),
  'NOT_VERIFIED': ('Your profile is awaiting verification.', 'آپ کی پروفائل تصدیق کے مرحلے میں ہے۔'),
  'LEAD_TAKEN': ('Another physiotherapist already accepted this lead.', 'یہ لیڈ کوئی اور قبول کر چکا ہے۔'),
  'LEAD_NOT_IN_AREA': ('This lead is outside your service area.', 'یہ لیڈ آپ کے علاقے سے باہر ہے۔'),
  'INSUFFICIENT_BALANCE': ('Not enough wallet balance. Please top up.', 'والٹ میں رقم کم ہے۔ ری چارج کریں۔'),
  'INVALID_TRANSITION': ('This action is not available at this stage.', 'اس مرحلے پر یہ عمل ممکن نہیں۔'),
  'INVALID_SCHEDULE': ('Choose a future date and time.', 'آنے والی تاریخ اور وقت منتخب کریں۔'),
  'RATE_TOO_LOW': ('Minimum rate is Rs. 500.', 'کم از کم فیس 500 روپے ہے۔'),
  'TOO_EARLY': ('You can end the session only near the scheduled time.', 'سیشن مقررہ وقت کے قریب ہی ختم کیا جا سکتا ہے۔'),
  'TOO_MANY_OPEN_POSTS': ('You already have 3 open requests.', 'آپ کی پہلے ہی 3 درخواستیں کھلی ہیں۔'),
  'INVALID_AREA': ('Please choose an area in the selected city.', 'منتخب شہر کا علاقہ چنیں۔'),
  'AREAS_REQUIRED': ('Select at least one area.', 'کم از کم ایک علاقہ منتخب کریں۔'),
  'CNIC_ALREADY_REGISTERED': ('This CNIC is already registered.', 'یہ شناختی کارڈ پہلے سے رجسٹرڈ ہے۔'),
  'PHONE_USED_BY_PATIENT': ('This number is used by a patient account.', 'یہ نمبر مریض اکاؤنٹ پر استعمال ہو رہا ہے۔'),
  'DUPLICATE_TXN_REFERENCE': ('This transaction ID was already submitted.', 'یہ ٹرانزیکشن آئی ڈی پہلے جمع ہو چکی ہے۔'),
  'INVALID_AMOUNT': ('Top-up must be between Rs. 500 and Rs. 200,000.', 'ری چارج 500 سے 200,000 روپے کے درمیان ہو۔'),
  'ALERT_ALREADY_ANSWERED': ('Already answered. Thank you!', 'جواب پہلے ہی دیا جا چکا ہے۔ شکریہ!'),
  'REASON_REQUIRED': ('Please enter a reason.', 'وجہ درج کریں۔'),
  'NOT_YOUR_PATIENT': ('You can only book repeat sessions with your own patients.', 'صرف اپنے مریضوں کے ساتھ دوبارہ سیشن بک کریں۔'),
  'CANNOT_CANCEL': ('This request can no longer be cancelled.', 'یہ درخواست اب منسوخ نہیں ہو سکتی۔'),
  'NOT_PENDING': ('Already reviewed.', 'پہلے ہی جائزہ لیا جا چکا ہے۔'),
  'ADDRESS_REQUIRED': ('Please enter your full home address.', 'اپنا مکمل گھر کا پتہ لکھیں۔'),
  'GENDER_REQUIRED': ('Please select your gender.', 'اپنی جنس منتخب کریں۔'),
  'CNIC_INVALID': ('Enter a valid 13-digit CNIC number.', 'شناختی کارڈ کا درست 13 ہندسوں کا نمبر لکھیں۔'),
  'CNIC_PHOTO_REQUIRED': ('Please upload a photo of your CNIC.', 'اپنے شناختی کارڈ کی تصویر اپ لوڈ کریں۔'),
  'INVALID_FILE': ('Invalid file. Please upload again.', 'غلط فائل۔ دوبارہ اپ لوڈ کریں۔'),
  'MEDICAL_TOO_LONG': ('Medical history must be under 1,000 characters.', 'میڈیکل ہسٹری 1,000 حروف سے کم ہو۔'),
  'WALLET_NEGATIVE': ('Wallet cannot go below zero.', 'والٹ منفی نہیں ہو سکتا۔'),
};

/// The server sends short codes like OTP_LOCKED:360 (minutes) so the message can follow the app language.
String _authText(String m) {
  final parts = m.split(':');
  final n = parts.length > 1 ? int.tryParse(parts[1]) : null;
  switch (parts[0]) {
    case 'OTP_INVALID':
      return tr('Wrong code. ${n ?? 0} tries left before this number is locked for 6 hours.',
          'کوڈ غلط ہے۔ ${n ?? 0} کوششیں باقی ہیں، پھر یہ نمبر 6 گھنٹے کے لیے بند ہو جائے گا۔');
    case 'OTP_LOCKED':
      final h = ((n ?? 360) / 60).ceil();
      return tr('Too many wrong codes. This number is locked for about $h hour(s). Call the helpline if you need help.',
          'کئی بار غلط کوڈ لگایا گیا۔ یہ نمبر تقریباً $h گھنٹے کے لیے بند ہے۔ مدد کے لیے ہیلپ لائن پر کال کریں۔');
    case 'OTP_WAIT':
      return tr('Please wait ${n ?? 30} seconds before asking for another code.', 'نیا کوڈ مانگنے سے پہلے ${n ?? 30} سیکنڈ انتظار کریں۔');
    case 'OTP_UNAVAILABLE':
      return tr('We could not send the code right now. Please try again in a few minutes.', 'ابھی کوڈ نہیں بھیجا جا سکا۔ چند منٹ بعد دوبارہ کوشش کریں۔');
    case 'NOT_ON_WHATSAPP':
      return tr('This number is not on WhatsApp. Login codes are sent on WhatsApp.', 'یہ نمبر واٹس ایپ پر نہیں ہے۔ لاگ ان کوڈ واٹس ایپ پر بھیجا جاتا ہے۔');
    case 'LOGIN_LOCKED':
      return tr('Too many wrong passwords. Try again in ${n ?? 15} minutes.', 'کئی بار غلط پاس ورڈ۔ ${n ?? 15} منٹ بعد کوشش کریں۔');
  }
  return m;
}

String errorText(Object e) {
  String? code;
  if (e is PostgrestException) code = e.message;
  if (e is AuthException) return _authText(e.message);
  if (code != null && _messages.containsKey(code)) return bi(_messages[code]!);
  if (code != null) return code;
  return '${tr('Something went wrong', 'کچھ غلط ہو گیا')}\n$e';
}

void logError(Object e, [StackTrace? st]) => debugPrint('[HumDard] $e\n${st ?? ''}');

void showError(BuildContext context, Object e) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(errorText(e)), backgroundColor: Theme.of(context).colorScheme.error),
  );
}

void showOk(BuildContext context, String msg) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}

/// Runs [action], shows bilingual error on failure. Returns true on success.
Future<bool> guarded(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
    return true;
  } catch (e, st) {
    logError(e, st);
    if (context.mounted) showError(context, e);
    return false;
  }
}
