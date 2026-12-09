import 'package:flutter/material.dart';

import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';
import 'admin_queues.dart' show openPrivateFile;

/// One appointment as Ops sees it: both parties' contacts, details to verify, flags, dispute, and the
/// actions valid for its current status (call confirm, settle, refund, resolve dispute/flags).
class AdminApptCard extends StatelessWidget {
  const AdminApptCard(this.a, {super.key, required this.onChanged});
  final Appt a;
  final VoidCallback onChanged;

  Future<void> _do(BuildContext context, Future<void> Function() action, String ok) async {
    if (await guarded(context, action)) {
      if (context.mounted) showOk(context, ok);
      onChanged();
    }
  }

  Future<void> _confirmCall(BuildContext context, {bool withChanges = false}) async {
    DateTime? at;
    int? rate;
    if (withChanges) {
      at = await pickDateTime(context, initial: a.scheduledAt?.toLocal());
      if (!context.mounted) return;
      final r = await askText(context, title: 'Corrected rate (leave empty to keep ${rs(a.agreedRate)})', required: false);
      rate = int.tryParse(r ?? '');
      if (!context.mounted) return;
    }
    await _do(context, () => Repo.confirmCall(a.id, at: at, rate: rate), 'Call confirmed');
  }

  Future<void> _settle(BuildContext context) async {
    final note = await askText(context, title: 'Settle: charge the held lead fee (${rs(a.leadFee)})', hint: 'Note');
    if (note != null && context.mounted) await _do(context, () => Repo.settle(a.id, note), 'Settled');
  }

  Future<void> _refund(BuildContext context) async {
    final note = await askText(context,
        title: 'Refund ${rs(a.leadFee)} to doctor', hint: 'Reason: fake lead / no-show / cancelled …');
    if (note != null && context.mounted) await _do(context, () => Repo.refund(a.id, note), 'Refunded to doctor wallet');
  }

  Future<void> _resolveDispute(BuildContext context, String resolution) async {
    final note = await askText(context, title: resolution == 'SETTLE' ? 'Resolve: settle (charge fee)' : 'Resolve: refund doctor');
    if (note != null && context.mounted) {
      await _do(context, () => Repo.resolveDispute(a.dispute!['id'] as int, resolution, note), 'Dispute resolved');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = a.status;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    const small = Size(0, 40);
    final hasHold = a.leadFee > 0 && a.settledAt == null;
    final offered = a.post?['offered_rate'] as int?;

    return SoftCard(
        padding: const EdgeInsets.all(16),
        border: s == 'DISPUTED' ? AppColors.danger.withValues(alpha: 0.35) : null,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            IconBadge(conditionIcon(a.post?['condition_tag'] as String?),
                color: conditionColor(a.post?['condition_tag'] as String?), size: 38),
            const SizedBox(width: 10),
            Text('#${a.id}', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(width: 10),
            StatusChip(s),
            const Spacer(),
            Pill(a.leadFee > 0 ? 'Fee ${rs(a.leadFee)}' : (a.isLeadSession ? 'No fee' : 'Repeat #${a.sessionNumber}'),
                color: a.leadFee > 0 ? AppColors.accent : AppColors.muted),
          ]),
          const Divider(height: 20),
          _party('Patient', a.patientName, a.patientPhone, context),
          if (a.identity != null) ...[
            InfoRow(Icons.badge_outlined,
                'CNIC ${a.identity!['cnic_number']}  ·  ${a.identity!['gender']}   — verify on the confirmation call'),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('Patient CNIC photo'),
                onPressed: () => openPrivateFile(context, 'patient-ids', a.identity!['cnic_front_path'] as String?),
              ),
            ),
          ] else if (a.patientGender != null)
            InfoRow(Icons.person_outline, a.patientGender!),
          if (a.medicalHistory != null) InfoRow(Icons.medical_information_outlined, 'Medical history: ${a.medicalHistory}'),
          _party('Doctor', a.doctorName, a.doctorPhone, context),
          const SizedBox(height: 6),
          InfoRow(Icons.event, whenText(a.scheduledAt)),
          InfoRow(
            Icons.payments_outlined,
            'Agreed ${rs(a.agreedRate)}${offered != null && offered != a.agreedRate ? '  (patient offered ${rs(offered)})' : ''}',
          ),
          if (a.location.isNotEmpty) InfoRow(Icons.place_outlined, a.location),
          if (a.condition != null) InfoRow(Icons.healing_outlined, a.condition!),
          if (a.doctorNotes != null) InfoRow(Icons.sticky_note_2_outlined, 'Doctor note: ${a.doctorNotes}'),
          if (a.cancelReason != null) InfoRow(Icons.cancel_outlined, 'Cancelled: ${a.cancelReason}'),
          if (a.pendingAlert != null)
            InfoRow(Icons.notifications_active_outlined,
                'Waiting on patient: ${a.pendingAlert!['type'] == 'ARRIVAL_CHECK' ? 'arrival check' : 'completion check'} (${ago(parseDt(a.pendingAlert!['sent_at']))})'),

