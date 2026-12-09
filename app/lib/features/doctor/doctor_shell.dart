import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../../data/session.dart';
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
  int _leadCount = 0;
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
            tooltip: AppLang.isUrdu ? 'English' : 'اردو',
            icon: const Icon(Icons.translate_rounded),
            onPressed: () => AppLang.set(AppLang.isUrdu ? Lang.en : Lang.ur),
          ),
          IconButton(
            tooltip: bi(('My patients (repeat sessions)', 'میرے مریض (دوبارہ سیشن)')),
            icon: const Icon(Icons.people_alt_outlined),
            onPressed: () => context.push('/doctor/patients'),
          ),
          IconButton(
            tooltip: bi(('Service area & settings', 'علاقہ اور ترتیبات')),
            icon: const Icon(Icons.tune),
            onPressed: () => context.push('/doctor/settings'),
          ),
          IconButton(tooltip: bi(('Log out', 'لاگ آؤٹ')), icon: const Icon(Icons.logout), onPressed: session.signOut),
        ],
      ),
      body: Narrow(
        child: IndexedStack(index: _tab, children: [
          _LeadsTab(
            onCount: (n) {
              if (n != _leadCount && mounted) setState(() => _leadCount = n);
            },
            onOpenWallet: () => setState(() => _tab = 2),
            onAccepted: (id) async {
              setState(() => _tab = 1);
              _apptsKey.currentState?.refresh();
              await context.push('/doctor/appt/$id');
              _apptsKey.currentState?.refresh();
            },
          ),
          _AppointmentsTab(listKey: _apptsKey),
          const WalletTab(),
        ]),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          NavigationDestination(
            icon: Badge(
                isLabelVisible: _leadCount > 0, label: Text('$_leadCount'), child: const Icon(Icons.campaign_outlined)),
            selectedIcon: Badge(
                isLabelVisible: _leadCount > 0, label: Text('$_leadCount'), child: const Icon(Icons.campaign_rounded)),
            label: bi(T.leads),
          ),
          NavigationDestination(
              icon: const Icon(Icons.event_note_outlined),
              selectedIcon: const Icon(Icons.event_note_rounded),
              label: bi(T.appointments)),
          NavigationDestination(
              icon: const Icon(Icons.account_balance_wallet_outlined),
              selectedIcon: const Icon(Icons.account_balance_wallet_rounded),
              label: bi(T.wallet)),
        ],
      ),
    );
  }
}

// ─────────────────────────── Leads feed ───────────────────────────

typedef _Feed = ({List<Lead> leads, Wallet wallet, Map<String, dynamic>? profile, String? city});

/// Lowest lead fee (≤ Rs. 1,500 slab). A wallet below this sees no leads at all.
const _minLeadFee = 350;

class _LeadsTab extends StatefulWidget {
  const _LeadsTab({required this.onAccepted, required this.onCount, required this.onOpenWallet});
  final ValueChanged<int> onAccepted;
  final ValueChanged<int> onCount;
  final VoidCallback onOpenWallet;
  @override
  State<_LeadsTab> createState() => _LeadsTabState();
}

class _LeadsTabState extends State<_LeadsTab> {
  _Feed? _feed;
  Object? _error;
  Set<int> _seen = {};
  Set<int> _fresh = {};
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    // New requests show up on their own — no need to pull to refresh.
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _load(silent: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    try {
      final r = await Future.wait([Repo.leadFeed(), Repo.wallet(), Repo.myDoctorProfile(), Repo.cities()]);
      final profile = r[2] as Map<String, dynamic>?;
      final cityId = profile?['city_id'];
      final city = (r[3] as List<City>).where((c) => c.id == cityId).map((c) => c.name).firstOrNull;
      final leads = r[0] as List<Lead>;
      final ids = leads.map((l) => l.postId).toSet();
      final brandNew = _feed == null ? <int>{} : ids.difference(_seen);
      if (!mounted) return;
      setState(() {
        _feed = (leads: leads, wallet: r[1] as Wallet, profile: profile, city: city);
        _error = null;
        _fresh = {..._fresh.intersection(ids), ...brandNew};
        _seen = ids;
      });
      widget.onCount(leads.length);
      if (brandNew.isNotEmpty) {
        HapticFeedback.vibrate();
        SystemSound.play(SystemSoundType.alert);
        showOk(context,
            tr('🔔 ${brandNew.length} new patient request${brandNew.length > 1 ? 's' : ''}!', '🔔 ${brandNew.length} نئی مریض درخواست!'));
      }
    } catch (e, st) {
      logError(e, st);
      if (mounted && !silent) setState(() => _error = e);
    }
  }

