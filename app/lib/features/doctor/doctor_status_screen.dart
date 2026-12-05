import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/i18n.dart';
import '../../data/repo.dart';
import '../../data/session.dart';
import '../../widgets/common.dart';

/// Shown while verification is PENDING or after REJECTED.
class DoctorStatusScreen extends StatelessWidget {
  const DoctorStatusScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(bi(T.appName)),
        actions: [TextButton(onPressed: session.signOut, child: const Text('Log out'))],
      ),
      body: Narrow(
        child: AsyncList<Map<String, dynamic>?>(
          load: Repo.myDoctorProfile,
          builder: (context, p, refresh) {
            final rejected = p?['verification_status'] == 'REJECTED';
            final scheme = Theme.of(context).colorScheme;
            return ListView(padding: const EdgeInsets.all(24), children: [
              const SizedBox(height: 32),
              Icon(rejected ? Icons.error_outline : Icons.hourglass_top,
                  size: 72, color: rejected ? scheme.error : scheme.primary),
              const SizedBox(height: 16),
              BiText(
                rejected
                    ? ('Verification not approved', 'تصدیق منظور نہیں ہوئی')
                    : ('Your profile is under review', 'آپ کی پروفائل کا جائزہ لیا جا رہا ہے'),
                center: true,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              if (rejected)
                Text('Reason: ${p?['rejection_reason'] ?? '-'}', textAlign: TextAlign.center)
              else
                const Text(
                  'Our team is checking your CNIC and degree. This usually takes less than 24 hours. '
                  'Pull down to refresh.',
                  textAlign: TextAlign.center,
                ),
              const SizedBox(height: 32),
              if (rejected)
                FilledButton(
                  onPressed: () => context.go('/doctor/register'),
                  child: const Text('Fix & resubmit · درست کر کے دوبارہ جمع کریں'),
                )
              else
                OutlinedButton(
                  onPressed: () async {
                    await refresh();
                    await session.reload(); // moves to the doctor portal once approved
                  },
                  child: const Text('Check status · حالت دیکھیں'),
                ),
            ]);
          },
        ),
      ),
    );
  }
}
