import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';
import '../../widgets/location.dart';
import '../../widgets/pakistan_location_picker.dart';

/// Short pain & budget form.
class NewPostScreen extends StatefulWidget {
  const NewPostScreen({super.key, this.initialTag});

  /// Pre-selected condition (from the home screen quick-picks).
  final String? initialTag;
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
  late String? _tag = conditionTags.containsKey(widget.initialTag) ? widget.initialTag : null;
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
      showOk(context, bi(('Choose your area or use current location', 'اپنا علاقہ منتخب کریں یا موجودہ لوکیشن استعمال کریں')));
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
      showOk(context, bi(('Posted! Nearby physios can now see your request', 'درخواست بھیج دی گئی! قریبی فزیو اب اسے دیکھ سکتے ہیں')));
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(bi(T.postNeed))),
        body: Narrow(
          child: Form(
            key: _form,
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
              // ── 1. About you ──
              _Section(n: 1, icon: Icons.person_rounded, title: ('About you', 'آپ کے بارے میں'), children: [
                _label(T.yourName),
                TextFormField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(hintText: tr('e.g. Ayesha Khan', 'مثلاً عائشہ خان'), prefixIcon: Icon(Icons.badge_outlined)),
                  validator: (v) => (v ?? '').trim().length < 2 ? bi(('Required', 'ضروری')) : null,
                ),
              ]),
              // ── 2. Pain ──
              _Section(n: 2, icon: Icons.healing_rounded, title: ('Your pain', 'آپ کا درد'), children: [
                _label(T.condition),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: conditionTags.entries
                      .map((e) => ChoiceChip(
                            avatar: _tag == e.key ? null : Icon(conditionIcon(e.key), size: 16, color: conditionColor(e.key)),
                            label: Text(bi(e.value)),
                            selected: _tag == e.key,
                            onSelected: (s) => setState(() => _tag = s ? e.key : null),
                          ))
                      .toList(),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _condition,
                  maxLines: 3,
                  decoration: InputDecoration(hintText: tr('e.g. Lower back pain for 2 weeks, hard to bend', 'مثلاً دو ہفتوں سے کمر میں درد، جھکنے میں مشکل')),
                  validator: (v) => (v ?? '').trim().length < 5 ? bi(('Please describe briefly', 'مختصراً بیان کریں')) : null,
                ),
              ]),
              // ── 3. Location ──
              _Section(n: 3, icon: Icons.place_rounded, title: ('Where', 'کہاں'), children: [
                _label(T.city),
                FormField<City>(
                  initialValue: _city,
                  validator: (v) => v == null ? bi(('Required', 'ضروری')) : null,
                  builder: (field) => OutlinedButton.icon(
                    icon: const Icon(Icons.location_city_rounded),
                    label: Text(_city?.name ?? bi(('Search city or district', 'شہر یا ضلع تلاش کریں'))),
                    onPressed: () async {
                      final city = await pickPakistanCity(context, _cities);
                      if (city == null) return;
                      field.didChange(city);
                      await _pickCity(city);
                    },
                  ),
                ),
                _label(T.area),
                OutlinedButton.icon(
                  icon: const Icon(Icons.map_rounded),
                  label: Text(_area?.name ?? bi(('Search area or neighbourhood', 'علاقہ یا محلہ تلاش کریں'))),
                  onPressed: _areas.isEmpty ? null : () async {
                    final area = await pickPakistanArea(context, _areas);
                    if (area != null) setState(() => _area = area);
                  },
                ),
                const SizedBox(height: 10),
                LocationButton(label: T.useMyLocation, value: _pos, onChanged: (p) => setState(() => _pos = p),
                  onLocationResolved: (suggestion) async {
                    final cities = _cities.isEmpty ? await Repo.cities() : _cities;
                    final city = cities.where((c) => c.name.toLowerCase() == suggestion.city.name.toLowerCase()).firstOrNull;
                    if (city == null) return;
                    await _pickCity(city);
                    final area = _areas.where((a) => a.name.toLowerCase() == suggestion.area.name.toLowerCase()).firstOrNull;
                    if (!mounted) return;
                    setState(() {
                      _area = area;
                      if (suggestion.address?.isNotEmpty == true) _address.text = suggestion.address!;
                    });
                  }),
                _label(T.address),
                TextFormField(
                  controller: _address,
                  maxLines: 2,
                  decoration: InputDecoration(hintText: tr('e.g. House 12, Street 4, Block K', 'مثلاً مکان 12، گلی 4، بلاک K')),
                ),
                const SizedBox(height: 6),
                Row(children: [
                  Icon(Icons.lock_rounded, size: 14, color: AppColors.muted),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(bi(('Your address is shared only with the physio who accepts', 'آپ کا پتہ صرف اسی فزیو کو دکھایا جائے گا جو قبول کرے')),
                        style: TextStyle(color: AppColors.muted, fontSize: 12)),
                  ),
                ]),
              ]),
              // ── 4. Time & budget ──
              _Section(n: 4, icon: Icons.schedule_rounded, title: ('Time & budget', 'وقت اور بجٹ'), children: [
                _label(T.preferredTime),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<String>(
                    segments: slotLabels.entries
                        .map((e) => ButtonSegment(value: e.key, label: Text(AppLang.isUrdu ? e.value.$2 : e.value.$1.split(' ').first)))
                        .toList(),
                    selected: {_slot},
                    onSelectionChanged: (s) => setState(() => _slot = s.first),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_month_rounded, size: 18),
                  label: Text(_date == null ? bi(('Any day (optional)', 'کوئی بھی دن')) : dateOnly(_date)),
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
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.primaryDark),
                  decoration: const InputDecoration(prefixText: 'Rs. '),
                  validator: (v) {
                    final n = int.tryParse(v ?? '');
                    if (n == null || n < 500) return bi(('Minimum Rs. 500', 'کم از کم 500 روپے'));
                    if (n > 50000) return tr('Too high', 'بہت زیادہ');
                    return null;
                  },
                ),
                const SizedBox(height: 10),
                Wrap(spacing: 8, children: [
                  for (final v in const [1500, 2000, 2500, 3500])
                    ActionChip(
                      label: Text(rs(v)),
                      onPressed: () => setState(() => _budget.text = '$v'),
                    ),
                ]),
                const SizedBox(height: 6),
                Text(bi(('Typical home session in your city: Rs. 1,500 – 3,500', 'آپ کے شہر میں گھر پر سیشن کی عام فیس: 1,500 – 3,500 روپے')),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.muted)),
              ]),
              const SizedBox(height: 16),
              // What happens after submitting — no surprises.
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: AppColors.mint, borderRadius: BorderRadius.circular(16)),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(Icons.info_rounded, color: AppColors.primary, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      bi((
                        'After you submit, verified physios near you see your request (not your phone or address). '
                            'The first to accept calls you to agree on the time.',
                        'جمع کرنے کے بعد آپ کے قریب کے تصدیق شدہ فزیو آپ کی درخواست دیکھیں گے (آپ کا فون یا پتہ نہیں)۔ '
                            'جو پہلے قبول کرے گا وہ وقت طے کرنے کے لیے آپ کو کال کرے گا۔'
                      )),
                      style: const TextStyle(fontSize: 13, height: 1.45, color: AppColors.ink),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 16),
              DecoratedBox(
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), boxShadow: AppColors.glow(AppColors.primary)),
                child: FilledButton.icon(
                  onPressed: _busy ? null : _submit,
                  icon: _busy
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.send_rounded),
                  label: Text(bi(T.submit)),
                ),
              ),
              const SizedBox(height: 28),
            ]),
          ),
        ),
      );

  Widget _label(Bi b) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 8),
        child: Text(bi(b), style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.ink)),
      );
}

/// Numbered form section on a soft card.
class _Section extends StatelessWidget {
  const _Section({required this.n, required this.icon, required this.title, required this.children});
  final int n;
  final IconData icon;
  final Bi title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: FadeSlideIn(
          delay: FadeSlideIn.stagger(n - 1, 70),
          child: SoftCard(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(gradient: AppColors.brandGradient, shape: BoxShape.circle),
                  child: Text('$n', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
                ),
                const SizedBox(width: 10),
                Icon(icon, size: 18, color: AppColors.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(bi(title), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                ),
              ]),
              // each field its own semantics node (otherwise they all merge into the card)
              for (final c in children) Semantics(container: true, child: c),
            ]),
          ),
        ),
      );
}
