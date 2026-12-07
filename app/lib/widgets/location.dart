import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../core/errors.dart';
import '../core/i18n.dart';

typedef LatLng = ({double lat, double lng});

/// Optional GPS capture. Matching falls back to the selected area's centroid if not provided.
class LocationButton extends StatefulWidget {
  const LocationButton({super.key, required this.label, required this.value, required this.onChanged});
  final Bi label;
  final LatLng? value;
  final ValueChanged<LatLng?> onChanged;

  @override
  State<LocationButton> createState() => _LocationButtonState();
}

class _LocationButtonState extends State<LocationButton> {
  bool _busy = false;

  Future<void> _locate() async {
    setState(() => _busy = true);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) throw 'Location is turned off';
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        throw 'Location permission denied';
      }
      final p = await Geolocator.getCurrentPosition();
      widget.onChanged((lat: p.latitude, lng: p.longitude));
    } catch (e) {
      if (mounted) showOk(context, bi(('$e', 'لوکیشن دستیاب نہیں')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.value;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: v == null
          ? OutlinedButton.icon(
              onPressed: _busy ? null : _locate,
              icon: _busy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.my_location, size: 18),
              label: Text(bi(widget.label)),
            )
          : InputChip(
              avatar: const Icon(Icons.location_on, size: 18),
              label: Text('${v.lat.toStringAsFixed(4)}, ${v.lng.toStringAsFixed(4)}'),
              onDeleted: () => widget.onChanged(null),
            ),
    );
  }
}
