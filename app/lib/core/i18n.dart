import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'theme.dart';

/// Label in both languages: (English, Urdu). Only the language the user picked is shown.
typedef Bi = (String, String);

enum Lang { en, ur }

/// The app language, chosen on the welcome / login screens (and in each portal's menu). Saved on the device.
class AppLang {
  static final notifier = ValueNotifier<Lang>(Lang.en);
  static Lang get current => notifier.value;
  static bool get isUrdu => notifier.value == Lang.ur;
  static Locale get locale => Locale(notifier.value.name);

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      notifier.value = p.getString('lang') == 'ur' ? Lang.ur : Lang.en;
    } catch (_) {/* default English */}
  }

  static Future<void> set(Lang l) async {
    if (notifier.value == l) return;
    notifier.value = l;
    try {
      (await SharedPreferences.getInstance()).setString('lang', l.name);
    } catch (_) {}
  }
}

/// The label in the current language.
String bi(Bi b) => AppLang.isUrdu ? b.$2 : b.$1;

/// Inline pick, for text with values in it: tr('$n min ago', '$n منٹ پہلے').
String tr(String en, String ur) => AppLang.isUrdu ? ur : en;

/// A label in the current language; Urdu is set in Nastaliq.
class BiText extends StatelessWidget {
  const BiText(this.label, {super.key, this.style, this.center = false});
  final Bi label;
  final TextStyle? style;
  final bool center;

  @override
  Widget build(BuildContext context) {
    final base = style ?? Theme.of(context).textTheme.titleMedium!;
    return Text(
      bi(label),
      textAlign: center ? TextAlign.center : null,
      style: AppLang.isUrdu ? AppTheme.urdu(base.copyWith(height: 1.9)) : base,
    );
  }
}

/// English | اردو switch.
class LangToggle extends StatelessWidget {
  const LangToggle({super.key, this.onDark = false});
  final bool onDark;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Lang>(
        valueListenable: AppLang.notifier,
        builder: (context, lang, _) {
          final fg = onDark ? Colors.white : AppColors.primary;
          Widget seg(Lang l, String text) {
            final on = lang == l;
            return Semantics(
              button: true,
              selected: on,
              label: text,
              excludeSemantics: true,
              child: GestureDetector(
                onTap: () => AppLang.set(l),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: on ? (onDark ? Colors.white : AppColors.primary) : Colors.transparent,
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: Text(text,
                      style: (l == Lang.ur ? AppTheme.urdu(const TextStyle(height: 1.5)) : const TextStyle()).copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: on ? (onDark ? AppColors.primaryDark : Colors.white) : fg,
                      )),
                ),
              ),
            );
          }

          return Directionality(
            textDirection: TextDirection.ltr,
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: onDark ? Colors.white.withValues(alpha: 0.16) : AppColors.mint,
                borderRadius: BorderRadius.circular(30),
                border: Border.all(color: onDark ? Colors.white.withValues(alpha: 0.3) : AppColors.line),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const SizedBox(width: 4),
                Icon(Icons.translate_rounded, size: 16, color: fg),
                const SizedBox(width: 4),
                seg(Lang.en, 'English'),
                seg(Lang.ur, 'اردو'),
              ]),
            ),
          );
        },
      );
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
