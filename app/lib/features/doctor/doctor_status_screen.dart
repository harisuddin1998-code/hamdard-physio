import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/i18n.dart';
import '../../core/errors.dart';
import '../../data/repo.dart';
import '../../data/session.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';

/// Shown while verification is PENDING or after REJECTED.
class DoctorStatusScreen extends StatelessWidget {
  const DoctorStatusScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(bi(T.appName)),
        actions: [IconButton(tooltip: bi(('Delete account', 'اکاؤنٹ حذف کریں')), icon: const Icon(Icons.person_remove_outlined), onPressed: () async { final yes = await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: Text(bi(('Request account deletion?', 'اکاؤنٹ حذف کرنے کی درخواست؟'))), actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: Text(bi(('Cancel', 'منسوخ')))), FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(bi(('Request', 'درخواست'))))])); if (yes == true) { await Repo.requestAccountDeletion(); if (context.mounted) showOk(context, bi(('Deletion request submitted.', 'حذف کرنے کی درخواست جمع ہوگئی۔'))); } }), TextButton(onPressed: session.signOut, child: Text(bi(('Log out', 'لاگ آؤٹ'))))],
      ),
      body: Narrow(
        child: AsyncList<Map<String, dynamic>?>(
          load: Repo.myDoctorProfile,
          builder: (context, p, refresh) {
            final rejected = p?['verification_status'] == 'REJECTED';
            final scheme = Theme.of(context).colorScheme;
            return ListView(padding: const EdgeInsets.all(24), children: [
              const SizedBox(height: 24),
              Center(
                child: rejected
                    ? IconBadge(Icons.error_outline_rounded, color: scheme.error, size: 96)
                    : const PulseIcon(icon: Icons.hourglass_top_rounded, size: 80),
              ),
              const SizedBox(height: 20),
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
                ...[
                  Text(
                    bi(('Our team is checking your CNIC and degree. This usually takes less than 24 hours. Pull down to refresh.',
                        'ہماری ٹیم آپ کا شناختی کارڈ اور ڈگری چیک کر رہی ہے۔ عموماً 24 گھنٹے سے کم وقت لگتا ہے۔ تازہ کرنے کے لیے نیچے کھینچیں۔')),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.muted, height: 1.5),
                  ),
                  const SizedBox(height: 24),
                  SoftCard(
                    child: Column(children: [
                      for (final (i, (icon, label)) in const [
                        (Icons.upload_file_rounded, ('Documents received', 'دستاویزات موصول')),
                        (Icons.fact_check_rounded, ('Team verification', 'ٹیم کی جانب سے تصدیق')),
                        (Icons.campaign_rounded, ('Start receiving leads', 'لیڈز ملنا شروع')),
                      ].indexed)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(children: [
                            IconBadge(i == 0 ? Icons.check_rounded : icon,
                                color: i == 0 ? AppColors.success : (i == 1 ? AppColors.primary : AppColors.muted),
                                filled: i < 2, size: 36),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(bi(label),
                                  style: TextStyle(fontWeight: i == 1 ? FontWeight.w800 : FontWeight.w500,
                                      color: i == 2 ? AppColors.muted : AppColors.ink)),
                            ),
                            if (i == 1) Pill(tr('In progress', 'جاری ہے'), color: AppColors.primary),
                          ]),
                        ),
                    ]),
                  ),
                ],
              const SizedBox(height: 32),
              if (rejected)
                FilledButton(
                  onPressed: () => context.go('/doctor/register'),
                  child: Text(bi(('Fix & resubmit', 'درست کر کے دوبارہ جمع کریں'))),
                )
              else
                OutlinedButton(
                  onPressed: () async {
                    await refresh();
                    await session.reload(); // moves to the doctor portal once approved
                  },
                  child: Text(bi(('Check status', 'حالت دیکھیں'))),
                ),
            ]);
          },
        ),
      ),
    );
  }
}
