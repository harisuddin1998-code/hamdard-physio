import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config.dart';
import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../../data/session.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';
import 'alert_prompt.dart';

typedef _HomeData = ({List<Appt> appts, List<Map<String, dynamic>> posts});

/// Progress through the visit, 0..1 (drives the mini progress bars).
double apptProgress(String status) => switch (status) {
      'ACCEPTED' => 0.15,
      'PENDING_CALL' => 0.3,
      'CALL_CONFIRMED' => 0.5,
      'ARRIVED' => 0.7,
      'COMPLETED' => 0.88,
      'SETTLED' => 1,
      _ => 0.5,
    };

/// One plain sentence: where this visit stands and what happens next (shown on cards and the tracker).
(IconData, Bi) patientNextStep(Appt a) => switch (a.status) {
      'ACCEPTED' => (Icons.phone_in_talk_rounded,
          ('${a.doctorName} will call you to agree on the time and fee.', '${a.doctorName} آپ کو کال کر کے وقت اور فیس طے کریں گے۔')),
      'PENDING_CALL' => (Icons.support_agent_rounded,
          ('Our team will call you shortly to confirm the visit.', 'ہماری ٹیم جلد آپ کو کال کر کے وزٹ کی تصدیق کرے گی۔')),
      'CALL_CONFIRMED' => (Icons.event_available_rounded,
          ('Visit confirmed for ${whenText(a.scheduledAt)}. We will ask you when the physio arrives.',
              'وزٹ ${whenText(a.scheduledAt)} کو طے ہے۔ فزیو کے پہنچنے پر ہم آپ سے پوچھیں گے۔')),
      'ARRIVED' => (Icons.self_improvement_rounded,
          ('Session in progress. Pay the physio directly after the session.', 'سیشن جاری ہے۔ سیشن کے بعد فیس براہِ راست فزیو کو دیں۔')),
      'COMPLETED' => (Icons.rate_review_rounded,
          ('Session ended. Please confirm it went well.', 'سیشن ختم ہو گیا۔ براہِ کرم تصدیق کریں کہ سب ٹھیک رہا۔')),
      'SETTLED' => (Icons.celebration_rounded,
          ('Completed. Your physio can book your next session directly.', 'مکمل۔ آپ کا فزیو اگلا سیشن براہِ راست بُک کر سکتا ہے۔')),
      'DISPUTED' => (Icons.support_agent_rounded,
          ('Our team is reviewing your report and will call you.', 'ہماری ٹیم آپ کی شکایت دیکھ رہی ہے اور آپ کو کال کرے گی۔')),
      'CANCELLED' => (Icons.cancel_rounded, ('This visit was cancelled.', 'یہ وزٹ منسوخ ہو گیا۔')),
      _ => (Icons.info_rounded, statusLabels[a.status] ?? (a.status, a.status)),
    };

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

  Future<void> _newPost([String? tag]) async {
    await context.push(tag == null ? '/patient/new' : '/patient/new?tag=$tag');
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newPost,
        icon: const Icon(Icons.add_rounded),
        label: Text(bi(T.postNeed)),
      ),
      body: AsyncList<_HomeData>(
        key: _list,
        load: _load,
        builder: (context, d, refresh) {
          final prompts = d.appts.where((a) => a.pendingAlert != null).toList();
          final active = d.appts.where((a) => a.isActive && a.pendingAlert == null).toList();
          final past = d.appts.where((a) => !a.isActive).toList();
          final open = d.posts.where((p) => p['status'] == 'POSTED').toList();
          final nothingYet = d.appts.isEmpty && open.isEmpty;
          var i = 0;
          Widget anim(Widget w) => FadeSlideIn(delay: FadeSlideIn.stagger(i++), child: w);

          return ListView(physics: const AlwaysScrollableScrollPhysics(), padding: EdgeInsets.zero, children: [
            _Header(onPost: () => _newPost()),
            Narrow(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final a in prompts) ...[anim(AlertPrompt(appt: a, onDone: refresh)), const SizedBox(height: 14)],
                  if (active.isNotEmpty) const SectionTitle(T.myAppointments),
                  for (final a in active) anim(_ApptCard(a)),
                  if (open.isNotEmpty) const SectionTitle(T.myRequests),
                  for (final p in open) anim(_OpenPostCard(p, onCancel: refresh)),
                  SectionTitle(('What hurts? Tap to book', 'کہاں درد ہے؟ بُک کرنے کے لیے ٹیپ کریں')),
                  anim(_QuickPicks(onPick: _newPost)),
                  if (nothingYet) ...[const SectionTitle(('How it works', 'یہ کیسے کام کرتا ہے')), anim(const _HowItWorks())],
                  if (past.isNotEmpty) const SectionTitle(('History', 'سابقہ')),
                  for (final a in past) anim(_ApptCard(a)),
                ]),
              ),
            ),
          ]);
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onPost});
  final VoidCallback onPost;

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final text = Theme.of(context).textTheme;
    final hour = DateTime.now().hour;
    final greet = hour < 12
        ? tr('Good morning', 'صبح بخیر')
        : (hour < 17 ? tr('Good afternoon', 'سہ پہر بخیر') : tr('Good evening', 'شام بخیر'));
    return GradientHero(
      padding: const EdgeInsets.fromLTRB(20, 8, 8, 26),
      child: Narrow(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.healing_rounded, color: Colors.white, size: 22),
            const SizedBox(width: 8),
            Text(bi(T.appName), style: text.titleMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
            const Spacer(),
            const LangToggle(onDark: true),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded, color: Colors.white),
              onSelected: (v) async {
                if (v == 'help') {
                  showOk(context, AppConfig.helpline.isNotEmpty
                      ? '${tr('Helpline', 'ہیلپ لائن')}: ${AppConfig.helpline}'
                      : tr('Physio not there at the visit time? Tap "Not yet" when the app asks. A problem with the session? Tap "Report issue" afterwards. Our team is alerted and calls you.',
                          'وزٹ کے وقت فزیو نہیں پہنچا؟ ایپ پوچھے تو «ابھی نہیں» دبائیں۔ سیشن میں مسئلہ؟ بعد میں «مسئلہ رپورٹ کریں» دبائیں۔ ہماری ٹیم کو اطلاع ملتی ہے اور وہ آپ کو کال کرتی ہے۔'));
                }
                if (v == 'doctor') {
                  session.wantsDoctor = true;
                  context.go('/doctor/register');
                }
                if (v == 'delete') {
                  final yes = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
                    title: Text(bi(('Request account deletion?', 'اکاؤنٹ حذف کرنے کی درخواست؟'))),
                    content: Text(bi(('Your request will be reviewed by privacy operations.', 'آپ کی درخواست پرائیویسی ٹیم دیکھے گی۔'))),
                    actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: Text(bi(('Cancel', 'منسوخ')))), FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(bi(('Request', 'درخواست'))))],
                  ));
                  if (yes == true) { await Repo.requestAccountDeletion(); if (context.mounted) showOk(context, bi(('Deletion request submitted.', 'حذف کرنے کی درخواست جمع ہوگئی۔'))); }
                }
                if (v == 'logout') await session.signOut();
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'help', child: Text(bi(('Help', 'مدد')))),
                PopupMenuItem(value: 'doctor', child: Text(bi(('Register as physiotherapist', 'بطور فزیوتھراپسٹ رجسٹر کریں')))),
                PopupMenuItem(value: 'delete', child: Text(bi(('Delete account', 'اکاؤنٹ حذف کریں')))),
                PopupMenuItem(value: 'logout', child: Text(bi(('Log out', 'لاگ آؤٹ')))),
              ],
            ),
          ]),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('$greet 👋', style: text.titleMedium?.copyWith(color: Colors.white.withValues(alpha: 0.9))),
              const SizedBox(height: 2),
              BiText(('Feel better at home', 'گھر بیٹھے صحت یاب ہوں'),
                  style: text.headlineSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
              const SizedBox(height: 16),
              // Primary call to action
              Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: onPost,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(children: [
                      const IconBadge(Icons.add_home_rounded, color: AppColors.accent, filled: true, size: 46),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(bi(('Book a home physio', 'گھر پر فزیو بُک کریں')),
                              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                          Text(bi(('Share your pain & budget · 1 minute', 'اپنا درد اور بجٹ بتائیں · 1 منٹ')),
                              style: text.bodySmall?.copyWith(color: AppColors.muted)),
                        ]),
                      ),
                      const Icon(Icons.arrow_forward_rounded, color: AppColors.primary),
                    ]),
                  ),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _QuickPicks extends StatelessWidget {
  const _QuickPicks({required this.onPick});
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final tags = conditionTags.entries.where((e) => e.key != 'OTHER').toList();
    return LayoutBuilder(builder: (context, constraints) {
      final columns = constraints.maxWidth < 360 || MediaQuery.textScalerOf(context).scale(14) > 19 ? 1 : 2;
      final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
      return Wrap(spacing: 10, runSpacing: 10, children: [
        for (final e in tags)
          SizedBox(width: width, child: SoftCard(
            padding: const EdgeInsets.all(14),
            radius: 18,
            onTap: () => onPick(e.key),
            child: Row(children: [
              IconBadge(conditionIcon(e.key), color: conditionColor(e.key), size: 38),
              const SizedBox(width: 10),
              Expanded(child: BiText(e.value,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.4))),
            ]),
          )),
      ]);
    });
  }
}

