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
import 'admin_settings.dart';

class AdminShell extends StatelessWidget {
  const AdminShell({super.key});

  static const _tabs = [
    'Overview',
    'Doctors',
    'Credentials',
    'Top-ups',
    'Call queue',
    'Live sessions',
    'Disputes & flags',
    'Settings'
  ];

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
                decoration: BoxDecoration(
                    gradient: AppColors.nightGradient,
                    borderRadius: BorderRadius.circular(12)),
                child: const Icon(Icons.dashboard_rounded,
                    color: Colors.white, size: 20),
              ),
              const SizedBox(width: 12),
              const Flexible(
                  child: Text('Hum-Dard Operations',
                      overflow: TextOverflow.ellipsis)),
            ]),
            actions: [
              IconButton(
                  icon: const Icon(Icons.logout),
                  tooltip: 'Log out',
                  onPressed: SessionScope.of(context).signOut),
            ],
            bottom: TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [for (final t in _tabs) Tab(text: t)]),
          ),
          body: Column(children: [
            Builder(
                builder: (context) => OpsAlerts(
                    openSettings: () => DefaultTabController.of(context).animateTo(_tabs.length - 1))),
            Expanded(
                child: TabBarView(children: [
            const _Overview(),
            const DoctorQueue(),
            const CredentialQueue(),
            const TopupQueue(),
            _ApptQueue(
              load: () => Repo.adminAppointments(['PENDING_CALL']),
              empty: (
                'No appointments waiting for a call',
                'کوئی کال باقی نہیں'
              ),
            ),
            _ApptQueue(
              load: () => Repo.adminAppointments(
                  ['ACCEPTED', 'CALL_CONFIRMED', 'ARRIVED', 'COMPLETED']),
              empty: ('No live sessions', 'کوئی جاری سیشن نہیں'),
            ),
            _ApptQueue(
              load: () async {
                final r = await Future.wait([
                  Repo.adminAppointments(['DISPUTED']),
                  Repo.flaggedAppointments()
                ]);
                final seen = <int>{};
                return [...r[0], ...r[1]].where((a) => seen.add(a.id)).toList();
              },
              empty: ('No open disputes or flags', 'کوئی تنازعہ نہیں'),
            ),
            const AdminSettings(),
          ])),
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

  static const queues = [
    (
      'Doctor verification',
      'pending_doctors',
      Icons.badge_outlined,
      AppColors.info,
      1
    ),
    (
      'Wallet top-ups',
      'pending_topups',
      Icons.wallet_outlined,
      AppColors.warning,
      2
    ),
    (
      'Appointment calls',
      'call_queue',
      Icons.headset_mic_outlined,
      AppColors.primary,
      3
    ),
    (
      'Disputed sessions',
      'open_disputes',
      Icons.gavel_outlined,
      AppColors.danger,
      5
    ),
    (
      'Flagged sessions',
      'open_flags',
      Icons.flag_outlined,
      AppColors.violet,
      5
    ),
  ];

  @override
  Widget build(BuildContext context) => Narrow(
        maxWidth: 1280,
        child: AsyncList<Map<String, dynamic>>(
          load: Repo.adminStats,
          builder: (context, stats, refresh) {
            final tabs = DefaultTabController.of(context);
            final active =
                queues.where((q) => (stats[q.$2] as num? ?? 0) > 0).length;
            final queuePanel = SoftCard(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Column(children: [
                Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(children: [
                      const Expanded(
                          child: Text('Work queues',
                              style: TextStyle(
                                  fontWeight: FontWeight.w800, fontSize: 21))),
                      Pill('$active pending',
                          color: active == 0
                              ? AppColors.primaryDark
                              : AppColors.warning),
                    ])),
                const SizedBox(height: 12),
                for (final q in queues)
                  ListTile(
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 20, vertical: 3),
                    leading: IconBadge(q.$3, color: q.$4, size: 40),
                    title: Text(q.$1),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text('${stats[q.$2] ?? '—'}',
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w700)),
                      const SizedBox(width: 10),
                      const Icon(Icons.chevron_right, size: 18),
                    ]),
                    onTap: () => tabs.animateTo(q.$5),
                  ),
              ]),
            );
            final finance = SoftCard(
              color: const Color(0xffe0f0e8),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(Icons.account_balance_outlined,
                        color: AppColors.primaryDark, size: 28),
                    const SizedBox(height: 14),
                    const Text('Revenue today'),
                    Text(rs(stats['revenue_today']),
                        style: const TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 32)),
                    const Divider(height: 30),
                    for (final item in [
                      ('Lifetime revenue', 'revenue_total'),
                      ('Fees on hold', 'held_total')
                    ])
                      Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              spacing: 12,
                              children: [
                                Text(item.$1),
                                Text(rs(stats[item.$2]),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold))
                              ])),
                  ]),
            );
            return LayoutBuilder(
                builder: (context, box) => ListView(
                      padding: EdgeInsets.all(box.maxWidth >= 800 ? 28 : 14),
                      children: [
                        SoftCard(
                            gradient: AppColors.nightGradient,
                            padding: const EdgeInsets.all(24),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(children: [
                                    Expanded(
                                        child: Text(dateOnly(DateTime.now()),
                                            style: const TextStyle(
                                                color: Color(0xffa9d5ca),
                                                fontWeight: FontWeight.w600))),
                                    IconButton(
                                        tooltip: 'Refresh overview',
                                        color: Colors.white,
                                        onPressed: refresh,
                                        icon:
                                            const Icon(Icons.refresh_rounded)),
                                  ]),
                                  Text(
                                      active == 0
                                          ? 'All queues clear'
                                          : '$active ${active == 1 ? 'queue needs' : 'queues need'} attention',
                                      style: TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w800,
                                          fontSize:
                                              box.maxWidth < 600 ? 32 : 48,
                                          letterSpacing: -1.6)),
                                  const Divider(
                                      height: 32, color: Colors.white24),
                                  Wrap(spacing: 48, runSpacing: 14, children: [
                                    for (final metric in [
                                      ('Posts today', 'posts_today'),
                                      ('Settled today', 'settled_today')
                                    ])
                                      Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text('${stats[metric.$2] ?? '—'}',
                                                style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 26,
                                                    fontWeight:
                                                        FontWeight.w700)),
                                            Text(metric.$1,
                                                style: const TextStyle(
                                                    color: Color(0xffbadad2))),
                                          ]),
                                  ]),
                                ])),
                        const SizedBox(height: 18),
                        Builder(builder: (context) {
                          final side = Column(children: [
                            SoftCard(
                                onTap: () => tabs.animateTo(4),
                                child: Row(children: [
                                  const IconBadge(Icons.monitor_heart_outlined,
                                      color: AppColors.primaryDark),
                                  const SizedBox(width: 12),
                                  const Expanded(child: Text('Live sessions')),
                                  Text('${stats['live_sessions'] ?? '—'}',
                                      style: const TextStyle(
                                          fontSize: 22,
                                          fontWeight: FontWeight.w800)),
                                  const Icon(Icons.chevron_right, size: 18),
                                ])),
                            const SizedBox(height: 16),
                            finance,
                          ]);
                          if (box.maxWidth < 800)
                            return Column(children: [
                              queuePanel,
                              const SizedBox(height: 16),
                              side
                            ]);
                          return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(flex: 3, child: queuePanel),
                                const SizedBox(width: 18),
                                Expanded(flex: 2, child: side),
                              ]);
                        }),
                      ],
                    ));
          },
        ),
      );
}
