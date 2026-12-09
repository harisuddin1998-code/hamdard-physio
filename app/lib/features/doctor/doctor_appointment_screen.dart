import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';

/// Where a doctor's appointment stands and exactly what to do next.
(IconData, Bi) doctorNextStep(Appt a) => switch (a.status) {
      'ACCEPTED' => (Icons.phone_in_talk_rounded,
          ('Call ${a.patientName} now, agree on the visit time and fee, then fill in the appointment form below.',
              '${a.patientName} کو ابھی کال کریں، وزٹ کا وقت اور فیس طے کریں، پھر نیچے اپائنٹمنٹ فارم بھریں۔')),
      'PENDING_CALL' => (Icons.support_agent_rounded,
          ('Awaiting ops confirmation: our team is calling the patient to confirm the time and fee.',
              'ٹیم کی تصدیق کا انتظار: ہماری ٹیم مریض کو کال کر کے وقت اور فیس کی تصدیق کر رہی ہے۔')),
      'CALL_CONFIRMED' => (Icons.directions_car_rounded,
          ('Confirmed! Visit on ${whenText(a.scheduledAt)}. Collect ${rs(a.agreedRate)} from the patient and tap Session End when done.',
              'تصدیق ہو گئی! وزٹ ${whenText(a.scheduledAt)} کو۔ مریض سے ${rs(a.agreedRate)} وصول کریں اور سیشن مکمل ہونے پر "سیشن ختم" دبائیں۔')),
      'ARRIVED' => (Icons.self_improvement_rounded,
          ('The patient confirmed you arrived. Tap Session End when the session is finished.',
              'مریض نے آپ کی آمد کی تصدیق کر دی۔ سیشن مکمل ہونے پر "سیشن ختم" دبائیں۔')),
      'COMPLETED' => (Icons.hourglass_top_rounded,
          ('Waiting for the patient to confirm the session. Then it is settled.',
              'مریض کی جانب سے سیشن کی تصدیق کا انتظار۔ اس کے بعد معاملہ مکمل ہو جائے گا۔')),
      'SETTLED' => (Icons.celebration_rounded,
          ('Done! Future sessions with this patient are free — book them from "My patients".',
              'مکمل! اس مریض کے ساتھ اگلے سیشن مفت ہیں — "میرے مریض" سے بُک کریں۔')),
      'DISPUTED' => (Icons.gavel_rounded,
          ('Under review by our team. We will call you.', 'ہماری ٹیم جائزہ لے رہی ہے۔ ہم آپ کو کال کریں گے۔')),
      'REFUNDED' => (Icons.undo_rounded,
          ('Closed. ${rs(a.leadFee)} returned to your wallet.', 'بند۔ ${rs(a.leadFee)} آپ کے والٹ میں واپس۔')),
      'CANCELLED' => (Icons.cancel_rounded,
          ('Cancelled: ${a.cancelReason ?? ''}', 'منسوخ: ${a.cancelReason ?? ''}')),
      _ => (Icons.info_rounded, statusLabels[a.status] ?? (a.status, a.status)),
    };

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
        content: Text(a.leadFee > 0
            ? tr('The patient will be asked to confirm the session was completed. Once confirmed, the ${rs(a.leadFee)} lead fee on hold is charged.',
                'مریض سے سیشن مکمل ہونے کی تصدیق مانگی جائے گی۔ تصدیق کے بعد روکی گئی ${rs(a.leadFee)} لیڈ فیس کاٹ لی جائے گی۔')
            : tr('The patient will be asked to confirm the session was completed.',
                'مریض سے سیشن مکمل ہونے کی تصدیق مانگی جائے گی۔')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(bi(T.notYet))),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(100, 44)),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(bi(('End session', 'سیشن ختم کریں'))),
          ),
        ],
      ),
    );
    if (yes == true) {
      await _run(() => Repo.endSession(a.id), bi(('Patient asked to confirm', 'مریض سے تصدیق مانگ لی گئی')));
    }
  }

  Future<void> _cancel(Appt a) async {
    final reason = await askText(context,
        title: tr('Why are you cancelling?', 'آپ کیوں منسوخ کر رہے ہیں؟'), hint: tr('Reason (required)', 'وجہ (ضروری)'));
    if (reason != null) {
      await _run(() => Repo.cancelAppointment(a.id, reason),
          bi(('Cancelled. Our team will review the held fee', 'منسوخ ہو گیا۔ ہماری ٹیم روکی گئی فیس کا جائزہ لے گی')));
    }
  }

  Future<void> _reportFake(Appt a) async {
    final desc = await askText(context,
        title: tr('Report fake lead / no-show', 'جعلی لیڈ / مریض غائب رپورٹ کریں'),
        hint: tr('What happened? e.g. phone off, wrong address', 'کیا ہوا؟ مثلاً فون بند، غلط پتہ'));
    if (desc != null) {
      await _run(() => Repo.reportFakeLead(a.id, desc),
          bi(('Reported. Ops will verify and refund if confirmed.', 'رپورٹ ہو گئی۔ ٹیم تصدیق کر کے رقم واپس کرے گی۔')));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('${tr('Appointment', 'اپائنٹمنٹ')} #${widget.id}')),
        body: Narrow(
          child: AsyncList<Appt>(
            key: _key,
            load: _load,
            builder: (context, a, refresh) {
              final s = a.status;
              return ListView(padding: const EdgeInsets.all(16), children: [
                Row(children: [
                  StatusChip(s),
                  const Spacer(),
                  if (a.sessionNumber > 1)
                    Pill('${tr('Session', 'سیشن')} #${a.sessionNumber}', icon: Icons.repeat_rounded),
                ]),
                const SizedBox(height: 12),
                FadeSlideIn(child: _NextStep(doctorNextStep(a), active: a.isActive)),
                const SizedBox(height: 14),
                FadeSlideIn(delay: const Duration(milliseconds: 60), child: _PatientCard(a)),
                const SizedBox(height: 14),
                if (s == 'ACCEPTED' || s == 'PENDING_CALL')
                  _AppointmentForm(
                    a,
                    onSubmit: (at, rate, notes) => _run(() => Repo.submitDetails(a.id, at, rate, notes),
                        bi(('Details sent. Our team will confirm with the patient', 'تفصیلات بھیج دی گئیں۔ ہماری ٹیم مریض سے تصدیق کرے گی'))),
                  ),
                if (s == 'CALL_CONFIRMED' || s == 'ARRIVED') ...[
                  SoftCard(
                    padding: const EdgeInsets.all(14),
                    child: Column(children: [
                      InfoRow(Icons.event_rounded, whenText(a.scheduledAt)),
                      InfoRow(Icons.payments_rounded,
                          tr('${rs(a.agreedRate)} per session — collect from patient', '${rs(a.agreedRate)} فی سیشن — مریض سے وصول کریں')),
                    ]),
                  ),
                  const SizedBox(height: 16),
                  DecoratedBox(
                    decoration:
                        BoxDecoration(borderRadius: BorderRadius.circular(16), boxShadow: AppColors.glow(AppColors.accent)),
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(60), backgroundColor: AppColors.accent),
                      icon: const Icon(Icons.stop_circle_rounded),
                      label: Text(bi(T.sessionEnd)),
                      onPressed: () => _endSession(a),
                    ),
                  ),
                ],
                const SectionTitle(('Your journey', 'مرحلہ وار')),
                SoftCard(child: _Journey(a)),
                const SizedBox(height: 12),
                if (a.leadFee > 0 && a.isActive)
                  Row(children: [
                    const Icon(Icons.lock_clock_rounded, size: 16, color: AppColors.warning),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        tr('Lead fee on hold: ${rs(a.leadFee)} — charged only after the patient confirms; refunded for fake leads.',
                            'روکی گئی لیڈ فیس: ${rs(a.leadFee)} — مریض کی تصدیق کے بعد ہی کٹے گی؛ جعلی لیڈ پر واپس۔'),
                        style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
                      ),
                    ),
                  ]),
                if (const {'ACCEPTED', 'PENDING_CALL', 'CALL_CONFIRMED', 'ARRIVED'}.contains(s)) ...[
                  const Divider(height: 32),
                  if (s != 'ARRIVED')
                    TextButton.icon(
                        onPressed: () => _cancel(a),
                        icon: const Icon(Icons.close_rounded),
                        label: Text(bi(('Cancel appointment', 'اپائنٹمنٹ منسوخ کریں')))),
                  if (a.isLeadSession)
                    TextButton.icon(
                        style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                        onPressed: () => _reportFake(a),
                        icon: const Icon(Icons.report_rounded),
                        label: Text(bi(('Report fake lead / patient no-show', 'جعلی لیڈ / مریض غائب رپورٹ کریں')))),
                ],
              ]);
            },
          ),
        ),
      );
}

