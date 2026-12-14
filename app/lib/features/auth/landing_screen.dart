import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/session.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';

class LandingScreen extends StatelessWidget {
  const LandingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final text = Theme.of(context).textTheme;
    void start(bool doctor) {
      session.wantsDoctor = doctor;
      context.push('/login');
    }

    final intro = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const IconBadge(Icons.home_work_rounded, size: 64),
      const SizedBox(height: 24),
      BiText(('Expert care.\nYour own home.', 'ماہر کی دیکھ بھال، آپ کے اپنے گھر پر۔'),
          style: text.headlineLarge?.copyWith(fontWeight: FontWeight.w800, height: 1.15, letterSpacing: -1.2)),
      const SizedBox(height: 18),
      BiText(('Tell us what hurts. Connect with a verified physiotherapist nearby, at a budget that works for you.',
          'اپنا درد بتائیں۔ اپنے بجٹ میں قریبی تصدیق شدہ فزیوتھراپسٹ سے رابطہ کریں۔'),
          style: text.bodyLarge?.copyWith(color: AppColors.muted, height: 1.65)),
      const SizedBox(height: 24),
      Wrap(spacing: 8, runSpacing: 10, children: [
        Pill(bi(('Verified physios', 'تصدیق شدہ فزیو')), icon: Icons.verified_user_rounded),
        Pill(bi(('Pay after visit', 'وزٹ کے بعد ادائیگی')), icon: Icons.payments_rounded),
      ]),
    ]);
    final actions = SoftCard(
      padding: const EdgeInsets.all(24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        BiText(('Let’s get you moving', 'آئیے، صحت کی طرف قدم بڑھائیں'),
            style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        BiText(('Choose how you’d like to continue.', 'آپ کس حیثیت سے آگے بڑھنا چاہتے ہیں؟'),
            style: text.bodyMedium?.copyWith(color: AppColors.muted)),
        const SizedBox(height: 24),
        _RoleCard(icon: Icons.personal_injury_rounded, label: T.needPhysio,
            subtitle: bi(('Request a home visit', 'گھر پر وزٹ کی درخواست کریں')),
            gradient: AppColors.brandGradient, onTap: () => start(false)),
        const SizedBox(height: 14),
        _RoleCard(icon: Icons.medical_services_rounded, label: T.iAmPhysio,
            subtitle: bi(('Join & find patients nearby', 'شامل ہوں اور قریبی مریض حاصل کریں')),
            onTap: () => start(true)),
        const SizedBox(height: 20),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Icon(Icons.check_circle_outline_rounded, size: 18, color: AppColors.primary),
          const SizedBox(width: 8),
          Flexible(child: BiText(('Free registration for patients and professionals', 'مریضوں اور پروفیشنلز کے لیے مفت رجسٹریشن'),
              style: text.bodySmall?.copyWith(color: AppColors.muted))),
        ]),
      ]),
    );
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          child: Narrow(maxWidth: 1080, child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const IconBadge(Icons.healing_rounded, size: 40, filled: true),
                const SizedBox(width: 10),
                Expanded(child: Text('Hum-Dard', style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
                const LangToggle(),
                IconButton(tooltip: bi(('Privacy and terms', 'رازداری اور شرائط')), icon: const Icon(Icons.policy_outlined), onPressed: () => launchUrl(Uri.parse('https://humdard.originssolutions.com/privacy.html'))),
              ]),
              const SizedBox(height: 36),
              LayoutBuilder(builder: (context, constraints) {
                if (constraints.maxWidth >= 760) {
                  return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                    Expanded(child: intro), const SizedBox(width: 56), Expanded(child: actions),
                  ]);
                }
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [intro, const SizedBox(height: 28), actions]);
              }),
              const SizedBox(height: 32),
              const _HowItWorks(),
              const SizedBox(height: 24),
              if (kIsWeb) OutlinedButton.icon(
                icon: const Icon(Icons.android_rounded),
                label: Text(bi(('Download Android app', 'ایپ ڈاؤن لوڈ'))),
                onPressed: () => launchUrl(Uri.base.resolve('/download/humdard.apk'), webOnlyWindowName: '_self'),
              ),
              const SizedBox(height: 8),
              TextButton(onPressed: () => context.push('/staff'), child: Text(bi(T.staffLogin))),
            ]),
          )),
        ),
      ),
    );
  }
}

/// Three plain steps so a first-time visitor understands the service before signing up.
class _HowItWorks extends StatefulWidget {
  const _HowItWorks();
  @override
  State<_HowItWorks> createState() => _HowItWorksState();
}

class _HowItWorksState extends State<_HowItWorks> {
  bool _doctor = false;

