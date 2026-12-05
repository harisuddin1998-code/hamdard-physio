import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../../widgets/common.dart';
import 'alert_prompt.dart';

/// Active appointment tracker with live status + the 2-tap prompts.
class PatientAppointmentScreen extends StatefulWidget {
  const PatientAppointmentScreen({super.key, required this.id});
  final int id;
  @override
  State<PatientAppointmentScreen> createState() => _PatientAppointmentScreenState();
}

class _PatientAppointmentScreenState extends State<PatientAppointmentScreen> {
  final _list = GlobalKey<AsyncListState<Appt>>();
  late final RealtimeChannel _a, _b;

  @override
  void initState() {
    super.initState();
    _a = Repo.watch('appointments', 'patient_id', _refresh);
    _b = Repo.watch('patient_alerts', 'patient_id', _refresh);
  }

  @override
  void dispose() {
    sb.removeChannel(_a);
    sb.removeChannel(_b);
    super.dispose();
  }

  void _refresh() => _list.currentState?.refresh();

  Future<Appt> _load() async => (await Repo.patientAppointments()).firstWhere((a) => a.id == widget.id);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('Appointment #${widget.id}')),
        body: Narrow(
          child: AsyncList<Appt>(
            key: _list,
            load: _load,
            builder: (context, a, refresh) => ListView(padding: const EdgeInsets.all(16), children: [
              if (a.pendingAlert != null) ...[AlertPrompt(appt: a, onDone: refresh), const SizedBox(height: 16)],
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      const CircleAvatar(radius: 24, child: Icon(Icons.medical_services_outlined)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(a.doctorName, style: Theme.of(context).textTheme.titleMedium),
                          Text('${a.doctor['degree'] ?? ''} · ${a.doctor['experience_years'] ?? 0} yrs experience',
                              style: Theme.of(context).textTheme.bodySmall),
                        ]),
                      ),
                      if (a.isActive) CallButton(a.doctorPhone),
                    ]),
                    const Divider(height: 28),
                    InfoRow(Icons.event, whenText(a.scheduledAt)),
                    InfoRow(Icons.payments_outlined, '${rs(a.agreedRate)} per session (pay physio directly)'),
                    if (a.sessionNumber > 1) InfoRow(Icons.repeat, 'Session #${a.sessionNumber}'),
                    if (a.condition != null) InfoRow(Icons.healing_outlined, a.condition!),
                  ]),
                ),
              ),
              const SectionTitle(('Progress', 'پیش رفت')),
              Card(child: Padding(padding: const EdgeInsets.all(16), child: _Timeline(a))),
              const SizedBox(height: 16),
              if (a.status == 'DISPUTED')
                Card(
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('Our operations team is reviewing this and will call you. '
                        '· ہماری ٹیم اس کا جائزہ لے رہی ہے اور آپ کو کال کرے گی۔'),
                  ),
                ),
              Center(child: Text('Need help? ${AppConfig.helpline}', style: Theme.of(context).textTheme.bodySmall)),
            ]),
          ),
        ),
      );
}

class _Timeline extends StatelessWidget {
  const _Timeline(this.a);
  final Appt a;

  @override
  Widget build(BuildContext context) {
    const order = ['ACCEPTED', 'PENDING_CALL', 'CALL_CONFIRMED', 'ARRIVED', 'COMPLETED', 'SETTLED'];
    final idx = order.indexOf(a.status);
    final steps = <(Bi, DateTime?)>[
      (('Physiotherapist accepted', 'فزیو نے قبول کیا'), a.createdAt),
      (('Visit time proposed', 'وقت تجویز کیا گیا'), a.scheduledAt != null ? a.createdAt : null),
      (('Confirmed by our team', 'ٹیم نے تصدیق کی'), a.callConfirmedAt),
      (('Physio arrived', 'فزیو پہنچ گئے'), a.arrivedAt),
      (('Session ended', 'سیشن ختم'), a.endedAt),
      (('Completed', 'مکمل'), a.settledAt),
    ];
    final scheme = Theme.of(context).colorScheme;
    return Column(children: [
      for (var i = 0; i < steps.length; i++)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Column(children: [
            Icon(i <= idx ? Icons.check_circle : Icons.radio_button_unchecked,
                color: i <= idx ? scheme.primary : scheme.outline, size: 22),
            if (i < steps.length - 1)
              Container(width: 2, height: 28, color: i < idx ? scheme.primary : scheme.outlineVariant),
          ]),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Text(bi(steps[i].$1),
                  style: TextStyle(
                      fontWeight: i == idx ? FontWeight.w700 : FontWeight.w400,
                      color: i <= idx ? null : scheme.onSurfaceVariant)),
            ),
          ),
          if (steps[i].$2 != null && i <= idx)
            Text(ago(steps[i].$2), style: Theme.of(context).textTheme.bodySmall),
        ]),
      if (idx < 0) ...[
        const SizedBox(height: 8),
        StatusChip(a.status),
      ],
    ]);
  }
}
