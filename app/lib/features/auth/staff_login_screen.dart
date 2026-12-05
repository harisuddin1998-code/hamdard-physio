import 'package:flutter/material.dart';

import '../../core/errors.dart';
import '../../core/i18n.dart';
import '../../data/repo.dart';
import '../../widgets/common.dart';

/// Ops/admin staff log in with email + password (accounts created in the Supabase dashboard,
/// then promoted with: update profiles set role = 'ADMIN' where email = '...').
class StaffLoginScreen extends StatefulWidget {
  const StaffLoginScreen({super.key});
  @override
  State<StaffLoginScreen> createState() => _StaffLoginScreenState();
}

class _StaffLoginScreenState extends State<StaffLoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;

  Future<void> _login() async {
    setState(() => _busy = true);
    await guarded(context,
        () => sb.auth.signInWithPassword(email: _email.text.trim(), password: _password.text));
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(bi(T.staffLogin))),
        body: Narrow(
          maxWidth: 420,
          child: ListView(padding: const EdgeInsets.all(24), children: [
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Password'),
              onSubmitted: (_) => _login(),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy ? null : _login,
              child: _busy ? const CircularProgressIndicator() : const Text('Log in'),
            ),
          ]),
        ),
      );
}