  @override
  Widget build(BuildContext context) {
    final steps = _doctor
        ? <(IconData, Bi, Bi)>[
            (Icons.how_to_reg_rounded, ('Register & get verified', 'رجسٹر کریں، تصدیق کروائیں'),
                ('Upload your CNIC and degree for our team to review.',
                    'شناختی کارڈ اور ڈگری اپ لوڈ کریں تاکہ ہماری ٹیم جانچ سکے۔')),
            (Icons.account_balance_wallet_rounded, ('See clear lead fees before accepting', 'قبول کرنے سے پہلے لیڈ فیس دیکھیں'),
                ('Registration and verification are free. Wallet funding is only needed when you choose to accept a chargeable lead.',
                    'رجسٹریشن اور تصدیق مفت ہے۔ والٹ میں رقم صرف قابلِ فیس لیڈ قبول کرتے وقت درکار ہوتی ہے۔')),
            (Icons.campaign_rounded, ('Accept a request & visit', 'درخواست قبول کریں، وزٹ کریں'),
                ('A clearly disclosed lead fee is held on acceptance and settled through the existing confirmation and operations review flow.',
                    'واضح لیڈ فیس قبول کرنے پر روکی جاتی ہے اور تصدیق یا آپریشنز کے جائزے کے ذریعے طے ہوتی ہے۔')),
          ]
        : <(IconData, Bi, Bi)>[
            (Icons.edit_note_rounded, ('Tell us your pain', 'اپنا درد بتائیں'),
                ('Pick the problem, your area and the fee you can pay.', 'مسئلہ، علاقہ اور اپنی فیس منتخب کریں۔')),
            (Icons.person_search_rounded, ('A verified physio accepts', 'تصدیق شدہ فزیو قبول کرتا ہے'),
                ('Nearby physios see your request and one of them calls you.',
                    'قریبی فزیو آپ کی درخواست دیکھتے ہیں اور ان میں سے ایک آپ کو کال کرتا ہے۔')),
            (Icons.home_rounded, ('Treatment at your home', 'گھر پر علاج'),
                ('Our team confirms the time by phone. You pay the physio after the session.',
                    'ہماری ٹیم فون پر وقت کی تصدیق کرتی ہے۔ ادائیگی سیشن کے بعد فزیو کو کریں۔')),
          ];
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(bi(('How it works', 'یہ کیسے کام کرتا ہے')),
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: false, label: Text(bi(('For patients', 'مریضوں کے لیے')))),
            ButtonSegment(value: true, label: Text(bi(('For physios', 'فزیو کے لیے')))),
          ],
          selected: {_doctor},
          onSelectionChanged: (v) => setState(() => _doctor = v.first),
        ),
        const SizedBox(height: 8),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: Column(key: ValueKey(_doctor), children: [
            for (var i = 0; i < steps.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Stack(clipBehavior: Clip.none, children: [
                    IconBadge(steps[i].$1, size: 44, color: _doctor ? AppColors.primary : AppColors.accent),
                    PositionedDirectional(
                      top: -6,
                      start: -6,
                      child: Container(
                        width: 20,
                        height: 20,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(color: AppColors.ink, shape: BoxShape.circle),
                        child: Text('${i + 1}',
                            style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ]),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(bi(steps[i].$2), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                      const SizedBox(height: 2),
                      Text(bi(steps[i].$3), style: const TextStyle(color: AppColors.muted, fontSize: 13, height: 1.4)),
                    ]),
                  ),
                ]),
              ),
          ]),
        ),
      ]),
    );
  }
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({required this.icon, required this.label, required this.subtitle, required this.onTap, this.gradient});
  final IconData icon;
  final Bi label;
  final String subtitle;
  final VoidCallback onTap;
  final Gradient? gradient;

  @override
  Widget build(BuildContext context) {
    final filled = gradient != null;
    final fg = filled ? Colors.white : AppColors.ink;
    return Container(
      decoration: BoxDecoration(
        gradient: gradient,
        color: filled ? null : Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: filled ? AppColors.glow(AppColors.primary) : AppColors.softShadow(),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: filled ? Colors.white.withValues(alpha: 0.18) : AppColors.mint,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(icon, color: filled ? Colors.white : AppColors.primary, size: 30),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  BiText(label, style: TextStyle(color: fg, fontSize: 17, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(subtitle,
                      style: TextStyle(color: filled ? Colors.white.withValues(alpha: 0.85) : AppColors.muted, fontSize: 13)),
                ]),
              ),
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: filled ? Colors.white : AppColors.mint,
                ),
                child: const Icon(Icons.arrow_forward_rounded, color: AppColors.primary, size: 20),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
