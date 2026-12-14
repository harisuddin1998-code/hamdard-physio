import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/services.dart';

import '../../core/errors.dart';
import '../../core/i18n.dart';
import '../../data/repo.dart';
import '../../data/session.dart';
import '../../widgets/area_picker.dart';
import '../../widgets/common.dart';
import '../../widgets/doc_picker.dart';
import '../../widgets/location.dart';

/// Online registration: identity, credentials, service area, payout details.
class DoctorRegisterScreen extends StatefulWidget {
  const DoctorRegisterScreen({super.key});
  @override
  State<DoctorRegisterScreen> createState() => _DoctorRegisterScreenState();
}

class _DoctorRegisterScreenState extends State<DoctorRegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _cnic = TextEditingController();
  final _license = TextEditingController();
  final _experience = TextEditingController();
  final _accountNo = TextEditingController();
  final _accountTitle = TextEditingController();

  PickedDoc? _cnicFront, _cnicBack, _degreeDoc, _licenseDoc;
  String _degree = 'DPT';
  String? _gender;
  int? _cityId;
  Set<int> _areaIds = {};
  int _radius = 5;
  LatLng? _base;
  String _payout = 'EASYPAISA';
  bool _consent = false;
  bool _busy = false;
  String _progress = '';
  List<Map<String, dynamic>> _categories = [];
  int? _categoryId;
  final _specialization = TextEditingController();

  List<String> get _degreeOptions {
    String? slug;
    for (final c in _categories) { if (c['id'] == _categoryId) { slug = c['slug'] as String; break; } }
    if (slug == 'general-physicians' || slug == 'doctors' || slug == 'specialist-doctors') return const ['MBBS', 'FCPS', 'MD', 'MPhil'];
    if (slug == 'registered-nurses' || slug == 'nurses') return const ['BSN', 'RN', 'Post-RN'];
    if (slug == 'psychiatrists') return const ['MBBS', 'FCPS Psychiatry', 'MD Psychiatry'];
    if (slug == 'clinical-psychologists' || slug == 'psychologists') return const ['MS Clinical Psychology', 'MPhil Clinical Psychology', 'PhD Psychology'];
    if (slug == 'caregivers') return const ['Caregiver Certificate', 'Patient Care Assistant'];
    if (slug == 'nutritionists') return const ['BS Nutrition', 'MS Nutrition', 'RD'];
    return const ['DPT', 'BSPT', 'MSPT', 'PhD PT'];
  }

  @override
  void initState() {
    super.initState();
    _prefill();
    Repo.registrationCategories().then((items) {
      if (!mounted) return;
      final requested = SessionScope.of(context).requestedCategorySlug;
      final requestedMatch = requested == null ? <Map<String, dynamic>>[] : items.where((c) => c['slug'] == requested).toList();
      final physio = items.where((c) => c['slug'] == 'physiotherapists').toList();
      setState(() { _categories = items; _categoryId = requestedMatch.isNotEmpty ? requestedMatch.first['id'] as int : (physio.isNotEmpty ? physio.first['id'] as int : (items.isNotEmpty ? items.first['id'] as int : null)); });
    });
  }

  /// Rejected doctors resubmit: prefill text fields (documents must be re-uploaded).
  Future<void> _prefill() async {
    final p = await Repo.myDoctorProfile();
    if (p == null || !mounted) return;
    setState(() {
      _name.text = p['full_name'] ?? '';
      _cnic.text = p['cnic_number'] ?? '';
      _license.text = p['license_number'] ?? '';
      _experience.text = '${p['experience_years'] ?? ''}';
      _accountNo.text = p['payout_account_no'] ?? '';
      _accountTitle.text = p['payout_account_title'] ?? '';
      _degree = p['degree_title'] ?? 'DPT';
      _gender = p['gender'];
      _cityId = p['city_id'];
      _areaIds = {for (final a in (p['doctor_areas'] as List? ?? [])) a['area_id'] as int};
      _radius = p['travel_radius_km'] ?? 5;
      _payout = p['payout_method'] ?? 'EASYPAISA';
    });
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (_cnicFront == null || _cnicBack == null || _degreeDoc == null) {
      showOk(context, bi(('Upload CNIC (front & back) and degree', 'شناختی کارڈ اور ڈگری اپ لوڈ کریں')));
      return;
    }
    if (_areaIds.isEmpty) {
      showOk(context, bi(('Select at least one area.', 'کم از کم ایک علاقہ منتخب کریں۔')));
      return;
    }
    if (!_consent) {
      showOk(context, bi(('Please accept the terms', 'شرائط قبول کریں')));
      return;
    }
    setState(() => _busy = true);
    final session = SessionScope.of(context);
    final ok = await guarded(context, () async {
      Future<String> up(String label, PickedDoc d) {
        setState(() => _progress = tr('Uploading $label…', '$label اپ لوڈ ہو رہا ہے…'));
        return Repo.upload('doctor-docs', label, d.bytes, d.ext);
      }

      final front = await up('cnic_front', _cnicFront!);
      final back = await up('cnic_back', _cnicBack!);
      final degree = await up('degree', _degreeDoc!);
      final license = _licenseDoc == null ? null : await up('license', _licenseDoc!);
      setState(() => _progress = tr('Submitting…', 'جمع ہو رہا ہے…'));
      await Repo.registerDoctor({
        'p_full_name': _name.text.trim(),
        'p_cnic_number': _cnic.text.trim(),
        'p_cnic_front_path': front,
        'p_cnic_back_path': back,
        'p_degree_title': _degree,
        'p_degree_doc_path': degree,
        'p_license_number': _license.text.trim().isEmpty ? null : _license.text.trim(),
        'p_license_doc_path': license,
        'p_experience_years': int.parse(_experience.text),
        'p_gender': _gender,
        'p_city_id': _cityId,
        'p_area_ids': _areaIds.toList(),
        'p_travel_radius_km': _radius,
        'p_base_lat': _base?.lat,
        'p_base_lng': _base?.lng,
        'p_payout_method': _payout,
        'p_payout_account_no': _accountNo.text.trim(),
        'p_payout_account_title': _accountTitle.text.trim(),
      });
      if (_categoryId != null) {
        await Repo.setProfessionalCategory(_categoryId!, specialization: _specialization.text.trim());
      }
    });
    if (!mounted) return;
    setState(() {
      _busy = false;
      _progress = '';
    });
    if (ok) {
      session.wantsDoctor = false;
      await session.reload();
      if (mounted) context.go('/doctor/status'); // "under review"
    }
  }

  String? _req(String? v) => (v ?? '').trim().isEmpty ? bi(('Required', 'ضروری')) : null;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(bi(('Healthcare professional registration', 'ہیلتھ پروفیشنل رجسٹریشن'))),
          actions: [
            TextButton(onPressed: () => SessionScope.of(context).signOut(), child: Text(bi(('Log out', 'لاگ آؤٹ')))),
          ],
        ),
        body: Narrow(
          child: Form(
            key: _form,
            child: ListView(padding: const EdgeInsets.all(16), children: [
              const BiText(('Join Hum-Dard — Free Registration', 'ہم درد میں شامل ہوں — مفت رجسٹریشن')),
              const SizedBox(height: 4),
              Text(bi(('Free registration and credential verification. Our team reviews every professional before they can see patient leads.', 'رجسٹریشن اور اسناد کی تصدیق مفت ہے۔ مریضوں کی لیڈز دیکھنے سے پہلے ہماری ٹیم ہر پروفیشنل کی جانچ کرتی ہے۔')),
                  style: Theme.of(context).textTheme.bodySmall),
              const SectionTitle(('Identity', 'شناخت')),
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: '${tr('Full name (as on CNIC)', 'پورا نام (شناختی کارڈ کے مطابق)')} *'),
                validator: _req,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _cnic,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, _CnicFormatter()],
                decoration: InputDecoration(labelText: '${tr('CNIC number', 'شناختی کارڈ نمبر')} *', hintText: '35202-1234567-1'),
                validator: (v) =>
                    RegExp(r'^\d{5}-\d{7}-\d$').hasMatch(v ?? '') ? null : '${tr('Format', 'فارمیٹ')}: 35202-1234567-1',
              ),
              const SizedBox(height: 12),
              DocPickerTile(
                  label: ('CNIC front', 'شناختی کارڈ سامنے'),
                  value: _cnicFront,
                  allowPdf: false,
                  onChanged: (d) => setState(() => _cnicFront = d)),
              DocPickerTile(
                  label: ('CNIC back', 'شناختی کارڈ پیچھے'),
                  value: _cnicBack,
                  allowPdf: false,
                  onChanged: (d) => setState(() => _cnicBack = d)),
              const SizedBox(height: 4),
              DropdownButtonFormField<String>(
                value: _gender,
                decoration: InputDecoration(labelText: tr('Gender (patients may prefer)', 'جنس (کچھ مریض ترجیح دیتے ہیں)')),
                items: [
                  DropdownMenuItem(value: 'FEMALE', child: Text(tr('Female', 'خاتون'))),
                  DropdownMenuItem(value: 'MALE', child: Text(tr('Male', 'مرد'))),
                  DropdownMenuItem(value: 'OTHER', child: Text(tr('Other', 'دیگر'))),
                ],
                onChanged: (v) => setState(() => _gender = v),
              ),
              const SectionTitle(('Qualifications', 'تعلیمی قابلیت')),
              DropdownButtonFormField<int>(
                value: _categoryId,
                decoration: InputDecoration(labelText: tr('Healthcare profession', 'صحت کا پیشہ')),
                items: _categories.map((c) => DropdownMenuItem<int>(value: c['id'] as int, child: Text('${c['name']}${c['is_enabled'] == true ? '' : ' (Coming soon)'}'))).toList(),
                onChanged: (v) => setState(() { _categoryId = v; _degree = _degreeOptions.first; }),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _specialization,
                decoration: InputDecoration(labelText: tr('Specialization / scope of practice', 'تخصص / کام کی حدود')),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: _degree,
                decoration: InputDecoration(labelText: '${tr('Degree', 'ڈگری')} *'),
                items: _degreeOptions
                    .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                    .toList(),
                onChanged: (v) => setState(() => _degree = v!),
              ),
              const SizedBox(height: 12),
              DocPickerTile(
                  label: ('Degree certificate', 'ڈگری'),
                  value: _degreeDoc,
                  onChanged: (d) => setState(() => _degreeDoc = d)),
              TextFormField(
                controller: _license,
                decoration: InputDecoration(labelText: tr('License / council registration no.', 'لائسنس / کونسل رجسٹریشن نمبر')),
              ),
              const SizedBox(height: 12),
              DocPickerTile(
                  label: ('License', 'لائسنس'),
                  value: _licenseDoc,
                  required: false,
                  onChanged: (d) => setState(() => _licenseDoc = d)),
              TextFormField(
                controller: _experience,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(labelText: '${tr('Years of experience', 'تجربہ (سال)')} *'),
                validator: (v) => int.tryParse(v ?? '') == null ? tr('Required', 'ضروری') : null,
              ),
              const SectionTitle(('Service area', 'کام کا علاقہ')),
              ServiceAreaPicker(
                cityId: _cityId,
                areaIds: _areaIds,
                radiusKm: _radius,
                onChanged: (c, a, r) => setState(() {
                  _cityId = c;
                  _areaIds = a;
                  _radius = r;
                }),
              ),
              LocationButton(
                  label: ('Set my base location (for radius)', 'میری بنیادی لوکیشن'),
                  value: _base,
                  onChanged: (p) => setState(() => _base = p),
                  onLocationResolved: (suggestion) async {
                    final cities = await Repo.cities();
                    final city = cities.where((c) => c.name.toLowerCase() == suggestion.city.name.toLowerCase()).firstOrNull;
                    if (city == null || !mounted) return;
                    final areas = await Repo.areas(city.id);
                    final area = areas.where((a) => a.name.toLowerCase() == suggestion.area.name.toLowerCase()).firstOrNull;
                    setState(() {
                      _cityId = city.id;
                      _areaIds = area == null ? {} : {area.id};
                    });
                  }),
              const SectionTitle(('Payout account', 'ادائیگی اکاؤنٹ')),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'EASYPAISA', label: Text('Easypaisa')),
                  ButtonSegment(value: 'JAZZCASH', label: Text('JazzCash')),
                ],
                selected: {_payout},
                onSelectionChanged: (s) => setState(() => _payout = s.first),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _accountNo,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(labelText: '${tr('Account / mobile number', 'اکاؤنٹ / موبائل نمبر')} *'),
                validator: _req,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _accountTitle,
                decoration: InputDecoration(labelText: '${tr('Account title', 'اکاؤنٹ ٹائٹل')} *'),
                validator: _req,
              ),
              const SizedBox(height: 16),
              CheckboxListTile(
                value: _consent,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                onChanged: (v) => setState(() => _consent = v ?? false),
                title: Text(bi((
                    'Registration is free. I confirm my documents are genuine. A platform fee may apply only to the first '
                        'session with a new patient; repeat sessions have no platform fee. The final fee policy will be shown '
                        'before activation.',
                    'میں تصدیق کرتا/کرتی ہوں کہ میرے دستاویزات اصلی ہیں اور مجھے منظور ہے کہ ہر نئے مریض کے پہلے سیشن پر '
                        'میرے پری پیڈ والٹ سے ایک بار لیڈ فیس کٹے گی (سیشن فیس کے مطابق 350 / 600 / 1,000 روپے)۔ '
                        'دوبارہ سیشنز پر کوئی پلیٹ فارم فیس نہیں۔'))),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: _busy ? Text(_progress) : Text(bi(('Submit for verification', 'تصدیق کے لیے جمع کریں'))),
              ),
              const SizedBox(height: 32),
            ]),
          ),
        ),
      );
}

/// 3520212345671 → 35202-1234567-1
class _CnicFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final d = newValue.text.replaceAll('-', '');
    final digits = d.length > 13 ? d.substring(0, 13) : d;
    final b = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i == 5 || i == 12) b.write('-');
      b.write(digits[i]);
    }
    final t = b.toString();
    return TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
  }
}