class _HowItWorks extends StatelessWidget {
  const _HowItWorks();
  @override
  Widget build(BuildContext context) {
    const steps = [
      (Icons.edit_note_rounded, 'Tell us your pain & budget', 'اپنا درد اور بجٹ بتائیں'),
      (Icons.verified_user_rounded, 'A verified physio near you accepts', 'قریبی تصدیق شدہ فزیو قبول کرے گا'),
      (Icons.support_agent_rounded, 'Our team confirms by phone', 'ہماری ٹیم فون پر تصدیق کرے گی'),
      (Icons.home_rounded, 'Treatment at home — pay the physio after', 'گھر پر علاج — فیس بعد میں'),
    ];
    return SoftCard(
      child: Column(children: [
        for (var i = 0; i < steps.length; i++)
          Padding(
            padding: EdgeInsets.only(bottom: i == steps.length - 1 ? 0 : 14),
            child: Row(children: [
              Stack(clipBehavior: Clip.none, children: [
                IconBadge(steps[i].$1, size: 44),
                PositionedDirectional(
                  end: -4,
                  top: -4,
                  child: Container(
                    width: 18,
                    height: 18,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(color: AppColors.accent, shape: BoxShape.circle),
                    child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
                  ),
                ),
              ]),
              const SizedBox(width: 14),
              Expanded(child: BiText((steps[i].$2, steps[i].$3), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
            ]),
          ),
      ]),
    );
  }
}

class _ApptCard extends StatelessWidget {
  const _ApptCard(this.a);
  final Appt a;
  @override
  Widget build(BuildContext context) {
    final c = StatusChip.color(a.status);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SoftCard(
        onTap: () => context.push('/patient/appt/${a.id}'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: AppColors.mint,
              child: Text(a.doctorName.replaceFirst(RegExp(r'^Dr\.?\s*'), '').characters.first.toUpperCase(),
                  style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w800, fontSize: 18)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(a.doctorName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                const SizedBox(height: 2),
                Text('${whenText(a.scheduledAt)} · ${rs(a.agreedRate)}',
                    style: const TextStyle(color: AppColors.muted, fontSize: 13)),
              ]),
            ),
            const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            StatusChip(a.status),
            const SizedBox(width: 12),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: apptProgress(a.status)),
                  duration: const Duration(milliseconds: 900),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, __) => LinearProgressIndicator(
                    value: v,
                    minHeight: 6,
                    color: c,
                    backgroundColor: c.withValues(alpha: 0.12),
                  ),
                ),
              ),
            ),
          ]),
          if (a.isActive) ...[
            const SizedBox(height: 12),
            _NextStep(patientNextStep(a)),
          ],
        ]),
      ),
    );
  }
}

