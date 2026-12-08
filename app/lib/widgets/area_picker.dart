import 'package:flutter/material.dart';

import '../core/i18n.dart';
import '../data/models.dart';
import '../data/repo.dart';
import 'pakistan_location_picker.dart';

/// City dropdown + multi-select area chips + travel-radius slider (doctor service area).
class ServiceAreaPicker extends StatefulWidget {
  const ServiceAreaPicker({
    super.key,
    required this.cityId,
    required this.areaIds,
    required this.radiusKm,
    required this.onChanged,
  });
  final int? cityId;
  final Set<int> areaIds;
  final int radiusKm;
  final void Function(int? cityId, Set<int> areaIds, int radiusKm) onChanged;

  @override
  State<ServiceAreaPicker> createState() => _ServiceAreaPickerState();
}

class _ServiceAreaPickerState extends State<ServiceAreaPicker> {
  List<City> _cities = [];
  List<Area> _areas = [];

  @override
  void initState() {
    super.initState();
    Repo.cities().then((c) {
      if (mounted) setState(() => _cities = c);
    });
    if (widget.cityId != null) _loadAreas(widget.cityId!);
  }

  Future<void> _loadAreas(int cityId) async {
    final a = await Repo.areas(cityId);
    if (mounted) setState(() => _areas = a);
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        FormField<int>(
          initialValue: widget.cityId,
          validator: (v) => v == null ? bi(('Required', 'ضروری')) : null,
          builder: (field) => OutlinedButton.icon(
            icon: const Icon(Icons.location_city_outlined),
            label: Text(widget.cityId == null ? bi(T.city) : _cities.where((c) => c.id == widget.cityId).firstOrNull?.name ?? bi(T.city)),
            onPressed: () async {
            final city = await pickPakistanCity(context, _cities);
            if (city == null) return;
            field.didChange(city.id);
            widget.onChanged(city.id, {}, widget.radiusKm);
            setState(() => _areas = []);
            _loadAreas(city.id);
          }),
        ),
        const SizedBox(height: 12),
        Text('${bi(('Areas you serve', 'آپ کے علاقے'))} *', style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        if (widget.cityId == null)
          Text(bi(('Select a city first', 'پہلے شہر منتخب کریں')))
        else ...[
          OutlinedButton.icon(
            icon: const Icon(Icons.search),
            label: Text(bi(('Search area to add', 'علاقہ تلاش کرکے شامل کریں'))),
            onPressed: _areas.isEmpty ? null : () async {
              final area = await pickPakistanArea(context, _areas.where((a) => !widget.areaIds.contains(a.id)).toList());
              if (area != null) widget.onChanged(widget.cityId, {...widget.areaIds, area.id}, widget.radiusKm);
            },
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final area in _areas.where((a) => widget.areaIds.contains(a.id)))
              InputChip(label: Text(area.name), onDeleted: () {
                final next = {...widget.areaIds}..remove(area.id);
                widget.onChanged(widget.cityId, next, widget.radiusKm);
              }),
          ]),
        ],
        const SizedBox(height: 12),
        Text('${bi(('Travel radius', 'سفر کا دائرہ'))}: ${widget.radiusKm} km',
            style: const TextStyle(fontWeight: FontWeight.w600)),
        Slider(
          value: widget.radiusKm.toDouble(),
          min: 1,
          max: 30,
          divisions: 29,
          label: '${widget.radiusKm} km',
          onChanged: (v) => widget.onChanged(widget.cityId, widget.areaIds, v.round()),
        ),
        Text('You will see leads in your selected areas, plus any within this distance of your base location.',
            style: Theme.of(context).textTheme.bodySmall),
      ]);
}
