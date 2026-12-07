import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/i18n.dart';
import '../../core/errors.dart';
import '../../core/format.dart';
import '../../data/repo.dart';
import '../../widgets/common.dart';

/// Existing patients (first session settled) → book repeat sessions with Rs. 0 platform fee.
class LinkedPatientsScreen extends StatelessWidget {
  const LinkedPatientsScreen({super.key});

  Future<void> _book(BuildContext context, Map<String, dynamic> p) async {
    final at = await pickDateTime(context);
    if (at == null || !context.mounted) return;
    final rateCtrl = TextEditingController();
    final rate = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Session rate for ${p['name']}', '${p['name']} کے سیشن کی فیس')),
        content: TextField(
          controller: rateCtrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(prefixText: 'Rs. '),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel', 'واپس'))),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(100, 44)),
            onPressed: () => Navigator.pop(ctx, int.tryParse(rateCtrl.text)),
            child: Text(tr('Book', 'بُک کریں')),
          ),
        ],
      ),
    );
    if (rate == null || !context.mounted) return;
    try {
      final id = await Repo.bookRepeat(p['patient_id'] as String, at, rate, null);
      if (!context.mounted) return;
      showOk(context, bi(('Session booked — no platform fee', 'کوئی پلیٹ فارم فیس نہیں')));
      context.push('/doctor/appt/$id');
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(bi(('My patients', 'میرے مریض')))),
        body: Narrow(
          child: AsyncList<List<Map<String, dynamic>>>(
            load: Repo.linkedPatients,
            empty: const EmptyState(Icons.people_outline,
                ('Patients appear here after their first session is completed.', 'پہلے سیشن کے بعد مریض یہاں نظر آئیں گے۔')),
            builder: (context, list, _) => ListView(padding: const EdgeInsets.all(16), children: [
              Card(
                color: Theme.of(context).colorScheme.primaryContainer,
                child: Padding(
                  padding: EdgeInsets.all(14),
                  child: Text(bi(('Repeat sessions with your patients have NO platform fee — 100% your earnings.', 'اپنے مریضوں کے ساتھ دوبارہ سیشنز پر کوئی پلیٹ فارم فیس نہیں — پوری کمائی آپ کی۔'))),
                ),
              ),
              const SizedBox(height: 12),
              for (final p in list)
                Card(
                  child: ListTile(
                    title: Text(p['name'] as String),
                    subtitle: Text(tr('${p['phone']} · ${p['sessions_done']} sessions · since ${dateOnly(parseDt(p['linked_since']))}',
                        '${p['phone']} · ${p['sessions_done']} سیشن · ${dateOnly(parseDt(p['linked_since']))} سے')),
                    trailing: FilledButton.tonal(
                      style: FilledButton.styleFrom(minimumSize: const Size(80, 40)),
                      onPressed: () => _book(context, p),
                      child: Text(tr('Book', 'بُک کریں')),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      );
}