class _OpenPostCard extends StatelessWidget {
  const _OpenPostCard(this.p, {required this.onCancel});
  final Map<String, dynamic> p;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: SoftCard(
          border: AppColors.primary.withValues(alpha: 0.18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const PulseIcon(icon: Icons.person_search_rounded, size: 44),
              const SizedBox(width: 10),
              Expanded(child: BiText(T.waitingForPhysio, style: Theme.of(context).textTheme.titleSmall)),
            ]),
            const SizedBox(height: 12),
            Text(p['condition_text'] as String,
                maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500)),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 6, children: [
              Pill('${rs(p['offered_rate'] as int)} ${tr('/ session', 'فی سیشن')}', color: AppColors.accent, icon: Icons.payments_rounded),
              if ((p['areas'] as Map?)?['name'] != null)
                Pill((p['areas'] as Map)['name'] as String, icon: Icons.place_rounded),
              Pill(tr('Posted ${ago(parseDt(p['created_at']))}', 'پوسٹ: ${ago(parseDt(p['created_at']))}'),
                  icon: Icons.schedule_rounded, color: AppColors.muted),
            ]),
            const SizedBox(height: 12),
            const _NextStep((
              Icons.notifications_active_rounded,
              (
                'Verified physios in your area can see this now. The first one to accept will call you — keep your phone nearby.',
                'آپ کے علاقے کے تصدیق شدہ فزیو یہ درخواست دیکھ رہے ہیں۔ جو پہلے قبول کرے گا وہ آپ کو کال کرے گا — فون پاس رکھیں۔'
              )
            )),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                onPressed: () async {
                  final confirmed = await showDialog<bool>(
                    context: context,
                    builder: (dialogContext) => AlertDialog(
                      title: Text(tr('Cancel this request?', 'یہ درخواست منسوخ کریں؟')),
                      content: Text(tr('Physiotherapists will no longer be able to accept it. You can post a new request later.',
                          'فزیوتھراپسٹ اب یہ درخواست قبول نہیں کر سکیں گے۔ آپ بعد میں نئی درخواست بھیج سکتے ہیں۔')),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(dialogContext, false),
                            child: Text(tr('Keep request', 'درخواست برقرار رکھیں'))),
                        TextButton(onPressed: () => Navigator.pop(dialogContext, true),
                            child: Text(tr('Cancel request', 'درخواست منسوخ کریں'))),
                      ],
                    ),
                  );
                  if (confirmed != true || !context.mounted) return;
                  if (await guarded(context, () => Repo.cancelPost(p['id'] as int))) onCancel();
                },
                child: Text(bi(('Cancel request', 'درخواست منسوخ کریں'))),
              ),
            ),
          ]),
        ),
      );
}

/// "What happens next" line used on cards.
class _NextStep extends StatelessWidget {
  const _NextStep(this.step);
  final (IconData, Bi) step;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: AppColors.mint, borderRadius: BorderRadius.circular(14)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(step.$1, size: 20, color: AppColors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(bi(('What happens next', 'اب آگے کیا ہوگا')),
                  style: const TextStyle(color: AppColors.primary, fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.3)),
              const SizedBox(height: 2),
              Text(bi(step.$2), style: const TextStyle(color: AppColors.ink, fontSize: 13.5, height: 1.45)),
            ]),
          ),
        ]),
      );
}