  Future<void> _accept(Lead l) async {
    final yes = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AcceptSheet(l),
    );
    if (yes != true || !mounted) return;
    try {
      final id = await Repo.acceptLead(l.postId);
      if (!mounted) return;
      showOk(context, bi(('Lead accepted! Call the patient now', 'لیڈ قبول ہو گئی! ابھی مریض کو کال کریں')));
      _load(silent: true);
      widget.onAccepted(id);
    } catch (e) {
      if (!mounted) return;
      showError(context, e);
      _load(silent: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = _feed;
    if (f == null && _error == null) return const SkeletonList();
    if (f == null) {
      return ListView(padding: const EdgeInsets.all(24), children: [
        const SizedBox(height: 60),
        const Center(child: IconBadge(Icons.wifi_off_rounded, color: AppColors.danger, size: 72)),
        Padding(padding: const EdgeInsets.all(16), child: Text(errorText(_error!), textAlign: TextAlign.center)),
        Center(
          child: FilledButton.tonalIcon(
              onPressed: _load, icon: const Icon(Icons.refresh_rounded), label: Text(tr('Retry', 'دوبارہ کوشش کریں'))),
        ),
      ]);
    }
    final paused = f.profile?['is_accepting_leads'] == false;
    final lowBalance = f.wallet.available < _minLeadFee;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        _LiveStrip(feed: f, paused: paused),
        if (paused)
          _Warning(
            icon: Icons.pause_circle_rounded,
            color: AppColors.warning,
            text: ('You are paused. Turn on "Accepting new leads" in settings to receive requests.',
                'آپ نے لیڈز روک رکھی ہیں۔ درخواستیں حاصل کرنے کے لیے ترتیبات میں "نئی لیڈز" آن کریں۔'),
            action: (('Settings', 'ترتیبات'), () => context.push('/doctor/settings')),
          )
        else if (lowBalance)
          _Warning(
            icon: Icons.account_balance_wallet_rounded,
            color: AppColors.danger,
            text: (
              'Your wallet has ${rs(f.wallet.available)}. Requests appear only when your balance covers the lead fee '
                  '(Rs. 350 – 1,000). Top up to start receiving patients.',
              'آپ کے والٹ میں ${rs(f.wallet.available)} ہیں۔ درخواستیں تب ہی نظر آتی ہیں جب بیلنس لیڈ فیس '
                  '(350 – 1,000 روپے) جتنا ہو۔ مریض حاصل کرنے کے لیے ری چارج کریں۔'
            ),
            action: (T.topUp, widget.onOpenWallet),
          ),
        const SizedBox(height: 4),
        if (f.leads.isEmpty)
          EmptyState(
              Icons.campaign_outlined,
              ('No new leads in your area right now. New requests appear here automatically.',
                  'ابھی آپ کے علاقے میں کوئی نئی لیڈ نہیں۔ نئی درخواستیں یہاں خود بخود آ جائیں گی۔'))
        else
          for (var i = 0; i < f.leads.length; i++)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: FadeSlideIn(
                delay: FadeSlideIn.stagger(i),
                child: _LeadCard(f.leads[i], isNew: _fresh.contains(f.leads[i].postId), onAccept: () => _accept(f.leads[i])),
              ),
            ),
        const SizedBox(height: 24),
      ]),
    );
  }
}

/// "Live" header: where requests come from and the balance that unlocks them.
class _LiveStrip extends StatelessWidget {
  const _LiveStrip({required this.feed, required this.paused});
  final _Feed feed;
  final bool paused;

  @override
  Widget build(BuildContext context) {
    final p = feed.profile;
    final areas = (p?['doctor_areas'] as List?)?.length ?? 0;
    final radius = p?['travel_radius_km'];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: paused ? null : AppColors.nightGradient,
        color: paused ? Colors.white : null,
        borderRadius: BorderRadius.circular(22),
        boxShadow: AppColors.softShadow(),
      ),
      child: Row(children: [
        paused
            ? const IconBadge(Icons.pause_rounded, color: AppColors.warning, size: 44)
            : const SizedBox(width: 44, height: 44, child: FittedBox(child: PulseIcon(icon: Icons.sensors_rounded, color: AppColors.primaryLight))),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(paused ? tr('Paused', 'رکا ہوا') : tr('Live · receiving requests', 'لائیو · درخواستیں آ رہی ہیں'),
                style: TextStyle(color: paused ? AppColors.warning : Colors.white, fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text(
              tr('${feed.city ?? '—'} · $areas area${areas == 1 ? '' : 's'}${radius != null ? ' · within $radius km' : ''}',
                  '${feed.city ?? '—'} · $areas علاقے${radius != null ? ' · $radius کلومیٹر تک' : ''}'),
              style: TextStyle(color: paused ? AppColors.muted : Colors.white.withValues(alpha: 0.75), fontSize: 12.5),
            ),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(tr('Wallet', 'والٹ'),
              style: TextStyle(color: paused ? AppColors.muted : Colors.white.withValues(alpha: 0.7), fontSize: 11.5)),
          Text(rs(feed.wallet.available),
              style: TextStyle(color: paused ? AppColors.ink : Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
        ]),
      ]),
    );
  }
}

