import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/errors.dart';
import '../../core/format.dart';
import '../../data/repo.dart';
import '../../widgets/common.dart';

Future<void> openPrivateFile(BuildContext context, String bucket, String? path) async {
  if (path == null) return;
  try {
    await Repo.auditAdminAction('SENSITIVE_FILE_VIEW', targetType: bucket, targetId: path);
    final url = await Repo.signedUrl(bucket, path);
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

const _btn = Size(110, 44);

// ─────────────────────────── Doctor verification ───────────────────────────

class DoctorQueue extends StatelessWidget {
  const DoctorQueue({super.key});

  @override
  Widget build(BuildContext context) => Narrow(
        maxWidth: 900,
        child: AsyncList<List<Map<String, dynamic>>>(
          load: Repo.doctorQueue,
          empty: const EmptyState(Icons.badge_outlined, ('No doctors waiting for verification', 'کوئی درخواست نہیں')),
          builder: (context, list, refresh) => ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: list.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, i) {
              final d = list[i];
              Widget doc(String label, String key) => d[key] == null
                  ? const SizedBox.shrink()
                  : ActionChip(
                      avatar: const Icon(Icons.open_in_new, size: 16),
                      label: Text(label),
                      onPressed: () => openPrivateFile(context, 'doctor-docs', d[key] as String),
                    );
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(d['full_name'] as String, style: Theme.of(context).textTheme.titleMedium)),
                      Text(ago(parseDt(d['created_at'])), style: Theme.of(context).textTheme.bodySmall),
                    ]),
                    const SizedBox(height: 8),
                    InfoRow(Icons.phone, d['phone'] as String? ?? '-', trailing: CallButton(d['phone'] as String?)),
                    InfoRow(Icons.credit_card, 'CNIC ${d['cnic_number']}'),
                    InfoRow(Icons.school_outlined,
                        '${d['degree_title']} · ${d['experience_years']} yrs · license ${d['license_number'] ?? '—'}'),
                    InfoRow(Icons.place_outlined,
                        '${d['city']}: ${((d['areas'] as List?) ?? []).join(', ')} · radius ${d['travel_radius_km']} km'),
                    InfoRow(Icons.account_balance_outlined,
                        '${d['payout_method']} ${d['payout_account_no']} (${d['payout_account_title']})'),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      doc('CNIC front', 'cnic_front_path'),
                      doc('CNIC back', 'cnic_back_path'),
                      doc('Degree', 'degree_doc_path'),
                      doc('License', 'license_doc_path'),
                    ]),
                    const SizedBox(height: 12),
                    Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(minimumSize: _btn, foregroundColor: Theme.of(context).colorScheme.error),
                        onPressed: () async {
                          final reason = await askText(context, title: 'Reject — reason shown to doctor');
                          if (reason == null || !context.mounted) return;
                          if (await guarded(context, () => Repo.reviewDoctor(d['user_id'] as String, false, reason))) {
                            refresh();
                          }
                        },
                        child: const Text('Reject'),
                      ),
                      const SizedBox(width: 12),
                      FilledButton(
                        style: FilledButton.styleFrom(minimumSize: _btn),
                        onPressed: () async {
                          if (await guarded(context, () => Repo.reviewDoctor(d['user_id'] as String, true))) refresh();
                        },
                        child: const Text('Approve'),
                      ),
                    ]),
                  ]),
                ),
              );
            },
          ),
        ),
      );
}

// ─────────────────────────── Credential verification centre ───────────────────────────

Future<Map<String, dynamic>?> collectCredentialEvidence(BuildContext context, int id) async {
  final rows = await Repo.credentialChecklist(id);
  final checked = <String, bool>{for (final row in rows) row['requirement'] as String: false};
  if (!context.mounted) return null;
  final accepted = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(builder: (context, setState) => AlertDialog(
      title: const Text('Reviewer checklist'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('Confirm each item from official evidence before approving.'),
        ...checked.keys.map((item) => CheckboxListTile(
          value: checked[item], dense: true, title: Text(item),
          onChanged: (value) => setState(() => checked[item] = value ?? false),
        )),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
        FilledButton(onPressed: checked.values.every((value) => value) ? () => Navigator.pop(dialogContext, true) : null, child: const Text('Checklist complete')),
      ],
    )),
  );
  if (accepted != true) return null;
  final notes = await askText(context, title: 'Verification notes / official portal evidence');
  if (notes == null || notes.trim().length < 5) return null;
  return {'notes': notes.trim(), 'evidence': {'checklist': checked}};
}

class CredentialQueue extends StatelessWidget {
  const CredentialQueue({super.key});

