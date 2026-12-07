import 'package:flutter/material.dart';

import '../../core/errors.dart';
import '../../core/i18n.dart';
import '../../data/models.dart';
import '../../core/theme.dart';
import '../../data/repo.dart';
import '../../widgets/ui.dart';

/// The two 2-tap prompts:
///   ARRIVAL_CHECK    → "Has your physiotherapist arrived?"            Yes / Not yet
///   COMPLETION_CHECK → "Was your session completed satisfactorily?"  Yes / Report issue
class AlertPrompt extends StatefulWidget {
  const AlertPrompt({super.key, required this.appt, required this.onDone});
  final Appt appt;
  final VoidCallback onDone;

  @override
  State<AlertPrompt> createState() => _AlertPromptState();
}

class _AlertPromptState extends State<AlertPrompt> {
  bool _busy = false;

  Map<String, dynamic> get _alert => widget.appt.pendingAlert!;
  bool get _isArrival => _alert['type'] == 'ARRIVAL_CHECK';

  Future<void> _answer(String response, {String? reason, String? description}) async {
    setState(() => _busy = true);
    final ok = await guarded(context, () async {
      final r = await Repo.respondAlert(_alert['id'] as int, response, reason: reason, description: description);
      if (!mounted) return;
      showOk(context, switch (r) {
        'ARRIVED' => bi(('Great! Enjoy your session', 'بہت خوب! آپ کا سیشن اچھا گزرے')),
        'FLAGGED' => bi(('Our team will call you shortly', 'ہماری ٹیم جلد آپ سے رابطہ کرے گی')),
        'SETTLED' => bi(('Thank you!', 'شکریہ!')),
        'DISPUTED' => bi(('Issue reported. Our team will contact you', 'شکایت درج ہو گئی۔ ہماری ٹیم آپ سے رابطہ کرے گی')),
        _ => tr('Saved', 'محفوظ ہو گیا'),
      });
    });
    if (mounted) setState(() => _busy = false);
    if (ok) widget.onDone();
  }

  Future<void> _report() async {
    final result = await showModalBottomSheet<(String, String)>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _IssueSheet(),
    );
    if (result != null) await _answer('REPORT_ISSUE', reason: result.$1, description: result.$2);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: _isArrival ? AppColors.brandGradient : const LinearGradient(
            begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF5B21B6), Color(0xFF7C3AED)]),
        borderRadius: BorderRadius.circular(26),
        boxShadow: AppColors.glow(_isArrival ? AppColors.primary : AppColors.violet),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            PulseIcon(
              icon: _isArrival ? Icons.directions_walk_rounded : Icons.task_alt_rounded,
              color: Colors.white.withValues(alpha: 0.25),
              size: 40,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_isArrival ? bi(('Visit check', 'آمد کی تصدیق')) : bi(('Session check', 'سیشن کی تصدیق')),
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 12, fontWeight: FontWeight.w600)),
                Text(widget.appt.doctorName,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15)),
              ]),
            ),
          ]),
          const SizedBox(height: 12),
          BiText(_isArrival ? T.arrivedQ : T.completedQ,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: Colors.white)),
          const SizedBox(height: 6),
          // Say plainly what each answer does.
          Text(
            _isArrival
                ? bi(('Tap Yes when the physio is at your door. "Not yet" lets our team know so we can call you.',
                    'فزیو دروازے پر پہنچ جائیں تو "جی ہاں" دبائیں۔ "ابھی نہیں" دبانے پر ہماری ٹیم آپ کو کال کرے گی۔'))
                : bi(('Yes confirms your session went well. If something was wrong, report it and we will call you.',
                    '"جی ہاں" سے سیشن کی تصدیق ہوتی ہے۔ اگر کوئی مسئلہ تھا تو رپورٹ کریں، ہم آپ کو کال کریں گے۔')),
            style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 13, height: 1.45),
          ),
          const SizedBox(height: 18),
          if (_busy)
            const Center(child: CircularProgressIndicator(color: Colors.white))
          else
            Row(children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: AppColors.primaryDark),
                  onPressed: () => _answer('YES'),
                  icon: const Icon(Icons.check_circle_rounded),
                  label: Text(bi(T.yes)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(54),
                    backgroundColor: Colors.white.withValues(alpha: 0.12),
                    foregroundColor: Colors.white,
                    side: BorderSide(color: Colors.white.withValues(alpha: 0.6), width: 1.4),
                  ),
                  onPressed: _isArrival ? () => _answer('NOT_YET') : _report,
                  child: Text(bi(_isArrival ? T.notYet : T.reportIssue), textAlign: TextAlign.center),
                ),
              ),
            ]),
        ]),
      ),
    );
  }
}

class _IssueSheet extends StatefulWidget {
  const _IssueSheet();
  @override
  State<_IssueSheet> createState() => _IssueSheetState();
}

class _IssueSheetState extends State<_IssueSheet> {
  String _reason = 'INCOMPLETE_SESSION';
  final _desc = TextEditingController();

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const IconBadge(Icons.report_gmailerrorred_rounded, color: AppColors.danger),
            const SizedBox(width: 12),
            Expanded(child: BiText(T.reportIssue, style: Theme.of(context).textTheme.titleLarge)),
          ]),
          const SizedBox(height: 6),
          Text(bi(('Our team will review it and call you', 'ہماری ٹیم جائزہ لے کر آپ کو کال کرے گی')), style: TextStyle(color: AppColors.muted)),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: disputeReasons.entries
                .map((e) => ChoiceChip(
                      label: Text(bi(e.value)),
                      selected: _reason == e.key,
                      onSelected: (_) => setState(() => _reason = e.key),
                    ))
                .toList(),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _desc,
            maxLines: 3,
            decoration: InputDecoration(hintText: bi(('Tell us what happened (optional)', 'بتائیں کیا ہوا (اختیاری)'))),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => Navigator.pop(context, (_reason, _desc.text.trim())),
            child: Text(bi(('Submit', 'جمع کریں'))),
          ),
        ]),
      );
}
