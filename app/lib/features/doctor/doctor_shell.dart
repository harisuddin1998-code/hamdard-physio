import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../../data/session.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';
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
        titleSpacing: 16,
        title: Row(children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(gradient: AppColors.brandGradient, borderRadius: BorderRadius.circular(12)),
            child: Icon([Icons.campaign_rounded, Icons.event_note_rounded, Icons.account_balance_wallet_rounded][_tab],
                color: Colors.white, size: 20),
          ),
          const SizedBox(width: 12),
          Flexible(child: Text(bi([T.leads, T.appointments, T.wallet][_tab]), overflow: TextOverflow.ellipsis)),
        ]),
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
          NavigationDestination(
              icon: const Icon(Icons.campaign_outlined), selectedIcon: const Icon(Icons.campaign_rounded), label: T.leads.$1),
          NavigationDestination(
              icon: const Icon(Icons.event_note_outlined),
              selectedIcon: const Icon(Icons.event_note_rounded),
              label: T.appointments.$1),
          NavigationDestination(
              icon: const Icon(Icons.account_balance_wallet_outlined),
              selectedIcon: const Icon(Icons.account_balance_wallet_rounded),
              label: T.wallet.$1),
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
          separatorBuilder: (_, __) => const SizedBox(height: 14),
          itemBuilder: (context, i) => FadeSlideIn(
              delay: FadeSlideIn.stagger(i),
              child: _LeadCard(leads[i], onAccept: () => _accept(leads[i])),
            ),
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
    final c = conditionColor(l.conditionTag);
    final free = l.leadFee == 0;
    return SoftCard(
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // coloured top strip with condition + price
        Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [c.withValues(alpha: 0.14), c.withValues(alpha: 0.03)]),
          ),
          child: Row(children: [
            IconBadge(conditionIcon(l.conditionTag), color: c, size: 46, filled: true),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tag?.$1 ?? 'Physiotherapy', style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 13)),
                const SizedBox(height: 2),
                Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                  Text(rs(l.offeredRate),
                      style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: AppColors.ink, letterSpacing: -0.5)),
                  const Text(' / session', style: TextStyle(color: AppColors.muted, fontSize: 13)),
                ]),
              ]),
            ),
            Pill(ago(l.postedAt), icon: Icons.bolt_rounded, color: AppColors.accent),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(l.condition, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, height: 1.4)),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              Pill(l.firstName, icon: Icons.person_rounded, color: AppColors.ink),
              Pill('${l.area ?? 'Pinned location'}${l.distanceKm != null ? ' · ${l.distanceKm!.toStringAsFixed(1)} km' : ''}',
                  icon: Icons.place_rounded, color: AppColors.info),
              Pill('${slotLabels[l.slot]?.$1 ?? l.slot}${l.preferredDate != null ? ' · ${dateOnly(l.preferredDate)}' : ''}',
                  icon: Icons.schedule_rounded, color: AppColors.violet),
            ]),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(16)),
              child: Row(children: [
                Icon(free ? Icons.favorite_rounded : Icons.confirmation_number_rounded,
                    size: 18, color: free ? AppColors.success : AppColors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    free ? 'Existing patient · no fee' : 'Lead fee: ${rs(l.leadFee)} (one-time)',
                    style: TextStyle(color: free ? AppColors.success : AppColors.primaryDark, fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), boxShadow: AppColors.glow(AppColors.primary)),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size(130, 46)),
                    onPressed: onAccept,
                    icon: const Icon(Icons.check_circle_rounded, size: 18),
                    label: Text(T.accept.$1),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ]),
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
                padding: const EdgeInsets.only(bottom: 12),
                child: SoftCard(
                  padding: const EdgeInsets.all(14),
                  onTap: () async {
                    await context.push('/doctor/appt/${a.id}');
                    refresh();
                  },
                  child: Row(children: [
                    Container(
                      width: 48,
                      height: 48,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        gradient: a.isActive ? AppColors.brandGradient : null,
                        color: a.isActive ? null : AppColors.line,
                        shape: BoxShape.circle,
                      ),
                      child: Text(a.patientName.isEmpty ? '?' : a.patientName.characters.first.toUpperCase(),
                          style: TextStyle(
                              color: a.isActive ? Colors.white : AppColors.muted, fontWeight: FontWeight.w800, fontSize: 18)),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${a.patientName}${a.sessionNumber > 1 ? '  ·  session #${a.sessionNumber}' : ''}',
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                        const SizedBox(height: 3),
                        Row(children: [
                          const Icon(Icons.event_rounded, size: 14, color: AppColors.muted),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text('${whenText(a.scheduledAt)} · ${a.location}',
                                maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                          ),
                        ]),
                        const SizedBox(height: 8),
                        StatusChip(a.status),
                      ]),
                    ),
                    const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                  ]),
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
