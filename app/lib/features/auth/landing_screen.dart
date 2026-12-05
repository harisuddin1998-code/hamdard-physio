import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/i18n.dart';
import '../../data/session.dart';
import '../../widgets/common.dart';

class LandingScreen extends StatelessWidget {
  const LandingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final session = SessionScope.of(context);
    return Scaffold(
      body: SafeArea(
        child: Narrow(
          maxWidth: 480,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Spacer(),
                Icon(Icons.healing_rounded, size: 72, color: scheme.primary),
                const SizedBox(height: 12),
                Text('ہم درد', textAlign: TextAlign.center, textDirection: TextDirection.rtl,
                    style: Theme.of(context).textTheme.displaySmall?.copyWith(color: scheme.primary, fontWeight: FontWeight.w700)),
                Text('Hum-Dard', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                BiText(T.tagline, center: true, style: Theme.of(context).textTheme.bodyLarge),
                const Spacer(),
                _RoleButton(
                  icon: Icons.personal_injury_outlined,
                  label: T.needPhysio,
                  filled: true,
                  onTap: () {
                    session.wantsDoctor = false;
                    context.push('/login');
                  },
                ),
                const SizedBox(height: 12),
                _RoleButton(
                  icon: Icons.medical_services_outlined,
                  label: T.iAmPhysio,
                  onTap: () {
                    session.wantsDoctor = true;
                    context.push('/login');
                  },
                ),
                const SizedBox(height: 16),
                // On the website, offer the Android app (served by the same server).
                if (kIsWeb)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.android),
                    label: const Text('Download Android app · ایپ ڈاؤن لوڈ'),
                    onPressed: () => launchUrl(Uri.base.resolve('/download/humdard.apk'), webOnlyWindowName: '_self'),
                  ),
                TextButton(onPressed: () => context.push('/staff'), child: Text(bi(T.staffLogin))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RoleButton extends StatelessWidget {
  const _RoleButton({required this.icon, required this.label, required this.onTap, this.filled = false});
  final IconData icon;
  final Bi label;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = filled ? scheme.onPrimary : scheme.primary;
    return Material(
      color: filled ? scheme.primary : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.primary),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
          child: Row(children: [
            Icon(icon, color: fg, size: 30),
            const SizedBox(width: 16),
            Expanded(child: BiText(label, style: TextStyle(color: fg, fontSize: 17, fontWeight: FontWeight.w600))),
            Icon(Icons.arrow_forward_ios, color: fg, size: 16),
          ]),
        ),
      ),
    );
  }
}
