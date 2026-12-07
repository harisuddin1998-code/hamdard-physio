import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/config.dart';
import '../../core/errors.dart';
import '../../core/i18n.dart';
import '../../data/repo.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';
import '../../widgets/doc_picker.dart';

/// Manual top-up: doctor sends money via Easypaisa/JazzCash, then submits TID + screenshot for ops approval.
class TopupScreen extends StatefulWidget {
  const TopupScreen({super.key});
  @override
  State<TopupScreen> createState() => _TopupScreenState();
}

class _TopupScreenState extends State<TopupScreen> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController(text: '2000');
  final _sender = TextEditingController();
  final _ref = TextEditingController();
  String _method = 'EASYPAISA';
  PickedDoc? _shot;
  bool _busy = false;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (_shot == null) {
      showOk(context, bi(('Attach the payment screenshot', 'ادائیگی کا اسکرین شاٹ لگائیں')));
      return;
    }
    setState(() => _busy = true);
    final ok = await guarded(context, () async {
      final path = await Repo.upload('topup-proofs', 'topup', _shot!.bytes, _shot!.ext);
      await Repo.requestTopup(int.parse(_amount.text), _method, _sender.text.trim(), _ref.text.trim(), path);
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      showOk(context, bi(('Request sent. Balance updates after verification', 'درخواست بھیج دی گئی۔ تصدیق کے بعد بیلنس اپ ڈیٹ ہوگا')));
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(bi(T.topUp))),
        body: Narrow(
          child: Form(
            key: _form,
            child: ListView(padding: const EdgeInsets.all(16), children: [
              FadeSlideIn(
                child: SoftCard(
                  gradient: AppColors.warmGradient,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Icon(Icons.send_to_mobile_rounded, color: Colors.white, size: 20),
                      SizedBox(width: 8),
                      Text(bi(('1. Send the amount to', '1۔ رقم اس اکاؤنٹ میں بھیجیں')),
                          style: TextStyle(fontWeight: FontWeight.w700, color: Colors.white)),
                    ]),
                    const SizedBox(height: 10),
                    SelectableText('${AppConfig.topupAccountNo}  (${AppConfig.topupAccountTitle})',
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white)),
                    Text(tr('Easypaisa or JazzCash', 'ایزی پیسہ یا جاز کیش'), style: TextStyle(color: Colors.white.withValues(alpha: 0.9))),
                    const SizedBox(height: 12),
                    Text(bi(('2. Enter the transaction ID and attach the screenshot below.', '2۔ نیچے ٹرانزیکشن آئی ڈی درج کریں اور اسکرین شاٹ لگائیں۔')),
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.9))),
                  ]),
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                children: [1000, 2000, 5000, 10000]
                    .map((v) => ActionChip(label: Text('Rs. $v'), onPressed: () => _amount.text = '$v'))
                    .toList(),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _amount,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(labelText: tr('Amount', 'رقم'), prefixText: 'Rs. '),
                validator: (v) {
                  final n = int.tryParse(v ?? '') ?? 0;
                  return n < 500 || n > 200000 ? tr('Between Rs. 500 and Rs. 200,000', '500 سے 200,000 روپے کے درمیان') : null;
                },
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'EASYPAISA', label: Text('Easypaisa')),
                  ButtonSegment(value: 'JAZZCASH', label: Text('JazzCash')),
                ],
                selected: {_method},
                onSelectionChanged: (s) => setState(() => _method = s.first),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _sender,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(labelText: tr('Sent from (account / mobile no.)', 'کس اکاؤنٹ / نمبر سے بھیجا')),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _ref,
                decoration: InputDecoration(labelText: '${tr('Transaction ID (TID)', 'ٹرانزیکشن آئی ڈی (TID)')} *'),
                validator: (v) => (v ?? '').trim().length < 4 ? tr('Required', 'ضروری') : null,
              ),
              const SizedBox(height: 12),
              DocPickerTile(
                label: ('Payment screenshot', 'ادائیگی کا اسکرین شاٹ'),
                value: _shot,
                allowPdf: false,
                onChanged: (d) => setState(() => _shot = d),
              ),
              const SizedBox(height: 16),
              DecoratedBox(
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), boxShadow: AppColors.glow(AppColors.primary)),
                child: FilledButton(
                onPressed: _busy ? null : _submit,
                child: _busy ? const CircularProgressIndicator() : Text(bi(('Submit request', 'درخواست جمع کریں'))),
              ),
              ),
            ]),
          ),
        ),
      );
}
