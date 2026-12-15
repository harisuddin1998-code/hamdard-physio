import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/i18n.dart';
import '../../core/config.dart';
import '../../data/session.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';

/// General Hum-Dard entry point. Category-specific links arrive through
/// /start/patient?categorySlug=..., while this page remains a neutral marketplace.
class MarketplaceLandingScreen extends StatelessWidget {
  const MarketplaceLandingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final professionalOnly = AppConfig.appVariant == 'professional';
    final patientOnly = AppConfig.appVariant == 'patient';
    final theme = Theme.of(context);
    void startPatient(String category) { session.wantsDoctor = false; session.requestedCategorySlug = category; context.push('/login'); }
    void startProfessional(String category) { session.wantsDoctor = true; session.requestedCategorySlug = category; context.push('/login'); }
    return Scaffold(
      body: SafeArea(child: SingleChildScrollView(child: Narrow(maxWidth: 1080, child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const IconBadge(Icons.healing_rounded, size: 42, filled: true),
            const SizedBox(width: 10),
            Expanded(child: Text('Hum-Dard', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
            const LangToggle(),
            IconButton(icon: const Icon(Icons.policy_outlined), tooltip: 'Privacy and terms', onPressed: () => launchUrl(Uri.parse('https://humdard.originssolutions.com/privacy.html'))),
          ]),
          const SizedBox(height: 48),
          LayoutBuilder(builder: (context, constraints) {
            final intro = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const IconBadge(Icons.health_and_safety_rounded, size: 64),
              const SizedBox(height: 24),
              Text('Complete healthcare.\nAt your doorstep.', style: theme.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w800, height: 1.08)),
              const SizedBox(height: 18),
              const Text('Doctors, nurses, physiotherapists, mental-health professionals and caregivers — connected to you for trusted home or online care.', style: TextStyle(color: Color(0xff607777), fontSize: 17, height: 1.55)),
              const SizedBox(height: 22),
              const Wrap(spacing: 8, runSpacing: 8, children: [
                Pill('Verified professionals', icon: Icons.verified_user_rounded),
                Pill('Free registration', icon: Icons.payments_rounded),
              ]),
            ]);
            final actions = SoftCard(padding: const EdgeInsets.all(24), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('How can we help?', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              const Text('Choose a care path to continue.', style: TextStyle(color: Color(0xff607777))),
              const SizedBox(height: 22),
              if (!professionalOnly) const Text('I need a healthcare professional', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              if (!professionalOnly) const SizedBox(height: 8),
              if (!professionalOnly) ...[
              const SizedBox(height: 8),
              _MarketplaceRole(icon: Icons.health_and_safety_rounded, title: 'I need a Doctor', subtitle: 'Book an MBBS doctor for home or online consultation', onTap: () => startPatient('general-physicians'), filled: true),
              const SizedBox(height: 8),
              _MarketplaceRole(icon: Icons.medical_information_rounded, title: 'I need a specialist doctor', subtitle: 'Request specialist medical advice', onTap: () => startPatient('specialist-doctors')),
              const SizedBox(height: 8),
              _MarketplaceRole(icon: Icons.accessibility_new_rounded, title: 'I need a physiotherapist', subtitle: 'Book rehabilitation and movement care', onTap: () => startPatient('physiotherapists')),
              const SizedBox(height: 8),
              _MarketplaceRole(icon: Icons.monitor_heart_rounded, title: 'I need a nurse', subtitle: 'Request nursing or home-care support', onTap: () => startPatient('registered-nurses')),
              const SizedBox(height: 8),
              _MarketplaceRole(icon: Icons.psychology_rounded, title: 'I need mental-health care', subtitle: 'Connect with a psychiatrist or psychologist', onTap: () => startPatient('psychiatrists')),
              const SizedBox(height: 8),
              _MarketplaceRole(icon: Icons.elderly_rounded, title: 'I need a caregiver', subtitle: 'Arrange trusted daily support', onTap: () => startPatient('caregivers')),
              ],
              if (!patientOnly) const SizedBox(height: 12),
              if (!patientOnly) const Text('I am a healthcare professional', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              if (!patientOnly) ...[
              const SizedBox(height: 8),
              _MarketplaceRole(icon: Icons.local_hospital_rounded, title: 'I am an MBBS doctor', subtitle: 'Register as a general physician', onTap: () => startProfessional('general-physicians')),
              const SizedBox(height: 8),
              _MarketplaceRole(icon: Icons.accessibility_new_rounded, title: 'I am a physiotherapist', subtitle: 'Register as a physiotherapist', onTap: () => startProfessional('physiotherapists')),
              const SizedBox(height: 8),
              _MarketplaceRole(icon: Icons.monitor_heart_rounded, title: 'I am a nurse', subtitle: 'Register for nursing and home-care services', onTap: () => startProfessional('registered-nurses')),
              const SizedBox(height: 8),
              _MarketplaceRole(icon: Icons.psychology_rounded, title: 'I am a psychiatrist or psychologist', subtitle: 'Register for mental-health care', onTap: () => startProfessional('psychiatrists')),
              const SizedBox(height: 8),
              _MarketplaceRole(icon: Icons.elderly_rounded, title: 'I am a caregiver', subtitle: 'Register for trusted daily support', onTap: () => startProfessional('caregivers')),
              ],
              const SizedBox(height: 18),
              const Center(child: Text('No booking fee for patients', style: TextStyle(color: Color(0xff607777)))),
            ]));
            return constraints.maxWidth >= 760 ? Row(crossAxisAlignment: CrossAxisAlignment.center, children: [Expanded(child: intro), const SizedBox(width: 56), Expanded(child: actions)]) : Column(children: [intro, const SizedBox(height: 28), actions]);
          }),
          const SizedBox(height: 28),
          SoftCard(padding: const EdgeInsets.all(20), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('How it works', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 14),
            const Text('1  Choose your healthcare category\n\n2  Tell us your location and care need\n\n3  A verified professional contacts you and confirms the visit', style: TextStyle(fontSize: 15, height: 1.4)),
          ])),
        ],
      ),
      )))),
    );
  }
}

class _MarketplaceRole extends StatelessWidget {
  const _MarketplaceRole({required this.icon, required this.title, required this.subtitle, required this.onTap, this.filled = false});
  final IconData icon; final String title; final String subtitle; final VoidCallback onTap; final bool filled;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(color: filled ? const Color(0xff0b827b) : Colors.white, borderRadius: BorderRadius.circular(22), boxShadow: filled ? [const BoxShadow(color: Color(0x330b827b), blurRadius: 18, offset: Offset(0, 8))] : null),
    child: InkWell(borderRadius: BorderRadius.circular(22), onTap: onTap, child: Padding(padding: const EdgeInsets.all(15), child: Row(children: [
      Icon(icon, color: filled ? Colors.white : const Color(0xff0b827b), size: 30), const SizedBox(width: 14), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: TextStyle(color: filled ? Colors.white : const Color(0xff173333), fontWeight: FontWeight.w700, fontSize: 16)), Text(subtitle, style: TextStyle(color: filled ? Colors.white70 : const Color(0xff607777), fontSize: 13))])), Icon(Icons.arrow_forward_rounded, color: filled ? Colors.white : const Color(0xff0b827b)),
    ]))),
  );
}
