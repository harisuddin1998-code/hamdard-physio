import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../data/repo.dart';
import '../../data/session.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';

class PhoneScreen extends StatefulWidget {
  const PhoneScreen({super.key});
  @override
  State<PhoneScreen> createState() => _PhoneScreenState();
}

class _PhoneScreenState extends State<PhoneScreen> {
  final _ctrl = TextEditingController();
  bool _busy = false;

  Future<void> _send() async {
    final phone = normalizePkMobile(_ctrl.text);
    if (phone == null) {
      showOk(context, bi(('Enter a valid mobile number, e.g. 0300 1234567', 'درست موبائل نمبر درج کریں، مثلاً 0300 1234567')));
      return;
    }
    setState(() => _busy = true);
    final ok = await guarded(context, () => sb.auth.signInWithOtp(phone: phone));
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) context.push(Uri(path: '/otp', queryParameters: {'phone': phone}).toString());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(actions: const [LangToggle(), SizedBox(width: 12)]),
        body: Narrow(
          maxWidth: 480,
          child: ListView(padding: const EdgeInsets.all(24), children: [
            FadeSlideIn(
              child: Row(children: [
                const IconBadge(Icons.smartphone_rounded, size: 64),
                const SizedBox(width: 14),
                // Which door the user came through — patients and physios use the same login.
                SessionScope.of(context).wantsDoctor
                    ? Pill(bi(('Physiotherapist login', 'فزیوتھراپسٹ لاگ ان')), icon: Icons.medical_services_rounded)
                    : Pill(bi(('Patient login', 'مریض لاگ ان')), icon: Icons.personal_injury_rounded, color: AppColors.accent),
              ]),
            ),
            const SizedBox(height: 20),
            FadeSlideIn(
              delay: const Duration(milliseconds: 60),
              child: BiText(T.enterPhone, style: Theme.of(context).textTheme.headlineSmall),
            ),
            const SizedBox(height: 6),
            Text(bi(('Your number stays private until you book', 'بکنگ تک آپ کا نمبر کسی کو نظر نہیں آئے گا')),
                style: TextStyle(color: AppColors.muted)),
            const SizedBox(height: 28),
            FadeSlideIn(
              delay: const Duration(milliseconds: 120),
              // Phone numbers read left-to-right in Urdu too.
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: TextField(
                controller: _ctrl,
                autofocus: true,
                keyboardType: TextInputType.phone,
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]'))],
                style: const TextStyle(fontSize: 22, letterSpacing: 1.5, fontWeight: FontWeight.w600),
                decoration: const InputDecoration(
                  prefixIcon: Padding(
                    padding: EdgeInsets.only(left: 16, right: 10),
                    child: Text('🇵🇰  +92', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                  ),
                  prefixIconConstraints: BoxConstraints(minWidth: 0, minHeight: 0),
                  hintText: '0300 1234567',
                ),
                onSubmitted: (_) => _send(),
              ),
              ),
            ),
            const SizedBox(height: 10),
            Row(children: [
              const Icon(Icons.sms_outlined, size: 16, color: AppColors.muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(bi(('We will send a 6-digit code by SMS', 'ہم آپ کو SMS پر 6 ہندسوں کا کوڈ بھیجیں گے')),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.muted)),
              ),
            ]),
            const SizedBox(height: 28),
            FilledButton(
              onPressed: _busy ? null : _send,
              child: _busy ? const CircularProgressIndicator() : Text(bi(T.sendCode)),
            ),
          ]),
        ),
      );
}