/// Highlighted "your next step" banner.
class _NextStep extends StatelessWidget {
  const _NextStep(this.step, {required this.active});
  final (IconData, Bi) step;
  final bool active;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: active ? AppColors.brandGradient : null,
          color: active ? null : Colors.white,
          borderRadius: BorderRadius.circular(22),
          boxShadow: active ? AppColors.glow(AppColors.primary) : AppColors.softShadow(),
        ),
        child: Row(children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: active ? Colors.white.withValues(alpha: 0.2) : AppColors.mint,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(step.$1, color: active ? Colors.white : AppColors.primary),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(bi(active ? ('Your next step', 'آپ کا اگلا قدم') : ('Status', 'صورتحال')),
                  style: TextStyle(
                      color: active ? Colors.white.withValues(alpha: 0.85) : AppColors.primary,
                      fontSize: 12,
                      fontWeight: FontWeight.w800)),
              const SizedBox(height: 3),
              Text(bi(step.$2),
                  style: TextStyle(
                      color: active ? Colors.white : AppColors.ink, fontWeight: FontWeight.w600, fontSize: 14.5, height: 1.45)),
            ]),
          ),
        ]),
      );
}

/// The five stages of a booking from the doctor's side, with the current one highlighted.
class _Journey extends StatelessWidget {
  const _Journey(this.a);
  final Appt a;

