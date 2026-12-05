import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../../widgets/common.dart';
import '../../widgets/location.dart';

/// Short pain & budget form.
class NewPostScreen extends StatefulWidget {
  const NewPostScreen({super.key});
  @override
  State<NewPostScreen> createState() => _NewPostScreenState();
}

class _NewPostScreenState extends State<NewPostScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _condition = TextEditingController();
  final _budget = TextEditingController(text: '2000');

  List<City> _cities = [];
  List<Area> _areas = [];
  City? _city;
  Area? _area;
  String? _tag;
  String _slot = 'EVENING';
  DateTime? _date;
  LatLng? _pos;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Repo.cities().then((c) => setState(() => _cities = c));
  }

  Future<void> _pickCity(City? c) async {
    setState(() {
      _city = c;
      _area = null;
      _areas = [];
    });
    if (c != null) {
      final a = await Repo.areas(c.id);
      if (mounted) setState(() => _areas = a);
    }
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (_area == null && _pos == null) {
      showOk(context, 'Choose your area or use current location · علاقہ منتخب کریں');
      return;
    }
    setState(() => _busy = true);
    final ok = await guarded(context, () async {
      await Repo.createPost(
        name: _name.text.trim(),
        cityId: _city!.id,
        areaId: _area?.id,
        lat: _pos?.lat,
        lng: _pos?.lng,
        address: _address.text.trim().isEmpty ? null : _address.text.trim(),
        condition: _condition.text.trim(),
        conditionTag: _tag,
        slot: _slot,
        preferredDate: _date,
        offeredRate: int.parse(_budget.text),
      );
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      showOk(context, 'Posted! Nearby physios can now see your request · درخواست بھیج دی گئی');
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(bi(T.postNeed))),
        body: Narrow(
          child: Form(
            key: _form,
            child: ListView(padding: const EdgeInsets.all(16), children: [
              _label(T.yourName),
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(hintText: 'e.g. Ayesha Khan'),
                validator: (v) => (v ?? '').trim().length < 2 ? 'Required · ضروری' : null,
              ),
              _label(T.condition),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: conditionTags.entries
                    .map((e) => ChoiceChip(
                          label: Text(e.value.$1),
                          selected: _tag == e.key,
                          onSelected: (s) => setState(() => _tag = s ? e.key : null),
                        ))
                    .toList(),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _condition,
                maxLines: 3,
                decoration: const InputDecoration(hintText: 'e.g. Lower back pain for 2 weeks, hard to bend'),
                validator: (v) => (v ?? '').trim().length < 5 ? 'Please describe briefly · مختصر بتائیں' : null,
              ),
              _label(T.city),
              DropdownButtonFormField<City>(
                value: _city,
                hint: const Text('Select city · شہر منتخب کریں'),
                items: _cities.map((c) => DropdownMenuItem(value: c, child: Text(c.name))).toList(),
                onChanged: _pickCity,
                validator: (v) => v == null ? 'Required · ضروری' : null,
              ),
              _label(T.area),
              DropdownButtonFormField<Area>(
                value: _area,
                hint: const Text('Select area · علاقہ منتخب کریں'),
                items: _areas.map((a) => DropdownMenuItem(value: a, child: Text(a.name))).toList(),
                onChanged: (a) => setState(() => _area = a),
              ),
              LocationButton(label: T.useMyLocation, value: _pos, onChanged: (p) => setState(() => _pos = p)),
              _label(T.address),
              TextFormField(
                controller: _address,
                maxLines: 2,
                decoration: const InputDecoration(hintText: 'e.g. House 12, Street 4, Block K'),
              ),
              _label(T.preferredTime),
              SegmentedButton<String>(
                segments: slotLabels.entries
                    .map((e) => ButtonSegment(value: e.key, label: Text(e.value.$1.split(' ').first)))
                    .toList(),
                selected: {_slot},
                onSelectionChanged: (s) => setState(() => _slot = s.first),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.calendar_today, size: 18),
                label: Text(_date == null ? 'Any day (optional) · کوئی بھی دن' : dateOnly(_date)),
                onPressed: () async {
                  final now = DateTime.now();
                  final d = await showDatePicker(
                      context: context, firstDate: now, lastDate: now.add(const Duration(days: 30)), initialDate: now);
                  setState(() => _date = d);
                },
              ),
              _label(T.budget),
              TextFormField(
                controller: _budget,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(prefixText: 'Rs. '),
                validator: (v) {
                  final n = int.tryParse(v ?? '');
                  if (n == null || n < 500) return 'Minimum Rs. 500 · کم از کم 500 روپے';
                  if (n > 50000) return 'Too high';
                  return null;
                },
              ),
              const SizedBox(height: 6),
              Text('Typical home session in your city: Rs. 1,500 – 3,500 · عام فیس',
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: _busy ? const CircularProgressIndicator() : Text(bi(T.submit)),
              ),
              const SizedBox(height: 24),
            ]),
          ),
        ),
      );

  Widget _label(Bi b) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 6),
        child: Text(bi(b), style: const TextStyle(fontWeight: FontWeight.w600)),
      );
}