          // Flags
          for (final f in a.openFlags)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(14)),
              child: Row(children: [
                const Icon(Icons.flag_rounded, color: AppColors.accent, size: 20),
                const SizedBox(width: 8),
                Expanded(child: Text('${f['type']}: ${f['details'] ?? ''}  · ${ago(parseDt(f['created_at']))}')),
                TextButton(
                  onPressed: () async {
                    final note = await askText(context, title: 'Resolve flag — what was done?');
                    if (note != null && context.mounted) {
                      await _do(context, () => Repo.resolveFlag(f['id'] as int, note), 'Flag resolved');
                    }
                  },
                  child: const Text('Resolve'),
                ),
              ]),
            ),

          // Dispute
          if (a.dispute != null && a.dispute!['resolution'] == null)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.danger.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.danger.withValues(alpha: 0.25)),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  '${a.dispute!['raised_by_doctor'] == true ? 'Doctor' : 'Patient'} reported: '
                  '${disputeReasons[a.dispute!['reason']]?.$1 ?? a.dispute!['reason']}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                if ((a.dispute!['description'] as String?)?.isNotEmpty ?? false) Text('"${a.dispute!['description']}"'),
              ]),
            ),

          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.end, children: [
            if (s == 'PENDING_CALL') ...[
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: small),
                icon: const Icon(Icons.verified_outlined),
                label: const Text('Mark Call Confirmed'),
                onPressed: () => _confirmCall(context),
              ),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: small),
                onPressed: () => _confirmCall(context, withChanges: true),
                child: const Text('Confirm with changes'),
              ),
            ],
            if (s == 'DISPUTED' && a.dispute != null) ...[
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: small),
                onPressed: () => _resolveDispute(context, 'SETTLE'),
                child: const Text('Resolve: settle'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: small, backgroundColor: scheme.error),
                onPressed: () => _resolveDispute(context, 'REFUND'),
                child: const Text('Resolve: refund doctor'),
              ),
            ],
            if (const {'CALL_CONFIRMED', 'ARRIVED', 'COMPLETED'}.contains(s) || (s == 'CANCELLED' && hasHold))
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: small),
                onPressed: () => _settle(context),
                child: const Text('Manual settle'),
              ),
            if (const {'ACCEPTED', 'PENDING_CALL', 'CALL_CONFIRMED', 'ARRIVED', 'COMPLETED'}.contains(s) ||
                (s == 'CANCELLED' && hasHold))
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: small, foregroundColor: scheme.error),
                onPressed: () => _refund(context),
                child: Text(hasHold ? 'Refund ${rs(a.leadFee)}' : 'Close (refund)'),
              ),
          ]),
        ]),
    );
  }

  Widget _party(String role, String name, String? phone, BuildContext context) => InfoRow(
        role == 'Patient' ? Icons.person_outline : Icons.medical_services_outlined,
        '$role: $name${phone != null ? '  ·  $phone' : ''}',
        trailing: CallButton(phone),
      );
}
