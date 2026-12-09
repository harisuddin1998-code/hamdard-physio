import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../../data/session.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';
import 'admin_appt_card.dart';
import 'admin_queues.dart';

class AdminShell extends StatelessWidget {
  const AdminShell({super.key});

  static const _tabs = ['Overview', 'Doctors', 'Top-ups', 'Call queue', 'Live sessions', 'Disputes & flags'];

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: _tabs.length,
        child: Scaffold(
          appBar: AppBar(
            titleSpacing: 16,
            title: Row(children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(gradient: AppColors.nightGradient, borderRadius: BorderRadius.circular(12)),
                child: const Icon(Icons.dashboard_rounded, color: Colors.white, size: 20),
              ),
              const SizedBox(width: 12),
              const Flexible(child: Text('Hum-Dard Operations', overflow: TextOverflow.ellipsis)),
            ]),
            actions: [
              IconButton(
                  icon: const Icon(Icons.logout), tooltip: 'Log out', onPressed: SessionScope.of(context).signOut),
            ],
            bottom: TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [for (final t in _tabs) Tab(text: t)]),
          ),
          body: TabBarView(children: [
            const _Overview(),
            const DoctorQueue(),
            const TopupQueue(),
            _ApptQueue(
              load: () => Repo.adminAppointments(['PENDING_CALL']),
              empty: ('No appointments waiting for a call', 'کوئی کال باقی نہیں'),
            ),
            _ApptQueue(
              load: () => Repo.adminAppointments(['ACCEPTED', 'CALL_CONFIRMED', 'ARRIVED', 'COMPLETED']),
              empty: ('No live sessions', 'کوئی جاری سیشن نہیں'),
            ),
            _ApptQueue(
              load: () async {
                final r = await Future.wait([Repo.adminAppointments(['DISPUTED']), Repo.flaggedAppointments()]);
                final seen = <int>{};
                return [...r[0], ...r[1]].where((a) => seen.add(a.id)).toList();
              },
              empty: ('No open disputes or flags', 'کوئی تنازعہ نہیں'),
            ),
          ]),
        ),
      );
}

class _ApptQueue extends StatelessWidget {
  const _ApptQueue({required this.load, required this.empty});
  final Future<List<Appt>> Function() load;
  final (String, String) empty;

  @override
  Widget build(BuildContext context) => Narrow(
      maxWidth: 1180,
        child: AsyncList<List<Appt>>(
          load: load,
          empty: EmptyState(Icons.inbox_outlined, empty),
          builder: (context, list, refresh) => ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: list.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (_, i) => FadeSlideIn(
              delay: FadeSlideIn.stagger(i),
              child: AdminApptCard(list[i], onChanged: refresh),
            ),
          ),
        ),
      );
}

class _Overview extends StatelessWidget {
  const _Overview();