class _Warning extends StatelessWidget {
  const _Warning({required this.icon, required this.color, required this.text, required this.action});
  final IconData icon;
  final Color color;
  final Bi text;
  final (Bi, VoidCallback) action;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: SoftCard(
          color: color.withValues(alpha: 0.07),
          border: color.withValues(alpha: 0.3),
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              IconBadge(icon, color: color, size: 40),
              const SizedBox(width: 12),
              Expanded(child: Text(bi(text), style: const TextStyle(height: 1.45, fontSize: 13.5))),
            ]),
            const SizedBox(height: 10),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 42), backgroundColor: color),
                onPressed: action.$2,
                child: Text(bi(action.$1)),
              ),
            ),
          ]),
        ),
      );
}

/// Confirmation sheet that spells out what accepting means, step by step.
class _AcceptSheet extends StatelessWidget {
  const _AcceptSheet(this.l);
  final Lead l;

  @override
  Widget build(BuildContext context) {
    final free = l.leadFee == 0;
    final steps = <(IconData, Bi)>[
      free
          ? (Icons.favorite_rounded, ('Your existing patient — no platform fee.', 'آپ کا پرانا مریض — کوئی پلیٹ فارم فیس نہیں۔'))
          : (Icons.lock_clock_rounded,
              ('${rs(l.leadFee)} is held from your wallet (not charged yet).', '${rs(l.leadFee)} آپ کے والٹ میں روک لیے جائیں گے (ابھی کٹیں گے نہیں)۔')),
      (Icons.phone_in_talk_rounded,
          ('You get the patient\'s phone & address. Call them and fill in the appointment form.',
              'آپ کو مریض کا فون اور پتہ مل جائے گا۔ انہیں کال کریں اور اپائنٹمنٹ فارم بھریں۔')),
      (Icons.support_agent_rounded,
          ('Our team calls the patient to confirm the time and fee.', 'ہماری ٹیم مریض کو کال کر کے وقت اور فیس کی تصدیق کرتی ہے۔')),
      (Icons.home_rounded,
          ('Visit, treat, collect ${rs(l.offeredRate)} from the patient and tap Session End.',
              'وزٹ کریں، علاج کریں، مریض سے ${rs(l.offeredRate)} وصول کریں اور "سیشن ختم" دبائیں۔')),
      free
          ? (Icons.verified_rounded, ('Patient confirms → done.', 'مریض تصدیق کرے → مکمل۔'))
          : (Icons.verified_rounded,
              ('Patient confirms → the fee is charged and future sessions with them are free. Fake lead or no-show? Report it for a refund.',
                  'مریض تصدیق کرے → فیس کٹے گی اور اس مریض کے اگلے سیشن مفت ہوں گے۔ جعلی لیڈ یا مریض غائب؟ رپورٹ کریں، رقم واپس۔')),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          IconBadge(conditionIcon(l.conditionTag), color: conditionColor(l.conditionTag), filled: true, size: 48),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(bi(('Accept this lead?', 'یہ لیڈ قبول کریں؟')),
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              Text('${l.firstName} · ${l.area ?? ''} · ${rs(l.offeredRate)}',
                  style: const TextStyle(color: AppColors.muted)),
            ]),
          ),
        ]),
        const SizedBox(height: 16),
        Text(bi(('What happens after you accept', 'قبول کرنے کے بعد کیا ہوگا')),
            style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.primary)),
        const SizedBox(height: 8),
        for (var i = 0; i < steps.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: AppColors.mint, borderRadius: BorderRadius.circular(8)),
                child: Text('${i + 1}', style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w800, fontSize: 12)),
              ),
              const SizedBox(width: 10),
              Icon(steps[i].$1, size: 18, color: AppColors.muted),
              const SizedBox(width: 8),
              Expanded(child: Text(bi(steps[i].$2), style: const TextStyle(fontSize: 13.5, height: 1.45))),
            ]),
          ),
        const SizedBox(height: 18),
        Row(children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Cancel', 'واپس')),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: DecoratedBox(
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), boxShadow: AppColors.glow(AppColors.primary)),
              child: FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('Accept', 'قبول کریں')),
              ),
            ),
          ),
        ]),
      ]),
    );
  }
}

