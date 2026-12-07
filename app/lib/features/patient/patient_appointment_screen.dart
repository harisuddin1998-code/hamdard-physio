import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';
import 'alert_prompt.dart';
import 'patient_home.dart';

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
        appBar: AppBar(title: Text('${tr('Appointment', 'اپائنٹمنٹ')} #${widget.id}')),
        body: Narrow(
          child: AsyncList<Appt>(
            key: _list,
            load: _load,
            builder: (context, a, refresh) => ListView(padding: const EdgeInsets.all(16), children: [
              if (a.pendingAlert != null) ...[
                FadeSlideIn(child: AlertPrompt(appt: a, onDone: refresh)),
                const SizedBox(height: 16),
              ],
              FadeSlideIn(child: _DoctorCard(a)),
              if (a.isActive) ...[
                const SizedBox(height: 14),
                FadeSlideIn(delay: const Duration(milliseconds: 40), child: _NextStepBanner(patientNextStep(a))),
              ],
              const SizedBox(height: 14),
              FadeSlideIn(
                delay: const Duration(milliseconds: 80),
                child: Row(children: [
                  Expanded(child: _Fact(Icons.event_rounded, bi(('When', 'وقت')), whenText(a.scheduledAt))),
                  const SizedBox(width: 10),
                  Expanded(child: _Fact(Icons.payments_rounded, bi(('Fee', 'فیس')), rs(a.agreedRate), color: AppColors.accent)),
                ]),
              ),
              if (a.condition != null) ...[
                const SizedBox(height: 10),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 120),
                  child: SoftCard(
                    padding: const EdgeInsets.all(14),
                    child: Row(children: [
                      const IconBadge(Icons.healing_rounded, size: 38, color: AppColors.violet),
                      const SizedBox(width: 12),
                      Expanded(child: Text(a.condition!, style: const TextStyle(fontWeight: FontWeight.w500))),
                      if (a.sessionNumber > 1) Pill('${tr('Session', 'سیشن')} #${a.sessionNumber}', icon: Icons.repeat_rounded),
                    ]),
                  ),
                ),
              ],
              const SectionTitle(('Progress', 'پیش رفت')),
              FadeSlideIn(
                delay: const Duration(milliseconds: 160),
                child: SoftCard(child: _Timeline(a)),
              ),
              const SizedBox(height: 16),
              if (a.status == 'DISPUTED')
                SoftCard(
                  color: const Color(0xFFFFF1F1),
                  border: AppColors.danger.withValues(alpha: 0.3),
                  child: Row(children: [
                    const IconBadge(Icons.support_agent_rounded, color: AppColors.danger),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(bi(('Our operations team is reviewing this and will call you.',
                          'ہماری ٹیم اس کا جائزہ لے رہی ہے اور آپ کو کال کرے گی۔'))),
                    ),
                  ]),
                ),
              if (AppConfig.helpline.isNotEmpty) ...[
                const SizedBox(height: 12),
                Center(
                  child: Pill('${tr('Need help?', 'مدد چاہیے؟')} ${AppConfig.helpline}', icon: Icons.headset_mic_rounded, color: AppColors.muted),
                ),
              ],
            ]),
          ),
        ),
      );
}

class _DoctorCard extends StatelessWidget {
  const _DoctorCard(this.a);
  final Appt a;
  @override
  Widget build(BuildContext context) {
    final initial = a.doctorName.replaceFirst(RegExp(r'^Dr\.?\s*'), '').characters.first.toUpperCase();
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: AppColors.brandGradient,
        borderRadius: BorderRadius.circular(24),
        boxShadow: AppColors.glow(AppColors.primary),
      ),
      child: Row(children: [
        Container(
          width: 58,
          height: 58,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white.withValues(alpha: 0.5), width: 3),
          ),
          child: Text(initial, style: const TextStyle(color: AppColors.primary, fontSize: 24, fontWeight: FontWeight.w800)),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(a.doctorName, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text('${a.doctor['degree'] ?? tr('Physiotherapist', 'فزیوتھراپسٹ')} · ${a.doctor['experience_years'] ?? 0} ${tr('yrs', 'سال')}',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 13)),
            const SizedBox(height: 8),
            Row(children: [
              const Icon(Icons.verified_rounded, color: Colors.white, size: 16),
              const SizedBox(width: 4),
              Text(bi(('Verified by Hum-Dard', 'ہم درد سے تصدیق شدہ')), style: TextStyle(color: Colors.white.withValues(alpha: 0.95), fontSize: 12, fontWeight: FontWeight.w600)),
            ]),
          ]),
        ),
        if (a.isActive && a.doctorPhone != null)
          Material(
            color: Colors.white,
            shape: const CircleBorder(),
            child: IconButton(
              tooltip: '${tr('Call', 'کال کریں')} ${a.doctorPhone}',
              icon: const Icon(Icons.call_rounded, color: AppColors.primary),
              onPressed: () => launchUrl(Uri.parse('tel:${a.doctorPhone}')),
            ),
          ),
      ]),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.icon, this.label, this.value, {this.color = AppColors.primary});
  final IconData icon;
  final String label;
  final String value;
  final Color color;
  @override
  Widget build(BuildContext context) => SoftCard(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          IconBadge(icon, color: color, size: 34),
          const SizedBox(height: 10),
          Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
          const SizedBox(height: 2),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
        ]),
      );
}

