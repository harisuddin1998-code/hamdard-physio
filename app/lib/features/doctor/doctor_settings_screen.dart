import 'package:flutter/material.dart';

import '../../core/i18n.dart';
import '../../core/errors.dart';
import '../../data/repo.dart';
import '../../widgets/area_picker.dart';
import '../../widgets/common.dart';
import '../../widgets/location.dart';

/// Service area (city / areas / radius / base location) and lead availability toggle.
class DoctorSettingsScreen extends StatefulWidget {
  const DoctorSettingsScreen({super.key});
  @override
  State<DoctorSettingsScreen> createState() => _DoctorSettingsScreenState();
}

class _DoctorSettingsScreenState extends State<DoctorSettingsScreen> {
  Map<String, dynamic>? _p;
  int? _cityId;
  Set<int> _areaIds = {};
  int _radius = 5;
  LatLng? _base;
  bool _accepting = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Repo.myDoctorProfile().then((p) {
      if (!mounted || p == null) return;
      setState(() {
        _p = p;
        _cityId = p['city_id'] as int;
        _areaIds = {for (final a in (p['doctor_areas'] as List? ?? [])) a['area_id'] as int};
        _radius = p['travel_radius_km'] as int;
        _accepting = p['is_accepting_leads'] as bool;
        final lat = (p['base_lat'] as num?)?.toDouble(), lng = (p['base_lng'] as num?)?.toDouble();
        if (lat != null && lng != null) _base = (lat: lat, lng: lng);
      });
    });
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final ok = await guarded(
        context,
        () => Repo.updateDoctorSettings(
              cityId: _cityId!,
              areaIds: _areaIds.toList(),
              radiusKm: _radius,
              baseLat: _base?.lat,
              baseLng: _base?.lng,
              accepting: _accepting,
            ));
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) showOk(context, bi(('Saved', 'محفوظ ہو گیا')));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(actions: [IconButton(tooltip: bi(('Delete account', 'اکاؤنٹ حذف کریں')), icon: const Icon(Icons.person_remove_outlined), onPressed: () async { final yes = await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: Text(bi(('Request account deletion?', 'اکاؤنٹ حذف کرنے کی درخواست؟'))), actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: Text(bi(('Cancel', 'منسوخ')))), FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(bi(('Request', 'درخواست'))))])); if (yes == true && context.mounted) { await Repo.requestAccountDeletion(); if (context.mounted) showOk(context, bi(('Deletion request submitted.', 'حذف کرنے کی درخواست جمع ہوگئی۔'))); } })], title: Text(bi(('Settings', 'ترتیبات')))),
        body: _p == null
            ? const Center(child: CircularProgressIndicator())
            : Narrow(
                child: ListView(padding: const EdgeInsets.all(16), children: [
                  const SectionTitle(('Language', 'زبان')),
                  const Align(alignment: AlignmentDirectional.centerStart, child: LangToggle()),
                  const SizedBox(height: 8),
                  Card(
                    child: SwitchListTile(
                      value: _accepting,
                      onChanged: (v) => setState(() => _accepting = v),
                      title: Text(bi(('Accepting new leads', 'نئی لیڈز وصول کریں'))),
                      subtitle: Text(bi(('Turn off when you are fully booked or on leave.', 'مصروف ہوں یا چھٹی پر ہوں تو بند کر دیں۔'))),
                    ),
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
                      label: ('Set base location', 'اپنی بنیادی لوکیشن سیٹ کریں'),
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
                  const SectionTitle(('Profile', 'پروفائل')),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        InfoRow(Icons.badge_outlined, '${_p!['full_name']} · ${_p!['degree_title']}'),
                        InfoRow(Icons.credit_card, '${tr('CNIC', 'شناختی کارڈ')} ${_p!['cnic_number']}'),
                        InfoRow(Icons.account_balance_outlined,
                            '${_p!['payout_method']} · ${_p!['payout_account_no']} (${_p!['payout_account_title']})'),
                        const SizedBox(height: 4),
                        Text(bi(('To change verified details, contact operations.', 'تصدیق شدہ تفصیلات بدلنے کے لیے ہماری ٹیم سے رابطہ کریں۔')),
                            style: Theme.of(context).textTheme.bodySmall),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _busy || _cityId == null ? null : _save,
                    child: _busy ? const CircularProgressIndicator() : Text(bi(('Save', 'محفوظ کریں'))),
                  ),
                ]),
              ),
      );
}
