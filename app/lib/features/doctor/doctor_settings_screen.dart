import 'package:flutter/material.dart';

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
    if (ok) showOk(context, 'Saved · محفوظ ہو گیا');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Settings · ترتیبات')),
        body: _p == null
            ? const Center(child: CircularProgressIndicator())
            : Narrow(
                child: ListView(padding: const EdgeInsets.all(16), children: [
                  Card(
                    child: SwitchListTile(
                      value: _accepting,
                      onChanged: (v) => setState(() => _accepting = v),
                      title: const Text('Accepting new leads · نئی لیڈز'),
                      subtitle: const Text('Turn off when you are fully booked or on leave.'),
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
                      label: ('Set base location', 'بنیادی لوکیشن'),
                      value: _base,
                      onChanged: (p) => setState(() => _base = p)),
                  const SectionTitle(('Profile', 'پروفائل')),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        InfoRow(Icons.badge_outlined, '${_p!['full_name']} · ${_p!['degree_title']}'),
                        InfoRow(Icons.credit_card, 'CNIC ${_p!['cnic_number']}'),
                        InfoRow(Icons.account_balance_outlined,
                            '${_p!['payout_method']} · ${_p!['payout_account_no']} (${_p!['payout_account_title']})'),
                        const SizedBox(height: 4),
                        Text('To change verified details, contact operations.',
                            style: Theme.of(context).textTheme.bodySmall),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _busy || _cityId == null ? null : _save,
                    child: _busy ? const CircularProgressIndicator() : const Text('Save · محفوظ کریں'),
                  ),
                ]),
              ),
      );
}