  @override
  Widget build(BuildContext context) => Narrow(
        maxWidth: 980,
        child: AsyncList<List<Map<String, dynamic>>>(
          load: Repo.credentialQueue,
          empty: const EmptyState(Icons.verified_user_outlined, ('No credential reviews pending', 'اسناد کی کوئی جانچ باقی نہیں')),
          builder: (context, list, refresh) => ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: list.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, i) {
              final c = list[i];
              final id = c['id'] as int;
              final status = c['verification_status'] as String? ?? 'PENDING';
              return Card(child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text('${c['credential_type']} · $status', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
                    Text('Credential #$id', style: Theme.of(context).textTheme.bodySmall),
                  ]),
                  const SizedBox(height: 8),
                  InfoRow(Icons.badge_outlined, 'Registration: ${c['registration_number'] ?? '—'}'),
                  InfoRow(Icons.account_balance_outlined, 'Authority: ${c['issuing_authority'] ?? '—'}'),
                  InfoRow(Icons.school_outlined, '${c['qualification_name'] ?? '—'} · ${c['university'] ?? '—'}'),
                  InfoRow(Icons.event_outlined, 'Expiry: ${c['expires_at'] ?? 'No expiry recorded'}'),
                  const SizedBox(height: 8),
                  if (c['document_path'] != null) ActionChip(avatar: const Icon(Icons.lock_outline, size: 16), label: const Text('Open private evidence'), onPressed: () => openPrivateFile(context, 'doctor-docs', c['document_path'] as String)),
                  if (c['verification_portal_url'] != null) ActionChip(avatar: const Icon(Icons.open_in_browser, size: 16), label: const Text('Official regulator portal'), onPressed: () => launchUrl(Uri.parse(c['verification_portal_url'] as String), mode: LaunchMode.externalApplication)),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, children: [
                    OutlinedButton(onPressed: () async { final n = await askText(context, title: 'Additional documents — explain what is needed'); if (n != null && context.mounted && await guarded(context, () => Repo.reviewProfessionalCredential(id, 'ADDITIONAL_DOCUMENTS_REQUIRED', n))) refresh(); }, child: const Text('Request documents')),
                    OutlinedButton(onPressed: () async { final n = await askText(context, title: 'Reject credential — reason'); if (n != null && context.mounted && await guarded(context, () => Repo.reviewProfessionalCredential(id, 'REJECTED', n))) refresh(); }, child: const Text('Reject')),
                    FilledButton(onPressed: () async { try { final review = await collectCredentialEvidence(context, id); if (review != null && context.mounted && await guarded(context, () => Repo.reviewProfessionalCredential(id, 'VERIFIED', review['notes'] as String, evidence: Map<String, dynamic>.from(review['evidence'] as Map)))) refresh(); } catch (e) { if (context.mounted) showError(context, e); } }, child: const Text('Verify')),
                  ]),
                ]),
              ));
            },
          ),
        ),
      );
}

// ─────────────────────────── Wallet top-ups ───────────────────────────

class TopupQueue extends StatelessWidget {
  const TopupQueue({super.key});

  @override
  Widget build(BuildContext context) => Narrow(
        maxWidth: 900,
        child: AsyncList<List<Map<String, dynamic>>>(
          load: Repo.topupQueue,
          empty: const EmptyState(Icons.account_balance_wallet_outlined, ('No top-ups to approve', 'کوئی ری چارج باقی نہیں')),
          builder: (context, list, refresh) => ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: list.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, i) {
              final t = list[i];
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Text(rs(t['amount'] as int), style: Theme.of(context).textTheme.headlineSmall),
                      const SizedBox(width: 8),
                      Chip(label: Text(t['method'] as String), visualDensity: VisualDensity.compact),
                      const Spacer(),
                      Text(ago(parseDt(t['created_at'])), style: Theme.of(context).textTheme.bodySmall),
                    ]),
                    InfoRow(Icons.person_outline, '${t['doctor_name']} · ${t['doctor_phone']}'),
                    InfoRow(Icons.tag, 'TID ${t['txn_reference']} · from ${t['sender_account'] ?? '—'}'),
                    InfoRow(Icons.account_balance_wallet_outlined,
                        'Current wallet: ${rs(t['wallet_available'] as int?)} available, ${rs(t['wallet_held'] as int?)} held'),
                    const SizedBox(height: 8),
                    Row(children: [
                      TextButton.icon(
                        icon: const Icon(Icons.image_outlined),
                        label: const Text('View screenshot'),
                        onPressed: () => openPrivateFile(context, 'topup-proofs', t['screenshot_path'] as String),
                      ),
                      const Spacer(),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(minimumSize: _btn, foregroundColor: Theme.of(context).colorScheme.error),
                        onPressed: () async {
                          final reason = await askText(context, title: 'Reject top-up — reason');
                          if (reason == null || !context.mounted) return;
                          if (await guarded(context, () => Repo.reviewTopup(t['id'] as int, false, reason))) refresh();
                        },
                        child: const Text('Reject'),
                      ),
                      const SizedBox(width: 12),
                      FilledButton(
                        style: FilledButton.styleFrom(minimumSize: _btn),
                        onPressed: () async {
                          if (await guarded(context, () => Repo.reviewTopup(t['id'] as int, true))) {
                            if (context.mounted) showOk(context, 'Wallet credited');
                            refresh();
                          }
                        },
                        child: const Text('Approve'),
                      ),
                    ]),
                  ]),
                ),
              );
            },
          ),
        ),
      );
}
