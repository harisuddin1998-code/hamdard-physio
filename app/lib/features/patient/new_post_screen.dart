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
import '../../widgets/doc_picker.dart';
import '../../widgets/ui.dart';
import '../../widgets/location.dart';
import '../../widgets/pakistan_location_picker.dart';

/// Short pain & budget form.
class NewPostScreen extends StatefulWidget {
  const NewPostScreen({super.key, this.initialTag, this.initialCategoryId, this.initialCategorySlug});

  /// Pre-selected condition (from the home screen quick-picks).
  final String? initialTag;
  final int? initialCategoryId;
  final String? initialCategorySlug;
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
  List<Map<String, dynamic>> _categories = [];
  List<Map<String, dynamic>> _services = [];
  int? _categoryId;
  int? _serviceId;
  String _appointmentType = 'HOME_VISIT';
  String _consultationMode = 'HOME_VISIT';
  bool _emergencyScreened = false;

  // Safety details: gender + CNIC are asked once and reused; medical history is optional.
  static const _genders = [
    ('MALE', ('Male', 'مرد')),
    ('FEMALE', ('Female', 'خاتون')),
    ('OTHER', ('Other', 'دیگر')),
  ];
  String? _gender;
  final _cnic = TextEditingController();
  PickedDoc? _cnicPhoto;
  Map<String, dynamic>? _identity; // already on file (gender + last 4 digits)
  bool _changeId = false;
  bool _hasMedical = false;
  final _medical = TextEditingController();

  bool get _needsCnic => _identity == null || _changeId;
  String get _selectedCategoryName => (_categories.firstWhere((c) => c['id'] == _categoryId, orElse: () => <String, dynamic>{'name': 'Healthcare professional'})['name'] as String?) ?? 'Healthcare professional';

  @override
  void initState() {
    super.initState();
    Repo.cities().then((c) => setState(() => _cities = c));
    Repo.professionalCategories().then((items) async {
      if (!mounted) return;
      final fallback = items.cast<Map<String, dynamic>>().firstWhere(
        (c) => c['slug'] == 'physiotherapists',
        orElse: () => items.isNotEmpty ? items.first : <String, dynamic>{},
      );
      Map<String, dynamic>? slugMatch;
      if (widget.initialCategorySlug != null) {
        for (final c in items) {
          if (c['slug'] == widget.initialCategorySlug) { slugMatch = c; break; }
        }
      }
      setState(() { _categories = items; _categoryId = widget.initialCategoryId ?? (slugMatch?['id'] as int?) ?? (fallback['id'] as int?); });
      if (_categoryId != null) await _loadServices(_categoryId!);
    });
    Repo.myIdentity().then((id) {
      if (!mounted) return;
      setState(() {
        _identity = id;
        _gender ??= id?['gender'] as String?;
      });
    }).catchError((_) {});
  }

