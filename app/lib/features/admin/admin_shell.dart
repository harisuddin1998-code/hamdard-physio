import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../../data/session.dart';
import '../../widgets/common.dart';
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
            title: const Text('Hum-Dard Operations'),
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
        maxWidth: 900,
        child: AsyncList<List<Appt>>(
          load: load,
          empty: EmptyState(Icons.inbox_outlined, empty),
          builder: (context, list, refresh) => ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: list.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (_, i) => AdminApptCard(list[i], onChanged: refresh),
          ),
        ),
      );
}

class _Overview extends StatelessWidget {
  const _Overview();

  @override
  Widget build(BuildContext context) => Narrow(
        maxWidth: 900,
        child: AsyncList<Map<String, dynamic>>(
          load: Repo.adminStats,
          builder: (context, s, _) {
            // Tapping a queue tile jumps to its tab.
            Widget tile(String label, Object value, IconData icon, {bool alert = false, int? tab}) => Card(
                  color: alert && value != 0 ? Theme.of(context).colorScheme.errorContainer : null,
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: tab == null ? null : () => DefaultTabController.of(context).animateTo(tab),
                    child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(icon, size: 20),
                      const SizedBox(height: 8),
                      Text('$value', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                      Text(label, style: Theme.of(context).textTheme.bodySmall),
                    ]),
                    ),
                  ),
                );
            return GridView.extent(
              padding: const EdgeInsets.all(16),
              maxCrossAxisExtent: 220,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.4,
              children: [
                tile('Doctors to verify', s['pending_doctors'], Icons.badge_outlined, alert: true, tab: 1),
                tile('Top-ups to approve', s['pending_topups'], Icons.account_balance_wallet_outlined, alert: true, tab: 2),
                tile('Calls to make', s['call_queue'], Icons.support_agent, alert: true, tab: 3),
                tile('Open disputes', s['open_disputes'], Icons.gavel, alert: true, tab: 5),
                tile('Open flags', s['open_flags'], Icons.flag_outlined, alert: true, tab: 5),
                tile('Live sessions', s['live_sessions'], Icons.directions_walk, tab: 4),
                tile('Posts today', s['posts_today'], Icons.campaign_outlined),
                tile('Settled today', s['settled_today'], Icons.task_alt),
                tile('Revenue today', rs(s['revenue_today'] as num), Icons.trending_up),
                tile('Revenue (all time)', rs(s['revenue_total'] as num), Icons.savings_outlined),
                tile('Fees on hold', rs(s['held_total'] as num), Icons.lock_clock),
              ],
            );
          },
        ),
      );
}
