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
                  child: const Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
                    _HeroPill(Icons.verified_rounded, 'Verified physios'),
                    _HeroPill(Icons.home_rounded, 'Treatment at home'),
                    _HeroPill(Icons.payments_rounded, 'Pay after visit'),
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
                    child: Text('How can we help you today?',
                        style: text.titleMedium?.copyWith(fontWeight: FontWeight.w800, color: AppColors.ink)),
                  ),
                ),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 380),
                  child: _RoleCard(
                    icon: Icons.personal_injury_rounded,
                    label: T.needPhysio,
                    subtitle: 'Book a home visit in minutes',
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
                    subtitle: 'Get patients near you',
                    onTap: () {
                      session.wantsDoctor = true;
                      context.push('/login');
                    },
                  ),
                ),
                const SizedBox(height: 20),
                // On the website, offer the Android app (served by the same server).
                if (kIsWeb)
                  FadeSlideIn(
                    delay: const Duration(milliseconds: 500),
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.android_rounded, color: AppColors.success),
                      label: const Text('Download Android app · ایپ ڈاؤن لوڈ'),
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
