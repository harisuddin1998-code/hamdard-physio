import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config.dart';
import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../../data/session.dart';
import '../../widgets/common.dart';
import 'alert_prompt.dart';

typedef _HomeData = ({List<Appt> appts, List<Map<String, dynamic>> posts});

class PatientHome extends StatefulWidget {
  const PatientHome({super.key});
  @override
  State<PatientHome> createState() => _PatientHomeState();
}

class _PatientHomeState extends State<PatientHome> {
  final _list = GlobalKey<AsyncListState<_HomeData>>();
  late final RealtimeChannel _alerts, _appts;

  @override
  void initState() {
    super.initState();
    // Alerts and status changes appear without manual refresh.
    _alerts = Repo.watch('patient_alerts', 'patient_id', _refresh);
    _appts = Repo.watch('appointments', 'patient_id', _refresh);
  }

  @override
  void dispose() {
    sb.removeChannel(_alerts);
    sb.removeChannel(_appts);
    super.dispose();
  }

  void _refresh() => _list.currentState?.refresh();

  Future<_HomeData> _load() async {
    final r = await Future.wait([Repo.patientAppointments(), Repo.myPosts()]);
    return (appts: r[0] as List<Appt>, posts: r[1] as List<Map<String, dynamic>>);
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(bi(T.appName)),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'help') showOk(context, 'Helpline: ${AppConfig.helpline}');
              if (v == 'doctor') {
                session.wantsDoctor = true;
                context.go('/doctor/register');
              }
              if (v == 'logout') await session.signOut();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'help', child: Text('Help · مدد')),
              PopupMenuItem(value: 'doctor', child: Text('Register as physiotherapist')),
              PopupMenuItem(value: 'logout', child: Text('Log out · لاگ آؤٹ')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await context.push('/patient/new');
          _refresh();
        },
        icon: const Icon(Icons.add),
        label: Text(bi(T.postNeed)),
      ),
      body: Narrow(
        child: AsyncList<_HomeData>(
          key: _list,
          load: _load,
          builder: (context, d, refresh) {
            final prompts = d.appts.where((a) => a.pendingAlert != null).toList();
            final active = d.appts.where((a) => a.isActive && a.pendingAlert == null).toList();
            final past = d.appts.where((a) => !a.isActive).toList();
            final open = d.posts.where((p) => p['status'] == 'POSTED').toList();

            if (d.appts.isEmpty && d.posts.isEmpty) {
              return ListView(children: const [
                SizedBox(height: 80),
                EmptyState(Icons.healing_outlined,
                    ('Tell us about your pain and budget — a verified physio near you will accept.',
                        'اپنا درد اور بجٹ بتائیں — قریبی تصدیق شدہ فزیو آپ سے رابطہ کرے گا۔')),
              ]);
            }
            return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
              for (final a in prompts) ...[AlertPrompt(appt: a, onDone: refresh), const SizedBox(height: 12)],
              if (active.isNotEmpty) const SectionTitle(T.myAppointments),
              for (final a in active) _ApptCard(a),
              if (open.isNotEmpty) const SectionTitle(T.myRequests),
              for (final p in open) _OpenPostCard(p, onCancel: refresh),
              if (past.isNotEmpty) const SectionTitle(('History', 'سابقہ')),
              for (final a in past) _ApptCard(a),
            ]);
          },
        ),
      ),
    );
  }
}

class _ApptCard extends StatelessWidget {
  const _ApptCard(this.a);
  final Appt a;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Card(
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            leading: const CircleAvatar(child: Icon(Icons.medical_services_outlined)),
            title: Text(a.doctorName, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const SizedBox(height: 4),
              Text('${whenText(a.scheduledAt)} · ${rs(a.agreedRate)}'),
              const SizedBox(height: 6),
              StatusChip(a.status),
            ]),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/patient/appt/${a.id}'),
          ),
        ),
      );
}

class _OpenPostCard extends StatelessWidget {
  const _OpenPostCard(this.p, {required this.onCancel});
  final Map<String, dynamic> p;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: 12),
                Expanded(child: BiText(T.waitingForPhysio, style: Theme.of(context).textTheme.titleSmall)),
              ]),
              const SizedBox(height: 10),
              Text(p['condition_text'] as String, maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 4),
              Text('${rs(p['offered_rate'] as int)} / session · ${(p['areas'] as Map?)?['name'] ?? ''}',
                  style: Theme.of(context).textTheme.bodySmall),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () async {
                    if (await guarded(context, () => Repo.cancelPost(p['id'] as int))) onCancel();
                  },
                  child: const Text('Cancel request · منسوخ کریں'),
                ),
              ),
            ]),
          ),
        ),
      );
}
