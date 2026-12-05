import 'package:flutter/material.dart';

import 'theme.dart';

/// Bilingual label: (English, Urdu). Shown together so patients and doctors can read either.
typedef Bi = (String, String);

String bi(Bi b) => '${b.$1} · ${b.$2}';

/// English on top, Urdu (right-to-left) underneath.
class BiText extends StatelessWidget {
  const BiText(this.label, {super.key, this.style, this.center = false});
  final Bi label;
  final TextStyle? style;
  final bool center;

  @override
  Widget build(BuildContext context) {
    final base = style ?? Theme.of(context).textTheme.titleMedium!;
    return Column(
      crossAxisAlignment: center ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label.$1, style: base, textAlign: center ? TextAlign.center : null),
        Text(label.$2,
            textDirection: TextDirection.rtl,
            textAlign: center ? TextAlign.center : null,
            // Nastaliq: the script Urdu readers expect (tall glyphs → slightly smaller size).
            style: AppTheme.urdu(base.copyWith(
                fontSize: (base.fontSize ?? 16) * 0.8,
                height: 1.7,
                fontWeight: FontWeight.w400,
                color: base.color?.withValues(alpha: 0.85) ?? Theme.of(context).colorScheme.onSurfaceVariant))),
      ],
    );
  }
}

class T {
  static const appName = ('Hum-Dard', 'ہم درد');
  static const tagline = ('Physiotherapy at your doorstep', 'فزیوتھراپی آپ کی دہلیز پر');
  static const needPhysio = ('I need a physiotherapist', 'مجھے فزیوتھراپسٹ چاہیے');
  static const iAmPhysio = ('I am a physiotherapist', 'میں فزیوتھراپسٹ ہوں');
  static const staffLogin = ('Operations staff login', 'اسٹاف لاگ ان');

  static const enterPhone = ('Enter your mobile number', 'اپنا موبائل نمبر درج کریں');
  static const sendCode = ('Send code', 'کوڈ بھیجیں');
  static const enterCode = ('Enter the 6-digit code', '6 ہندسوں کا کوڈ درج کریں');
  static const verify = ('Verify', 'تصدیق کریں');

  static const postNeed = ('Post your need', 'اپنی ضرورت بتائیں');
  static const yourName = ('Your name', 'آپ کا نام');
  static const city = ('City', 'شہر');
  static const area = ('Area', 'علاقہ');
  static const address = ('House / street (shared only with your physio)', 'پتہ (صرف آپ کے فزیو کو دکھایا جائے گا)');
  static const condition = ('What is the pain or problem?', 'درد یا مسئلہ کیا ہے؟');
  static const preferredTime = ('Preferred time', 'پسندیدہ وقت');
  static const budget = ('Your budget per session (Rs.)', 'فی سیشن بجٹ (روپے)');
  static const submit = ('Submit', 'جمع کریں');
  static const useMyLocation = ('Use my current location', 'میری موجودہ لوکیشن');

  static const myAppointments = ('My appointments', 'میری اپائنٹمنٹس');
  static const myRequests = ('My requests', 'میری درخواستیں');
  static const waitingForPhysio = ('Finding a physiotherapist near you…', 'آپ کے قریب فزیو تلاش کیا جا رہا ہے…');

  static const arrivedQ = ('Has your physiotherapist arrived?', 'کیا آپ کا فزیوتھراپسٹ پہنچ گیا ہے؟');
  static const completedQ = ('Was your session completed satisfactorily?', 'کیا آپ کا سیشن تسلی بخش مکمل ہوا؟');
  static const yes = ('Yes', 'جی ہاں');
  static const notYet = ('Not yet', 'ابھی نہیں');
  static const reportIssue = ('Report issue', 'مسئلہ رپورٹ کریں');

  static const leads = ('Leads', 'لیڈز');
  static const appointments = ('Appointments', 'اپائنٹمنٹس');
  static const wallet = ('Wallet', 'والٹ');
  static const profile = ('Profile', 'پروفائل');
  static const accept = ('Accept lead', 'لیڈ قبول کریں');
  static const sessionEnd = ('Session End', 'سیشن ختم');
  static const topUp = ('Top up wallet', 'والٹ ری چارج');
}

const slotLabels = <String, Bi>{
  'MORNING': ('Morning (8–12)', 'صبح'),
  'AFTERNOON': ('Afternoon (12–4)', 'دوپہر'),
  'EVENING': ('Evening (4–9)', 'شام'),
};

const conditionTags = <String, Bi>{
  'BACK_PAIN': ('Back / neck pain', 'کمر / گردن کا درد'),
  'KNEE_JOINT': ('Knee / joint pain', 'گھٹنے / جوڑوں کا درد'),
  'POST_SURGERY': ('After surgery / fracture', 'آپریشن / فریکچر کے بعد'),
  'STROKE_NEURO': ('Stroke / paralysis', 'فالج'),
  'SPORTS': ('Sports injury', 'کھیل کی چوٹ'),
  'ELDERLY': ('Elderly mobility', 'بزرگوں کی نقل و حرکت'),
  'OTHER': ('Other', 'دیگر'),
};

const statusLabels = <String, Bi>{
  'ACCEPTED': ('Physio found — scheduling', 'فزیو مل گیا — وقت طے ہو رہا ہے'),
  'PENDING_CALL': ('Awaiting confirmation call', 'تصدیقی کال کا انتظار'),
  'CALL_CONFIRMED': ('Confirmed', 'تصدیق شدہ'),
  'ARRIVED': ('Physio arrived', 'فزیو پہنچ گئے'),
  'COMPLETED': ('Session ended — confirm', 'سیشن ختم — تصدیق کریں'),
  'SETTLED': ('Completed', 'مکمل'),
  'DISPUTED': ('Under review', 'زیرِ جائزہ'),
  'REFUNDED': ('Closed (refunded)', 'بند (رقم واپس)'),
  'CANCELLED': ('Cancelled', 'منسوخ'),
  'POSTED': ('Looking for physio', 'فزیو کی تلاش'),
  'EXPIRED': ('Expired', 'میعاد ختم'),
};

const disputeReasons = <String, Bi>{
  'NO_SHOW': ('Physio did not come', 'فزیو نہیں آئے'),
  'LATE': ('Came very late', 'بہت دیر سے آئے'),
  'INCOMPLETE_SESSION': ('Session not complete', 'سیشن مکمل نہیں ہوا'),
  'RATE_MISMATCH': ('Charged a different rate', 'مختلف فیس لی گئی'),
  'BEHAVIOUR': ('Behaviour issue', 'رویے کا مسئلہ'),
  'OTHER': ('Other', 'دیگر'),
};