  Future<void> _loadServices(int categoryId) async {
    final services = await Repo.serviceCatalogue(categoryId);
    if (!mounted) return;
    setState(() {
      _services = services;
      _serviceId = services.isEmpty ? null : services.first['id'] as int;
      final types = (services.isEmpty ? const ['HOME_VISIT'] : List<String>.from(services.first['allowed_appointment_types'] ?? const ['HOME_VISIT']));
      _appointmentType = types.first;
      _consultationMode = types.contains('ONLINE') ? 'ONLINE' : 'HOME_VISIT';
    });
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
    if (_gender == null) {
      showOk(context, bi(('Please select your gender', 'اپنی جنس منتخب کریں')));
      return;
    }
    if (_needsCnic && _cnicPhoto == null) {
      showOk(context, bi(('Please upload a photo of your CNIC', 'اپنے شناختی کارڈ کی تصویر اپ لوڈ کریں')));
      return;
    }
    if (_categoryId == null || _serviceId == null) {
      showOk(context, bi(('Please choose a healthcare service', 'Ø¨Ø±Ø§Û Ú©Ø±Ù… ØµØ­Øª Ú©ÛŒ Ø®Ø¯Ù…Øª Ù…Ù†ØªØ®Ø¨ Ú©Ø±ÛŒÚº')));
      return;
    }
    if (!_emergencyScreened) {
      showOk(context, bi(('Please confirm that this is not an emergency. Call local emergency services for urgent danger.', 'Ø¨Ø±Ø§Û Ú©Ø±Ù… ØªØµØ¯ÛŒÙ‚ Ú©Ø±ÛŒÚº Ú©Û ÛŒÛ Ø§ÛŒÙ…Ø±Ø¬Ù†Ø³ÛŒ Ù†ÛÛŒÚº ÛÛ’Û” ÙÙˆØ±ÛŒ Ø®Ø·Ø±Û’ Ù…ÛŒÚº Ø§Ù…Ø¯Ø§Ø¯ÛŒ Ø®Ø¯Ù…Ø§Øª Ú©Ùˆ Ú©Ø§Ù„ Ú©Ø±ÛŒÚº')));
      return;
    }
    setState(() => _busy = true);
    final ok = await guarded(context, () async {
      final cnicPath = _needsCnic && _cnicPhoto != null
          ? await Repo.upload('patient-ids', 'cnic', _cnicPhoto!.bytes, _cnicPhoto!.ext)
          : null;
      await Repo.createSpecialtyPost(
        patientName: _name.text.trim(),
        cityId: _city!.id,
        areaId: _area?.id,
        lat: _pos?.lat,
        lng: _pos?.lng,
        address: _address.text.trim(),
        condition: _condition.text.trim(),
        conditionTag: _tag,
        preferredSlot: _slot,
        preferredDate: _date,
        offeredRate: int.parse(_budget.text),
        categoryId: _categoryId!,
        serviceId: _serviceId!,
        appointmentType: _appointmentType,
        consultationMode: _consultationMode,
        familyMemberConsent: false,
        emergencyScreened: _emergencyScreened,
        gender: _gender,
        cnicNumber: _needsCnic ? _cnic.text : null,
        cnicPath: cnicPath,
        medicalHistory: _hasMedical ? _medical.text.trim() : null,
      );
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      showOk(context, bi(('Request sent! A verified $_selectedCategoryName will contact you.', 'درخواست بھیج دی گئی! تصدیق شدہ ماہر آپ سے رابطہ کرے گا۔')));
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('Book $_selectedCategoryName')),
        body: Narrow(
          child: Form(
            key: _form,
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
              _Section(n: 0, icon: Icons.medical_services_rounded, title: ('Choose healthcare service', 'ØµØ­Øª Ú©ÛŒ Ø®Ø¯Ù…Øª Ù…Ù†ØªØ®Ø¨ Ú©Ø±ÛŒÚº'), children: [
                DropdownButtonFormField<int>(
                  value: _categoryId,
                  decoration: InputDecoration(labelText: tr('Professional category', 'ØµØ­Øª Ú©Û’ Ù…Ø§ÛØ± Ú©ÛŒ Ù‚Ø³Ù…')),
                  items: _categories.map((c) => DropdownMenuItem<int>(value: c['id'] as int, child: Text(c['name'] as String))).toList(),
                  onChanged: (value) async { if (value == null) return; setState(() => _categoryId = value); await _loadServices(value); },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  value: _serviceId,
                  decoration: InputDecoration(labelText: tr('Service', 'Ø®Ø¯Ù…Øª')),
                  items: _services.map((s) => DropdownMenuItem<int>(value: s['id'] as int, child: Text(s['name'] as String))).toList(),
                  onChanged: (value) {
                    if (value == null) return;
                    final service = _services.firstWhere((s) => s['id'] == value);
                    final types = List<String>.from(service['allowed_appointment_types'] ?? const ['HOME_VISIT']);
                    setState(() {
                      _serviceId = value;
                      _appointmentType = types.first;
                      _consultationMode = types.contains('ONLINE') ? 'ONLINE' : 'HOME_VISIT';
                    });
                  },
                ),
                if (_services.isNotEmpty && _services.first['description'] != null) ...[
                  const SizedBox(height: 8),
                  Text(_services.first['description'] as String, style: const TextStyle(color: AppColors.muted)),
                ],
              ]),
              // ── 1. About you ──
              _Section(n: 1, icon: Icons.person_rounded, title: ('About you', 'آپ کے بارے میں'), children: [
                _label(T.yourName),
                TextFormField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(hintText: tr('e.g. Ayesha Khan', 'مثلاً عائشہ خان'), prefixIcon: Icon(Icons.badge_outlined)),
                  validator: (v) => (v ?? '').trim().length < 2 ? bi(('Required', 'ضروری')) : null,
                ),
                _label(('Gender *', 'جنس *')),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final g in _genders)
                    ChoiceChip(
                      label: Text(bi(g.$2)),
                      selected: _gender == g.$1,
                      onSelected: (_) => setState(() => _gender = g.$1),
                    ),
                ]),
                _label(('CNIC (for safety) *', 'شناختی کارڈ (سب کی حفاظت کے لیے) *')),
                if (!_needsCnic)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: AppColors.mint, borderRadius: BorderRadius.circular(14)),
                    child: Row(children: [
                      const Icon(Icons.verified_user_rounded, color: AppColors.primary, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(tr('CNIC on file · ending \u200E${_identity!['cnic_last4']}',
                            'شناختی کارڈ محفوظ ہے · آخری ہندسے \u200E${_identity!['cnic_last4']}')),
                      ),
                      TextButton(onPressed: () => setState(() => _changeId = true), child: Text(bi(('Change', 'تبدیل')))),
                    ]),
                  )
                else ...[
                  TextFormField(
                    controller: _cnic,
                    keyboardType: TextInputType.number,
                    textDirection: TextDirection.ltr,
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9-]')), LengthLimitingTextInputFormatter(15)],
                    decoration: const InputDecoration(hintText: '35202-1234567-1', prefixIcon: Icon(Icons.credit_card_rounded)),
                    validator: (v) => (v ?? '').replaceAll(RegExp(r'[^0-9]'), '').length != 13
                        ? bi(('Enter the 13-digit CNIC number', 'شناختی کارڈ کا 13 ہندسوں کا نمبر لکھیں'))
                        : null,
                  ),
                  const SizedBox(height: 10),
                  DocPickerTile(
                    label: ('CNIC photo (front)', 'شناختی کارڈ کی تصویر (سامنے)'),
                    value: _cnicPhoto,
                    onChanged: (d) => setState(() => _cnicPhoto = d),
                    allowPdf: false,
                  ),
                ],
                const SizedBox(height: 6),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(Icons.lock_rounded, size: 14, color: AppColors.muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      bi(('Your CNIC is seen only by our verification team. Physiotherapists never see it.',
                          'آپ کا شناختی کارڈ صرف ہماری تصدیقی ٹیم دیکھتی ہے۔ فزیوتھراپسٹ اسے نہیں دیکھتے۔')),
                      style: const TextStyle(color: AppColors.muted, fontSize: 12),
                    ),
                  ),
                ]),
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
                const SizedBox(height: 4),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _hasMedical,
                  onChanged: (v) => setState(() => _hasMedical = v ?? false),
                  title: Text(bi(('I have a medical condition or history the physio should know about',
                      'مجھے کوئی بیماری یا میڈیکل ہسٹری ہے جو فزیو کو معلوم ہونی چاہیے'))),
                  subtitle: Text(bi(('Optional — leave unchecked if you have none', 'اختیاری — کچھ نہ ہو تو خالی چھوڑ دیں'))),
                ),
                if (_hasMedical)
                  TextFormField(
                    controller: _medical,
                    maxLines: 3,
                    maxLength: 1000,
                    decoration: InputDecoration(
                      hintText: tr('e.g. Diabetes, high blood pressure, heart patient, fracture surgery in 2024, allergies',
                          'مثلاً شوگر، بلڈ پریشر، دل کا مریض، 2024 میں فریکچر کا آپریشن، الرجی')),
                    validator: (v) => (v ?? '').trim().length < 3
                        ? bi(('Please describe it briefly', 'مختصراً بیان کریں')) : null,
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
                  validator: (v) => (v ?? '').trim().length < 8
                      ? bi(('Please enter your full home address', 'اپنا مکمل گھر کا پتہ لکھیں')) : null,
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
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _emergencyScreened,
                onChanged: (value) => setState(() => _emergencyScreened = value ?? false),
                title: Text(tr('This is not an emergency and I will call emergency services for urgent danger.', 'ÛŒÛ Ø§ÛŒÙ…Ø±Ø¬Ù†Ø³ÛŒ Ù†ÛÛŒÚº ÛÛ’Û” ÙÙˆØ±ÛŒ Ø®Ø·Ø±Û’ Ù…ÛŒÚº Ø§Ù…Ø¯Ø§Ø¯ÛŒ Ø®Ø¯Ù…Ø§Øª Ú©Ùˆ Ú©Ø§Ù„ Ú©Ø±ÙˆÚº Ú¯Ø§')),
              ),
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