  @override
  Widget build(BuildContext context) {
    final steps = <(IconData, Bi)>[
      (Icons.how_to_reg_rounded, ('You accepted the lead (fee on hold)', 'آپ نے لیڈ قبول کی (فیس روکی گئی)')),
      (Icons.phone_in_talk_rounded, ('Call the patient & submit the form', 'مریض کو کال کریں اور فارم جمع کریں')),
      (Icons.support_agent_rounded, ('Our team confirms with the patient', 'ہماری ٹیم مریض سے تصدیق کرتی ہے')),
      (Icons.directions_car_rounded, ('Visit, treat, tap Session End', 'وزٹ کریں، علاج کریں، "سیشن ختم" دبائیں')),
      (Icons.verified_rounded, ('Patient confirms → fee charged, patient is yours', 'مریض تصدیق کرے → فیس کٹے، مریض آپ کا')),
    ];
    final current = switch (a.status) {
      'ACCEPTED' => 1,
      'PENDING_CALL' => 2,
      'CALL_CONFIRMED' || 'ARRIVED' => 3,
      'COMPLETED' => 4,
      'SETTLED' => 5,
      _ => -1,
    };
    return Column(children: [
      for (var i = 0; i < steps.length; i++)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < current ? AppColors.primary : (i == current ? AppColors.accent : Colors.white),
                border: Border.all(color: i <= current ? Colors.transparent : AppColors.line, width: 2),
              ),
              child: Icon(i < current ? Icons.check_rounded : steps[i].$1,
                  size: 16, color: i <= current ? Colors.white : AppColors.muted.withValues(alpha: 0.6)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(bi(steps[i].$2),
                  style: TextStyle(
                    fontWeight: i == current ? FontWeight.w800 : FontWeight.w500,
                    color: i <= current ? AppColors.ink : AppColors.muted,
                  )),
            ),
            if (i == current) Pill(tr('Now', 'ابھی'), color: AppColors.accent),
          ]),
        ),
    ]);
  }
}

class _PatientCard extends StatelessWidget {
  const _PatientCard(this.a);
  final Appt a;

