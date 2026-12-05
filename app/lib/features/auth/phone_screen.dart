import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../data/repo.dart';
import '../../widgets/common.dart';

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
      showOk(context, 'Enter a valid mobile number, e.g. 0300 1234567 · درست نمبر درج کریں');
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
        appBar: AppBar(),
        body: Narrow(
          maxWidth: 480,
          child: ListView(padding: const EdgeInsets.all(24), children: [
            BiText(T.enterPhone, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 24),
            TextField(
              controller: _ctrl,
              autofocus: true,
              keyboardType: TextInputType.phone,
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]'))],
              style: const TextStyle(fontSize: 20, letterSpacing: 1.2),
              decoration: const InputDecoration(prefixIcon: Icon(Icons.phone_android), hintText: '0300 1234567'),
              onSubmitted: (_) => _send(),
            ),
            const SizedBox(height: 8),
            Text('We will send a 6-digit code by SMS · ہم SMS کے ذریعے کوڈ بھیجیں گے',
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy ? null : _send,
              child: _busy ? const CircularProgressIndicator() : Text(bi(T.sendCode)),
            ),
          ]),
        ),
      );
}
