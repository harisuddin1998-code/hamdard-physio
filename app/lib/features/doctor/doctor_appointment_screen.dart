import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../../widgets/common.dart';

/// Appointment form + "Session End" + cancel / report fake lead.
class DoctorAppointmentScreen extends StatefulWidget {
  const DoctorAppointmentScreen({super.key, required this.id});
  final int id;
  @override
  State<DoctorAppointmentScreen> createState() => _DoctorAppointmentScreenState();
}

class _DoctorAppointmentScreenState extends State<DoctorAppointmentScreen> {
  final _key = GlobalKey<AsyncListState<Appt>>();

  Future<Appt> _load() async => (await Repo.doctorAppointments()).firstWhere((a) => a.id == widget.id);

  Future<void> _run(Future<void> Function() action, String okMsg) async {
    if (await guarded(context, action)) {
      if (mounted) showOk(context, okMsg);
      _key.currentState?.refresh();
    }
  }

  Future<void> _endSession(Appt a) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(bi(T.sessionEnd)),
        content: Text('The patient will be asked to confirm the session was completed.'
            '${a.leadFee > 0 ? ' Once confirmed, the ${rs(a.leadFee)} lead fee on hold is charged.' : ''}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not yet')),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(100, 44)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('End session'),
          ),
        ],
      ),
    );
    if (yes == true) await _run(() => Repo.endSession(a.id), 'Patient asked to confirm · مریض سے تصدیق مانگی گئی');
  }

  Future<void> _cancel(Appt a) async {
    final reason = await askText(context, title: 'Why are you cancelling?', hint: 'Reason (required)');
    if (reason != null) {
      await _run(() => Repo.cancelAppointment(a.id, reason),
          'Cancelled. Our team will review the held fee · ٹیم فیس کا جائزہ لے گی');
    }
  }

  Future<void> _reportFake(Appt a) async {
    final desc = await askText(context,
        title: 'Report fake lead / no-show', hint: 'What happened? e.g. phone off, wrong address');
    if (desc != null) {
      await _run(() => Repo.reportFakeLead(a.id, desc), 'Reported. Ops will verify and refund if confirmed.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('Appointment #${widget.id}')),
        body: Narrow(
          child: AsyncList<Appt>(
            key: _key,
            load: _load,
            builder: (context, a, refresh) {
              final s = a.status;
              return ListView(padding: const EdgeInsets.all(16), children: [
                Row(children: [StatusChip(s), const Spacer(), if (a.sessionNumber > 1) Text('Session #${a.sessionNumber}')]),
                const SizedBox(height: 12),
                _PatientCard(a),
                const SizedBox(height: 16),
                if (s == 'ACCEPTED' || s == 'PENDING_CALL')
                  _AppointmentForm(
                    a,
                    onSubmit: (at, rate, notes) => _run(() => Repo.submitDetails(a.id, at, rate, notes),
                        'Details sent. Our team will confirm with the patient · ٹیم مریض سے تصدیق کرے گی'),
                  ),
                if (s == 'PENDING_CALL') const _Note(Icons.support_agent, 'Awaiting ops confirmation call with the patient.'),
                if (s == 'CALL_CONFIRMED' || s == 'ARRIVED') ...[
                  InfoRow(Icons.event, whenText(a.scheduledAt)),
                  InfoRow(Icons.payments_outlined, '${rs(a.agreedRate)} per session — collect from patient'),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(60)),
                    icon: const Icon(Icons.stop_circle_outlined),
                    label: Text(bi(T.sessionEnd)),
                    onPressed: () => _endSession(a),
                  ),
                ],
                if (s == 'COMPLETED') const _Note(Icons.hourglass_top, 'Waiting for the patient to confirm the session.'),
                if (s == 'DISPUTED') _Note(Icons.gavel, 'Under review by ops: ${a.dispute?['reason'] ?? ''}'),
                if (s == 'SETTLED')
                  _Note(Icons.check_circle_outline,
                      a.leadFee > 0 ? 'Settled. Lead fee ${rs(a.leadFee)} charged. Future sessions with this patient are free.' : 'Settled. No platform fee.'),
                if (s == 'REFUNDED') _Note(Icons.undo, 'Closed. ${rs(a.leadFee)} returned to your wallet.'),
                if (s == 'CANCELLED') _Note(Icons.cancel_outlined, 'Cancelled: ${a.cancelReason ?? ''}'),
                const SizedBox(height: 16),
                if (a.leadFee > 0 && a.isActive)
                  Text('Lead fee on hold: ${rs(a.leadFee)}', style: Theme.of(context).textTheme.bodySmall),
                if (const {'ACCEPTED', 'PENDING_CALL', 'CALL_CONFIRMED', 'ARRIVED'}.contains(s)) ...[
                  const Divider(height: 32),
                  if (s != 'ARRIVED')
                    TextButton.icon(
                        onPressed: () => _cancel(a),
                        icon: const Icon(Icons.close),
                        label: const Text('Cancel appointment')),
                  if (a.isLeadSession)
                    TextButton.icon(
                        onPressed: () => _reportFake(a),
                        icon: const Icon(Icons.report_outlined),
                        label: const Text('Report fake lead / patient no-show')),
                ],
              ]);
            },
          ),
        ),
      );
}

