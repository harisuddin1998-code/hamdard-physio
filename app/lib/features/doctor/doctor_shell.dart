import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../../data/session.dart';
import '../../widgets/common.dart';
import 'wallet_tab.dart';

class DoctorShell extends StatefulWidget {
  const DoctorShell({super.key});
  @override
  State<DoctorShell> createState() => _DoctorShellState();
}

class _DoctorShellState extends State<DoctorShell> {
  int _tab = 0;
  final _apptsKey = GlobalKey<AsyncListState<List<Appt>>>();

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(bi([T.leads, T.appointments, T.wallet][_tab])),
        actions: [
          IconButton(
            tooltip: 'My patients (repeat sessions)',
            icon: const Icon(Icons.people_alt_outlined),
            onPressed: () => context.push('/doctor/patients'),
          ),
          IconButton(
            tooltip: 'Service area & settings',
            icon: const Icon(Icons.tune),
            onPressed: () => context.push('/doctor/settings'),
          ),
          IconButton(tooltip: 'Log out', icon: const Icon(Icons.logout), onPressed: session.signOut),
        ],
      ),
      body: Narrow(
        child: IndexedStack(index: _tab, children: [
          _LeadsTab(onAccepted: (id) async {
            setState(() => _tab = 1);
            _apptsKey.currentState?.refresh();
            await context.push('/doctor/appt/$id');
            _apptsKey.currentState?.refresh();
          }),
          _AppointmentsTab(listKey: _apptsKey),
          const WalletTab(),
        ]),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          NavigationDestination(icon: const Icon(Icons.campaign_outlined), label: T.leads.$1),
          NavigationDestination(icon: const Icon(Icons.event_note_outlined), label: T.appointments.$1),
          NavigationDestination(icon: const Icon(Icons.account_balance_wallet_outlined), label: T.wallet.$1),
        ],
      ),
    );
  }
}

// ─────────────────────────── Leads feed ───────────────────────────

class _LeadsTab extends StatefulWidget {
  const _LeadsTab({required this.onAccepted});
  final ValueChanged<int> onAccepted;
  @override
  State<_LeadsTab> createState() => _LeadsTabState();
}

class _LeadsTabState extends State<_LeadsTab> {
  final _key = GlobalKey<AsyncListState<List<Lead>>>();

  Future<void> _accept(Lead l) async {
    final fee = l.leadFee;
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Accept this lead? · لیڈ قبول کریں؟'),
        content: Text(fee == 0
            ? 'This is your existing patient — no platform fee.'
            : '${rs(fee)} will be held from your wallet and deducted only after the patient confirms the first '
                'session. Fake leads / no-shows are refunded by our team.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(100, 44)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Accept'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    try {
      final id = await Repo.acceptLead(l.postId);
      if (!mounted) return;
      showOk(context, 'Lead accepted! Fill in the appointment details · تفصیلات درج کریں');
      _key.currentState?.refresh();
      widget.onAccepted(id);
    } catch (e) {
      if (!mounted) return;
      showError(context, e);
      _key.currentState?.refresh();
    }
  }

  @override
  Widget build(BuildContext context) => AsyncList<List<Lead>>(
        key: _key,
        load: Repo.leadFeed,
        empty: const EmptyState(Icons.campaign_outlined,
            ('No new leads in your area right now. Pull down to refresh.', 'ابھی آپ کے علاقے میں کوئی نئی لیڈ نہیں۔')),
        builder: (context, leads, _) => ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: leads.length,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (context, i) => _LeadCard(leads[i], onAccept: () => _accept(leads[i])),
        ),
      );
}

class _LeadCard extends StatelessWidget {
  const _LeadCard(this.l, {required this.onAccept});
  final Lead l;
  final VoidCallback onAccept;

  @override
  Widget build(BuildContext context) {
    final tag = conditionTags[l.conditionTag];
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(rs(l.offeredRate), style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            const Text(' / session'),
            const Spacer(),
            Text(ago(l.postedAt), style: Theme.of(context).textTheme.bodySmall),
          ]),
          const SizedBox(height: 6),
          if (tag != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Chip(label: Text(tag.$1), visualDensity: VisualDensity.compact),
            ),
          Text(l.condition, maxLines: 3, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 10),
          InfoRow(Icons.person_outline, l.firstName),
          InfoRow(Icons.place_outlined,
              '${l.area ?? 'Pinned location'}${l.distanceKm != null ? ' · ${l.distanceKm!.toStringAsFixed(1)} km away' : ''}'),
          InfoRow(Icons.schedule,
              '${slotLabels[l.slot]?.$1 ?? l.slot}${l.preferredDate != null ? ' · ${dateOnly(l.preferredDate)}' : ''}'),
          const Divider(height: 24),
          Row(children: [
            Expanded(
              child: Text(
                l.leadFee == 0 ? 'Existing patient · no fee' : 'Lead fee: ${rs(l.leadFee)} (one-time)',
                style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w600),
              ),
            ),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(120, 44)),
              onPressed: onAccept,
              child: Text(T.accept.$1),
            ),
          ]),
        ]),
      ),
    );
  }
}

// ─────────────────────────── Appointments ───────────────────────────

class _AppointmentsTab extends StatelessWidget {
  const _AppointmentsTab({required this.listKey});
  final GlobalKey<AsyncListState<List<Appt>>> listKey;

  @override
  Widget build(BuildContext context) => AsyncList<List<Appt>>(
        key: listKey,
        load: Repo.doctorAppointments,
        empty: const EmptyState(Icons.event_note_outlined, ('No appointments yet', 'ابھی کوئی اپائنٹمنٹ نہیں')),
        builder: (context, appts, refresh) {
          final active = appts.where((a) => a.isActive).toList();
          final past = appts.where((a) => !a.isActive).toList();
          Widget tile(Appt a) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    title: Text('${a.patientName}${a.sessionNumber > 1 ? '  ·  session #${a.sessionNumber}' : ''}',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${whenText(a.scheduledAt)} · ${a.location}'),
                      const SizedBox(height: 6),
                      StatusChip(a.status),
                    ]),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      await context.push('/doctor/appt/${a.id}');
                      refresh();
                    },
                  ),
                ),
              );
          return ListView(padding: const EdgeInsets.all(16), children: [
            if (active.isNotEmpty) const SectionTitle(('Active', 'جاری')),
            ...active.map(tile),
            if (past.isNotEmpty) const SectionTitle(('Past', 'سابقہ')),
            ...past.map(tile),
          ]);
        },
      );
}
