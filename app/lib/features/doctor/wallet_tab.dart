import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../../widgets/common.dart';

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
            _BalanceCard(d.wallet, onTopup: () async {
              await context.push('/doctor/topup');
              refresh();
            }),
            if (pending.isNotEmpty) const SectionTitle(('Top-up requests', 'ری چارج درخواستیں')),
            for (final t in pending)
              Card(
                child: ListTile(
                  leading: Icon(t['status'] == 'PENDING' ? Icons.hourglass_top : Icons.cancel_outlined),
                  title: Text('${rs(t['amount'] as int)} · ${t['method']}'),
                  subtitle: Text(t['status'] == 'PENDING'
                      ? 'Awaiting approval · ref ${t['txn_reference']}'
                      : 'Rejected: ${t['reject_reason'] ?? ''}'),
                ),
              ),
            const SectionTitle(('Transactions', 'لین دین')),
            if (d.ledger.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('No transactions yet.')),
            for (final t in d.ledger) _LedgerRow(t),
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
    final scheme = Theme.of(context).colorScheme;
    final on = scheme.onPrimary;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [scheme.primary, scheme.primary.withValues(alpha: 0.8)]),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Available balance · دستیاب رقم', style: TextStyle(color: on.withValues(alpha: 0.85))),
        const SizedBox(height: 4),
        Text(rs(w.available), style: TextStyle(color: on, fontSize: 32, fontWeight: FontWeight.w700)),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: _mini('On hold · روکی گئی', rs(w.held), on)),
          Expanded(child: _mini('Total · کل', rs(w.total), on)),
        ]),
        const SizedBox(height: 16),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: scheme.primary),
          onPressed: onTopup,
          icon: const Icon(Icons.add),
          label: Text(bi(T.topUp)),
        ),
        const SizedBox(height: 8),
        Text('Held = lead fees reserved for accepted leads. Deducted after the first session is confirmed; '
            'refunded for fake leads / no-shows.',
            style: TextStyle(color: on.withValues(alpha: 0.8), fontSize: 12)),
      ]),
    );
  }

  Widget _mini(String label, String value, Color c) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(color: c.withValues(alpha: 0.8), fontSize: 12)),
        Text(value, style: TextStyle(color: c, fontSize: 18, fontWeight: FontWeight.w600)),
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
      'TOPUP' => (Icons.add_circle_outline, Colors.green.shade700, '+', 'Top-up'),
      'HOLD' => (Icons.lock_clock, Colors.orange.shade800, '', 'Lead fee on hold'),
      'DEDUCT' => (Icons.remove_circle_outline, Colors.red.shade700, '−', 'Lead fee charged'),
      'REFUND' => (Icons.undo, Colors.green.shade700, '+', 'Lead fee refunded'),
      _ => (Icons.tune, Colors.blueGrey, (t['direction'] as int) < 0 ? '−' : '+', 'Adjustment'),
    };
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: color),
      title: Text(label),
      subtitle: Text('${t['note'] ?? ''}\n${whenText(parseDt(t['created_at']))}', maxLines: 2),
      isThreeLine: true,
      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text('$sign${rs(amount)}', style: TextStyle(color: color, fontWeight: FontWeight.w600)),
        Text('Bal ${rs(t['available_after'] as int)}', style: Theme.of(context).textTheme.bodySmall),
      ]),
    );
  }
}
