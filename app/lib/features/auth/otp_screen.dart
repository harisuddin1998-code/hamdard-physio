import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/errors.dart';
import '../../core/i18n.dart';
import '../../data/repo.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';

class OtpScreen extends StatefulWidget {
  const OtpScreen({super.key, required this.phone});
  final String phone;
  @override
  State<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends State<OtpScreen> {
  final _ctrl = TextEditingController();
  bool _busy = false;

  Future<void> _verify() async {
    if (_ctrl.text.length != 6) return;
    setState(() => _busy = true);
    // On success, auth state changes and the router redirects to the right portal.
    await guarded(context, () => sb.auth.verifyOTP(type: OtpType.sms, phone: widget.phone, token: _ctrl.text));
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _resend() async {
    if (await guarded(context, () => sb.auth.signInWithOtp(phone: widget.phone))) {
      if (mounted) showOk(context, bi(('Code sent again', 'کوڈ دوبارہ بھیج دیا گیا')));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(actions: const [LangToggle(), SizedBox(width: 12)]),
        body: Narrow(
          maxWidth: 480,
          child: ListView(padding: const EdgeInsets.all(24), children: [
            const FadeSlideIn(child: Align(alignment: Alignment.centerLeft, child: IconBadge(Icons.lock_open_rounded, size: 64))),
            const SizedBox(height: 20),
            FadeSlideIn(
              delay: const Duration(milliseconds: 60),
              child: BiText(T.enterCode, style: Theme.of(context).textTheme.headlineSmall),
            ),
            const SizedBox(height: 6),
            Text.rich(TextSpan(style: const TextStyle(color: AppColors.muted), children: [
              TextSpan(text: tr('Code sent on WhatsApp to ', 'کوڈ واٹس ایپ پر اس نمبر پر بھیجا گیا: ')),
              TextSpan(text: '\u200E${widget.phone}', style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink)),
            ])),
            const SizedBox(height: 28),
            FadeSlideIn(
              delay: const Duration(milliseconds: 120),
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: TextField(
                controller: _ctrl,
                autofocus: true,
                keyboardType: TextInputType.number,
                maxLength: 6,
                textAlign: TextAlign.center,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: const TextStyle(fontSize: 32, letterSpacing: 18, fontWeight: FontWeight.w800, color: AppColors.primaryDark),
                decoration: const InputDecoration(counterText: '', hintText: '••••••', fillColor: AppColors.mint),
                onChanged: (v) {
                  if (v.length == 6) _verify();
                },
              ),
              ),
            ),
            const SizedBox(height: 8),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : _verify,
              child: _busy ? const CircularProgressIndicator() : Text(bi(T.verify)),
            ),
            TextButton(onPressed: _resend, child: Text(bi(('Resend code', 'کوڈ دوبارہ بھیجیں')))),
          ]),
        ),
      );
}