class _Timeline extends StatelessWidget {
  const _Timeline(this.a);
  final Appt a;

  @override
  Widget build(BuildContext context) {
    const order = ['ACCEPTED', 'PENDING_CALL', 'CALL_CONFIRMED', 'ARRIVED', 'COMPLETED', 'SETTLED'];
    final idx = order.indexOf(a.status);
    final steps = <(Bi, DateTime?, IconData)>[
      (('Physiotherapist accepted', 'فزیو نے قبول کیا'), a.createdAt, Icons.how_to_reg_rounded),
      (('Visit time proposed', 'وقت تجویز کیا گیا'), a.scheduledAt != null ? a.createdAt : null, Icons.event_available_rounded),
      (('Confirmed by our team', 'ٹیم نے تصدیق کی'), a.callConfirmedAt, Icons.support_agent_rounded),
      (('Physio arrived', 'فزیو پہنچ گئے'), a.arrivedAt, Icons.directions_walk_rounded),
      (('Session ended', 'سیشن ختم'), a.endedAt, Icons.timer_off_rounded),
      (('Completed', 'مکمل'), a.settledAt, Icons.celebration_rounded),
    ];
    return Column(children: [
      for (var i = 0; i < steps.length; i++)
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Column(children: [
              _Dot(done: i < idx || (i == idx && a.status == 'SETTLED'), current: i == idx && a.status != 'SETTLED', icon: steps[i].$3),
              if (i < steps.length - 1)
                Expanded(
                  child: Container(
                    width: 3,
                    margin: const EdgeInsets.symmetric(vertical: 3),
                    decoration: BoxDecoration(
                      color: i < idx ? AppColors.primary : AppColors.line,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
            ]),
            const SizedBox(width: 14),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 18),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Text(bi(steps[i].$1),
                        style: TextStyle(
                            fontWeight: i == idx ? FontWeight.w800 : FontWeight.w500,
                            color: i <= idx ? AppColors.ink : AppColors.muted.withValues(alpha: 0.7))),
                  ),
                  if (steps[i].$2 != null && i <= idx)
                    Text(ago(steps[i].$2), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                ]),
              ),
            ),
          ]),
        ),
      if (idx < 0) ...[
        const SizedBox(height: 8),
        StatusChip(a.status),
      ],
    ]);
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.done, required this.current, required this.icon});
  final bool done;
  final bool current;
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    if (current) return SizedBox(width: 34, height: 34, child: FittedBox(child: PulseIcon(icon: icon, size: 34)));
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: done ? AppColors.primary : Colors.white,
        border: Border.all(color: done ? AppColors.primary : AppColors.line, width: 2),
      ),
      child: Icon(done ? Icons.check_rounded : icon, size: 17, color: done ? Colors.white : AppColors.muted.withValues(alpha: 0.6)),
    );
  }
}

/// Big, plain "what happens next" banner at the top of the tracker.
class _NextStepBanner extends StatelessWidget {
  const _NextStepBanner(this.step);
  final (IconData, Bi) step;
  @override
  Widget build(BuildContext context) => SoftCard(
        color: AppColors.accentSoft,
        padding: const EdgeInsets.all(16),
        child: Row(children: [
          IconBadge(step.$1, color: AppColors.accent, filled: true, size: 46),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(bi(('What happens next', 'اب آگے کیا ہوگا')),
                  style: const TextStyle(color: AppColors.accent, fontSize: 12, fontWeight: FontWeight.w800)),
              const SizedBox(height: 3),
              Text(bi(step.$2), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5, height: 1.45)),
            ]),
          ),
        ]),
      );
}