class _PatientCard extends StatelessWidget {
  const _PatientCard(this.a);
  final Appt a;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(a.patientName, style: Theme.of(context).textTheme.titleLarge)),
              if (a.isActive) CallButton(a.patientPhone),
            ]),
            if (a.patientPhone != null) Text(a.patientPhone!),
            const Divider(height: 24),
            if (a.condition != null) InfoRow(Icons.healing_outlined, a.condition!),
            if (a.location.isNotEmpty) InfoRow(Icons.place_outlined, a.location),
            if (a.post?['address_note'] != null) InfoRow(Icons.home_outlined, a.post!['address_note'] as String),
            if (a.post != null)
              InfoRow(Icons.schedule,
                  'Prefers ${slotLabels[a.post!['preferred_slot']]?.$1 ?? a.post!['preferred_slot']} · offered ${rs(a.post!['offered_rate'] as int?)}'),
            if (a.lat != null && a.isActive)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.map_outlined),
                  label: const Text('Open in Maps'),
                  onPressed: () => launchUrl(
                    Uri.parse('https://www.google.com/maps/search/?api=1&query=${a.lat},${a.lng}'),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              ),
          ]),
        ),
      );
}

class _AppointmentForm extends StatefulWidget {
  const _AppointmentForm(this.a, {required this.onSubmit});
  final Appt a;
  final Future<void> Function(DateTime at, int rate, String? notes) onSubmit;
  @override
  State<_AppointmentForm> createState() => _AppointmentFormState();
}

class _AppointmentFormState extends State<_AppointmentForm> {
  DateTime? _at;
  late final _rate = TextEditingController(text: '${widget.a.agreedRate ?? ''}');
  late final _notes = TextEditingController(text: widget.a.doctorNotes ?? '');
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _at = widget.a.scheduledAt?.toLocal();
  }

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const BiText(('Appointment form', 'اپائنٹمنٹ فارم')),
            const SizedBox(height: 4),
            Text('Call the patient, agree on time and rate, then submit.', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              icon: const Icon(Icons.event),
              label: Text(_at == null ? 'Choose date & time *' : whenText(_at)),
              onPressed: () async {
                final d = await pickDateTime(context, initial: _at);
                if (d != null) setState(() => _at = d);
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _rate,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(labelText: 'Agreed session rate *', prefixText: 'Rs. '),
            ),
            const SizedBox(height: 12),
            TextField(controller: _notes, decoration: const InputDecoration(labelText: 'Notes (optional)')),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy
                  ? null
                  : () async {
                      final rate = int.tryParse(_rate.text);
                      if (_at == null || rate == null) {
                        showOk(context, 'Date/time and rate are required');
                        return;
                      }
                      setState(() => _busy = true);
                      await widget.onSubmit(_at!, rate, _notes.text.trim().isEmpty ? null : _notes.text.trim());
                      if (mounted) setState(() => _busy = false);
                    },
              child: Text(widget.a.status == 'PENDING_CALL' ? 'Update details' : 'Submit details · تفصیلات جمع کریں'),
            ),
          ]),
        ),
      );
}

class _Note extends StatelessWidget {
  const _Note(this.icon, this.text);
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Card(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [Icon(icon), const SizedBox(width: 12), Expanded(child: Text(text))]),
        ),
      );
}