const _genderLabels = const {'MALE': ('Male', 'مرد'), 'FEMALE': ('Female', 'خاتون'), 'OTHER': ('Other', 'دیگر')};

class _LeadCard extends StatelessWidget {
  const _LeadCard(this.l, {required this.onAccept, this.isNew = false});
  final Lead l;
  final VoidCallback onAccept;
  final bool isNew;

  @override
  Widget build(BuildContext context) {
    final tag = conditionTags[l.conditionTag];
    final c = conditionColor(l.conditionTag);
    final free = l.leadFee == 0;
    return SoftCard(
      padding: EdgeInsets.zero,
      border: isNew ? AppColors.accent.withValues(alpha: 0.6) : null,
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
                Text(tag != null ? bi(tag) : tr('Physiotherapy', 'فزیوتھراپی'),
                    style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 13)),
                const SizedBox(height: 2),
                Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                  Text(rs(l.offeredRate),
                      style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: AppColors.ink, letterSpacing: -0.5)),
                  Text(' ${tr('/ session', 'فی سیشن')}', style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                ]),
              ]),
            ),
            isNew
                ? Pill(tr('NEW', 'نئی'), icon: Icons.fiber_new_rounded, color: AppColors.accent, solid: true)
                : Pill(ago(l.postedAt), icon: Icons.bolt_rounded, color: AppColors.accent),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(l.condition, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, height: 1.4)),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              Pill(
                  '${l.firstName}${l.gender != null ? ' · ${bi(_genderLabels[l.gender] ?? ('', ''))}' : ''}',
                  icon: Icons.person_rounded,
                  color: AppColors.ink),
              Pill(
                  '${l.area ?? tr('Pinned location', 'منتخب لوکیشن')}${l.distanceKm != null ? ' · ${l.distanceKm!.toStringAsFixed(1)} ${tr('km', 'کلومیٹر')}' : ''}',
                  icon: Icons.place_rounded,
                  color: AppColors.info),
              Pill(
                  '${slotLabels[l.slot] != null ? bi(slotLabels[l.slot]!) : l.slot}${l.preferredDate != null ? ' · ${dateOnly(l.preferredDate)}' : ''}',
                  icon: Icons.schedule_rounded,
                  color: AppColors.violet),
            ]),
            if (l.medicalHistory != null) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(14)),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(Icons.medical_information_rounded, color: AppColors.accent, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr('Medical history', 'میڈیکل ہسٹری'),
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: AppColors.accent)),
                      const SizedBox(height: 2),
                      Text(l.medicalHistory!, style: const TextStyle(fontSize: 14, height: 1.4)),
                    ]),
                  ),
                ]),
              ),
            ],
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 8, 8),
              decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(16)),
              child: Row(children: [
                Icon(free ? Icons.favorite_rounded : Icons.confirmation_number_rounded,
                    size: 18, color: free ? AppColors.success : AppColors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    free
                        ? tr('Existing patient · no fee', 'پرانا مریض · کوئی فیس نہیں')
                        : tr('Lead fee: ${rs(l.leadFee)} (one-time)', 'لیڈ فیس: ${rs(l.leadFee)} (ایک بار)'),
                    style: TextStyle(color: free ? AppColors.success : AppColors.primaryDark, fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), boxShadow: AppColors.glow(AppColors.primary)),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size(130, 46)),
                    onPressed: onAccept,
                    icon: const Icon(Icons.check_circle_rounded, size: 18),
                    label: Text(bi(T.accept)),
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
        empty: const EmptyState(Icons.event_note_outlined,
            ('No appointments yet. Accept a lead to get started.', 'ابھی کوئی اپائنٹمنٹ نہیں۔ شروع کرنے کے لیے لیڈ قبول کریں۔')),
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
                        Text('${a.patientName}${a.sessionNumber > 1 ? '  ·  ${tr('session', 'سیشن')} #${a.sessionNumber}' : ''}',
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                        const SizedBox(height: 3),
                        Row(children: [
                          const Icon(Icons.event_rounded, size: 14, color: AppColors.muted),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text('${whenText(a.scheduledAt)} · ${a.location}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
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