  @override
  Widget build(BuildContext context) => Narrow(
        maxWidth: 1440,
        child: AsyncList<Map<String, dynamic>>(
          load: Repo.adminStats,
          builder: (context, s, _) {
            var n = 0;
            // Tapping a queue tile jumps to its tab.
            Widget tile(String label, Object value, IconData icon, Color color, {bool alert = false, int? tab}) {
              final hot = alert && value != 0;
              return FadeSlideIn(
                delay: FadeSlideIn.stagger(n++, 45),
                child: SoftCard(
                  padding: const EdgeInsets.all(16),
                  color: hot ? color.withValues(alpha: 0.08) : null,
                  border: hot ? color.withValues(alpha: 0.35) : null,
                  onTap: tab == null ? null : () => DefaultTabController.of(context).animateTo(tab),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      IconBadge(icon, color: color, size: 38, filled: hot),
                      const Spacer(),
                      if (tab != null) Icon(Icons.arrow_outward_rounded, size: 16, color: AppColors.muted.withValues(alpha: 0.6)),
                    ]),
                    const Spacer(),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text('$value',
                          style: TextStyle(
                              fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: hot ? color : AppColors.ink)),
                    ),
                    Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppColors.muted, fontSize: 12.5, fontWeight: FontWeight.w500)),
                  ]),
                ),
              );
            }

            Widget grid(List<Widget> children) => GridView.extent(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  maxCrossAxisExtent: 300,
                  mainAxisSpacing: 16,
                  crossAxisSpacing: 16,
                  childAspectRatio: 1.72,
                  children: children,
                );

            return ListView(padding: const EdgeInsets.fromLTRB(24, 24, 24, 40), children: [
              Container(
                padding: const EdgeInsets.fromLTRB(28, 25, 28, 25),
                decoration: BoxDecoration(gradient: AppColors.nightGradient, borderRadius: BorderRadius.circular(28), boxShadow: AppColors.softShadow(1.25)),
                child: LayoutBuilder(builder: (context, constraints) => Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Container(width: 8, height: 8, decoration: const BoxDecoration(color: Color(0xFF5EEAD4), shape: BoxShape.circle)),
                      const SizedBox(width: 8),
                      Text('OPERATIONS CENTER', style: TextStyle(color: Colors.white.withValues(alpha: .72), fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
                    ]),
                    const SizedBox(height: 10),
                    Text('Good work starts with a clear view.', style: TextStyle(color: Colors.white, fontSize: constraints.maxWidth < 600 ? 22 : 29, fontWeight: FontWeight.w800, letterSpacing: -.7)),
                    const SizedBox(height: 6),
                    Text('Monitor care, keep requests moving, and take action where it matters.', style: TextStyle(color: Colors.white.withValues(alpha: .72), fontSize: 14)),
                  ])),
                  if (constraints.maxWidth > 560) ...[
                    const SizedBox(width: 20),
                    Container(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14), decoration: BoxDecoration(color: Colors.white.withValues(alpha: .09), borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white.withValues(alpha: .12))),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('LIVE NOW', style: TextStyle(color: Colors.white.withValues(alpha: .66), fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
                        const SizedBox(height: 5),
                        Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.monitor_heart_outlined, color: Color(0xFF5EEAD4), size: 19), const SizedBox(width: 8), Text('${s['live_sessions'] ?? 0} active sessions', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700))]),
                      ])),
                  ],
                ])),
              ),
              const SectionTitle(('Needs attention', 'فوری کام')),
              grid([
                tile('Doctors to verify', s['pending_doctors'], Icons.badge_rounded, AppColors.info, alert: true, tab: 1),
                tile('Top-ups to approve', s['pending_topups'], Icons.account_balance_wallet_rounded, AppColors.warning,
                    alert: true, tab: 2),
                tile('Calls to make', s['call_queue'], Icons.support_agent_rounded, AppColors.primary, alert: true, tab: 3),
                tile('Open disputes', s['open_disputes'], Icons.gavel_rounded, AppColors.danger, alert: true, tab: 5),
                tile('Open flags', s['open_flags'], Icons.flag_rounded, AppColors.accent, alert: true, tab: 5),
              ]),
              const SectionTitle(('Today at a glance', 'آج')),
              grid([
                tile('Live sessions', s['live_sessions'], Icons.directions_walk_rounded, AppColors.primary, tab: 4),
                tile('Posts today', s['posts_today'], Icons.campaign_rounded, AppColors.violet),
                tile('Settled today', s['settled_today'], Icons.task_alt_rounded, AppColors.success),
                tile('Revenue today', rs(s['revenue_today'] as num), Icons.trending_up_rounded, AppColors.success),
              ]),
              const SectionTitle(('Money', 'رقم')),
              grid([
                tile('Revenue (all time)', rs(s['revenue_total'] as num), Icons.savings_rounded, AppColors.primary),
                tile('Fees on hold', rs(s['held_total'] as num), Icons.lock_clock_rounded, AppColors.warning),
              ]),
            ]);
          },
        ),
      );
}
