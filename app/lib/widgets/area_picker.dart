import 'package:flutter/material.dart';

import '../core/i18n.dart';
import '../data/models.dart';
import '../data/repo.dart';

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
        DropdownButtonFormField<int>(
          value: widget.cityId,
          decoration: InputDecoration(labelText: bi(T.city)),
          items: _cities.map((c) => DropdownMenuItem(value: c.id, child: Text(c.name))).toList(),
          validator: (v) => v == null ? 'Required' : null,
          onChanged: (v) {
            widget.onChanged(v, {}, widget.radiusKm);
            setState(() => _areas = []);
            if (v != null) _loadAreas(v);
          },
        ),
        const SizedBox(height: 12),
        Text('${bi(('Areas you serve', 'آپ کے علاقے'))} *', style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        if (widget.cityId == null)
          const Text('Select a city first')
        else
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: _areas
                .map((a) => FilterChip(
                      label: Text(a.name),
                      selected: widget.areaIds.contains(a.id),
                      onSelected: (s) {
                        final next = {...widget.areaIds};
                        s ? next.add(a.id) : next.remove(a.id);
                        widget.onChanged(widget.cityId, next, widget.radiusKm);
                      },
                    ))
                .toList(),
          ),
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
