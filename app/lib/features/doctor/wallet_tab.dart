import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';

typedef _WalletData = ({Wallet wallet, List<Map<String, dynamic>> ledger, List<Map<String, dynamic>> topups});

class WalletTab extends StatelessWidget {
  const WalletTab({super.key});

  Future<_WalletData> _load() async {
    final r = await Future.wait([Repo.wallet(), Repo.ledger(), Repo.myTopups()]);
    return (
      wallet: r[0] as Wallet,
      ledger: r[1] as List<Map<String, dynamic>>,
      topups: r[2] as List<Map<String, dynamic>>,
    );
  }

  @override
  Widget build(BuildContext context) => AsyncList<_WalletData>(
        load: _load,
        builder: (context, d, refresh) {
          final pending = d.topups.where((t) => t['status'] != 'APPROVED').take(5).toList();
          return ListView(padding: const EdgeInsets.all(16), children: [
            FadeSlideIn(child: _BalanceCard(d.wallet, onTopup: () async {
              await context.push('/doctor/topup');
              refresh();
            })),
            if (pending.isNotEmpty) const SectionTitle(('Top-up requests', 'ری چارج درخواستیں')),
            for (final t in pending)
              Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  leading: IconBadge(t['status'] == 'PENDING' ? Icons.hourglass_top_rounded : Icons.cancel_rounded,
                      color: t['status'] == 'PENDING' ? AppColors.warning : AppColors.danger, size: 40),
                  title: Text('${rs(t['amount'] as int)} · ${t['method']}'),
                  subtitle: Text(t['status'] == 'PENDING'
                      ? tr('Awaiting approval · ref ${t['txn_reference']}', 'منظوری کا انتظار · ریفرنس ${t['txn_reference']}')
                      : tr('Rejected: ${t['reject_reason'] ?? ''}', 'مسترد: ${t['reject_reason'] ?? ''}')),
                ),
              ),
            const SectionTitle(('Transactions', 'لین دین')),
            if (d.ledger.isEmpty)
              const EmptyState(Icons.receipt_long_rounded, ('No transactions yet.', 'ابھی کوئی لین دین نہیں'))
            else
              SoftCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Column(children: [
                  for (var i = 0; i < d.ledger.length; i++) ...[
                    if (i > 0) const Divider(),
                    _LedgerRow(d.ledger[i]),
                  ],
                ]),
              ),
            const SizedBox(height: 16),
          ]);
        },
      );
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard(this.w, {required this.onTopup});
  final Wallet w;
  final VoidCallback onTopup;

  @override
  Widget build(BuildContext context) {
    final heldShare = w.total == 0 ? 0.0 : w.held / w.total;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: AppColors.nightGradient,
        borderRadius: BorderRadius.circular(26),
        boxShadow: AppColors.glow(AppColors.ink),
      ),
      child: Stack(children: [
        Positioned(
          right: -40,
          top: -40,
          child: Container(
            width: 160,
            height: 160,
            decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.primaryLight.withValues(alpha: 0.18)),
          ),
        ),
        Positioned(
          right: 40,
          bottom: -60,
          child: Container(
            width: 120,
            height: 120,
            decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.accent.withValues(alpha: 0.14)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(22),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.account_balance_wallet_rounded, color: Colors.white70, size: 18),
              const SizedBox(width: 8),
              Text(bi(('Available balance', 'دستیاب رقم')), style: TextStyle(color: Colors.white.withValues(alpha: 0.8))),
            ]),
            const SizedBox(height: 6),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: w.available.toDouble()),
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeOutCubic,
              builder: (_, v, __) => Text(rs(v.round()),
                  style: const TextStyle(color: Colors.white, fontSize: 36, fontWeight: FontWeight.w800, letterSpacing: -1)),
            ),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: 1 - heldShare,
                minHeight: 6,
                backgroundColor: AppColors.accent.withValues(alpha: 0.7),
                valueColor: const AlwaysStoppedAnimation(AppColors.primaryLight),
              ),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: _mini(bi(('On hold', 'روکی گئی')), rs(w.held), AppColors.accent)),
              Expanded(child: _mini(bi(('Total', 'کل')), rs(w.total), AppColors.primaryLight)),
            ]),
            const SizedBox(height: 18),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: AppColors.ink),
              onPressed: onTopup,
              icon: const Icon(Icons.add_rounded),
              label: Text(bi(T.topUp)),
            ),
            const SizedBox(height: 10),
            Text(bi(('Held = lead fees reserved for accepted leads. Deducted after the first session is confirmed; '
                'refunded for fake leads / no-shows.', 'روکی گئی رقم = قبول شدہ لیڈز کی فیس۔ پہلے سیشن کی تصدیق کے بعد کٹتی ہے؛ جعلی لیڈ یا مریض غائب ہونے پر واپس۔')),
                style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 12, height: 1.4)),
          ]),
        ),
      ]),
    );
  }

  Widget _mini(String label, String value, Color dot) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
            width: 8, height: 8, margin: const EdgeInsets.only(top: 5, right: 8),
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 12)),
          Text(value, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
        ]),
      ]);
}

class _LedgerRow extends StatelessWidget {
  const _LedgerRow(this.t);
  final Map<String, dynamic> t;

  @override
  Widget build(BuildContext context) {
    final type = t['type'] as String;
    final amount = t['amount'] as int;
    final (IconData icon, Color color, String sign, String label) = switch (type) {
      'TOPUP' => (Icons.south_west_rounded, AppColors.success, '+', tr('Top-up', 'ری چارج')),
      'HOLD' => (Icons.lock_clock_rounded, AppColors.warning, '', tr('Lead fee on hold', 'لیڈ فیس روکی گئی')),
      'DEDUCT' => (Icons.north_east_rounded, AppColors.danger, '−', tr('Lead fee charged', 'لیڈ فیس کٹ گئی')),
      'REFUND' => (Icons.undo_rounded, AppColors.success, '+', tr('Lead fee refunded', 'لیڈ فیس واپس')),
      _ => (Icons.tune_rounded, AppColors.info, (t['direction'] as int) < 0 ? '−' : '+', tr('Adjustment', 'ایڈجسٹمنٹ')),
    };
    final note = (t['note'] ?? '').toString();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        IconBadge(icon, color: color, size: 42),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
            if (note.isNotEmpty)
              Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
            Text(whenText(parseDt(t['created_at'])), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('\u200E$sign${rs(amount)}', style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 15)),
          Text('${tr('Bal', 'بیلنس')} ${rs(t['available_after'] as int)}', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
        ]),
      ]),
    );
  }
}