  @override
  Widget build(BuildContext context) => SoftCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 48,
              height: 48,
              alignment: Alignment.center,
              decoration: const BoxDecoration(gradient: AppColors.warmGradient, shape: BoxShape.circle),
              child: Text(a.patientName.isEmpty ? '?' : a.patientName.characters.first.toUpperCase(),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 20)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(a.patientName, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                if (a.patientPhone != null)
                  Text('\u200E${a.patientPhone!}', style: const TextStyle(color: AppColors.muted)),
              ]),
            ),
            if (a.isActive) CallButton(a.patientPhone),
          ]),
          const Divider(height: 24),
          if (a.patientGender != null)
            InfoRow(Icons.person_rounded, bi(const {'MALE': ('Male', 'مرد'), 'FEMALE': ('Female', 'خاتون'), 'OTHER': ('Other', 'دیگر')}[a.patientGender] ?? ('', ''))),
          if (a.condition != null) InfoRow(Icons.healing_rounded, a.condition!),
          if (a.medicalHistory != null)
            InfoRow(Icons.medical_information_rounded, '${tr('Medical history', 'میڈیکل ہسٹری')}: ${a.medicalHistory!}'),
          if (a.location.isNotEmpty) InfoRow(Icons.place_rounded, a.location),
          if (a.post?['address_note'] != null) InfoRow(Icons.home_rounded, a.post!['address_note'] as String),
          if (a.post != null)
            InfoRow(
                Icons.schedule_rounded,
                tr('Prefers ${slotLabels[a.post!['preferred_slot']]?.$1 ?? a.post!['preferred_slot']} · offered ${rs(a.post!['offered_rate'] as int?)}',
                    'پسندیدہ وقت: ${slotLabels[a.post!['preferred_slot']]?.$2 ?? a.post!['preferred_slot']} · پیشکش ${rs(a.post!['offered_rate'] as int?)}')),
          if (a.lat != null && a.isActive)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                icon: const Icon(Icons.map_rounded),
                label: Text(bi(('Open in Maps', 'نقشے میں کھولیں'))),
                onPressed: () => launchUrl(
                  Uri.parse('https://www.google.com/maps/search/?api=1&query=${a.lat},${a.lng}'),
                  mode: LaunchMode.externalApplication,
                ),
              ),
            ),
        ]),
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
  Widget build(BuildContext context) => SoftCard(
        border: AppColors.primary.withValues(alpha: 0.25),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const IconBadge(Icons.edit_calendar_rounded, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: BiText(('Appointment form', 'اپائنٹمنٹ فارم'),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            ),
          ]),
          const SizedBox(height: 6),
          Text(bi(('Call the patient, agree on time and rate, then submit.', 'مریض کو کال کریں، وقت اور فیس طے کریں، پھر جمع کریں۔')),
              style: const TextStyle(color: AppColors.muted, fontSize: 13)),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            icon: const Icon(Icons.event_rounded),
            label: Text(_at == null ? '${tr('Choose date & time', 'تاریخ اور وقت منتخب کریں')} *' : whenText(_at)),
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
            decoration: InputDecoration(labelText: '${tr('Agreed session rate', 'طے شدہ فیس فی سیشن')} *', prefixText: 'Rs. '),
          ),
          const SizedBox(height: 12),
          TextField(
              controller: _notes, decoration: InputDecoration(labelText: tr('Notes (optional)', 'نوٹس (اختیاری)'))),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy
                ? null
                : () async {
                    final rate = int.tryParse(_rate.text);
                    if (_at == null || rate == null) {
                      showOk(context, tr('Date/time and rate are required', 'تاریخ/وقت اور فیس ضروری ہیں'));
                      return;
                    }
                    setState(() => _busy = true);
                    await widget.onSubmit(_at!, rate, _notes.text.trim().isEmpty ? null : _notes.text.trim());
                    if (mounted) setState(() => _busy = false);
                  },
            child: Text(widget.a.status == 'PENDING_CALL'
                ? tr('Update details', 'تفصیلات اپ ڈیٹ کریں')
                : bi(('Submit details', 'تفصیلات جمع کریں'))),
          ),
        ]),
      );
}
