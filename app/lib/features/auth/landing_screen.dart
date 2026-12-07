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
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SingleChildScrollView(
        child: Column(children: [
          // ── Hero ──
          GradientHero(
            bottomRadius: 40,
            padding: const EdgeInsets.fromLTRB(24, 36, 24, 44),
            child: Narrow(
              maxWidth: 480,
              child: Column(children: [
                const Align(alignment: AlignmentDirectional.centerEnd, child: LangToggle(onDark: true)),
                const SizedBox(height: 8),
                FadeSlideIn(
                  child: Container(
                    width: 84,
                    height: 84,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.15), blurRadius: 30, offset: const Offset(0, 12))],
                    ),
                    child: const Icon(Icons.healing_rounded, size: 46, color: AppColors.primary),
                  ),
                ),
                const SizedBox(height: 14),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 80),
                  child: Text('ہم درد',
                      textDirection: TextDirection.rtl,
                      style: AppTheme.urdu(const TextStyle(fontSize: 40, color: Colors.white, height: 1.9, fontWeight: FontWeight.w700))),
                ),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 140),
                  child: Text('Hum-Dard',
                      style: text.headlineSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w800, letterSpacing: 0.5)),
                ),
                const SizedBox(height: 6),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 200),
                  child: BiText(T.tagline,
                      center: true, style: text.titleMedium?.copyWith(color: Colors.white.withValues(alpha: 0.92))),
                ),
                const SizedBox(height: 18),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 260),
                  child: Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
                    _HeroPill(Icons.verified_rounded, bi(('Verified physios', 'تصدیق شدہ فزیو'))),
                    _HeroPill(Icons.home_rounded, bi(('Treatment at home', 'گھر پر علاج'))),
                    _HeroPill(Icons.payments_rounded, bi(('Pay after visit', 'سیشن کے بعد ادائیگی'))),
                  ]),
                ),
              ]),
            ),
          ),

          // ── Choose your role ──
          Narrow(
            maxWidth: 480,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                FadeSlideIn(
                  delay: const Duration(milliseconds: 320),
                  child: Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 12),
                    child: Text(bi(('How can we help you today?', 'آج ہم آپ کی کیا مدد کر سکتے ہیں؟')),
                        style: text.titleMedium?.copyWith(fontWeight: FontWeight.w800, color: AppColors.ink)),
                  ),
                ),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 380),
                  child: _RoleCard(
                    icon: Icons.personal_injury_rounded,
                    label: T.needPhysio,
                    subtitle: bi(('Book a home visit in minutes', 'چند منٹ میں گھر پر وزٹ بُک کریں')),
                    gradient: AppColors.brandGradient,
                    onTap: () {
                      session.wantsDoctor = false;
                      context.push('/login');
                    },
                  ),
                ),
                const SizedBox(height: 14),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 440),
                  child: _RoleCard(
                    icon: Icons.medical_services_rounded,
                    label: T.iAmPhysio,
                    subtitle: bi(('Get patients near you', 'اپنے قریب مریض حاصل کریں')),
                    onTap: () {
                      session.wantsDoctor = true;
                      context.push('/login');
                    },
                  ),
                ),
                const SizedBox(height: 28),
                const FadeSlideIn(delay: Duration(milliseconds: 480), child: _HowItWorks()),
                const SizedBox(height: 20),
                // On the website, offer the Android app (served by the same server).
                if (kIsWeb)
                  FadeSlideIn(
                    delay: const Duration(milliseconds: 500),
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.android_rounded, color: AppColors.success),
                      label: Text(bi(('Download Android app', 'ایپ ڈاؤن لوڈ'))),
                      onPressed: () => launchUrl(Uri.base.resolve('/download/humdard.apk'), webOnlyWindowName: '_self'),
                    ),
                  ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => context.push('/staff'),
                  child: Text(bi(T.staffLogin), style: const TextStyle(color: AppColors.muted)),
                ),
              ]),
            ),
          ),
        ]),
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
                ('Upload CNIC and degree. Our team approves within 24 hours.',
                    'شناختی کارڈ اور ڈگری اپ لوڈ کریں۔ ہماری ٹیم 24 گھنٹے میں منظوری دیتی ہے۔')),
            (Icons.account_balance_wallet_rounded, ('Top up your wallet', 'والٹ ری چارج کریں'),
                ('Requests near you appear once your balance covers the lead fee.',
                    'جب بیلنس لیڈ فیس جتنا ہو تو آپ کے قریب کی درخواستیں نظر آتی ہیں۔')),
            (Icons.campaign_rounded, ('Accept a request & visit', 'درخواست قبول کریں، وزٹ کریں'),
                ('The fee is charged only after the patient confirms the session. No-shows are refunded.',
                    'فیس صرف تب کٹتی ہے جب مریض سیشن کی تصدیق کرے۔ مریض نہ ملے تو رقم واپس۔')),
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

class _HeroPill extends StatelessWidget {
  const _HeroPill(this.icon, this.text);
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 15, color: Colors.white),
          const SizedBox(width: 6),
          Text(text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 12.5)),
        ]),
      );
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
            padding: const EdgeInsets.all(18),
            child: Row(children: [
              Container(
                width: 56,
                height: 56,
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
