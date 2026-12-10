import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../api.dart';
import 'common.dart';
import 'place_map.dart';

/// The workspace map: places the team has pinned, and where the CRM leads are.
class MapTab extends StatefulWidget {
  const MapTab({super.key});
  @override
  State<MapTab> createState() => _MapTabState();
}

class _MapTabState extends State<MapTab> {
  bool _crm = false;

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(8),
        child: SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Places')),
            ButtonSegment(value: true, label: Text('CRM leads')),
          ],
          selected: {_crm},
          onSelectionChanged: (s) => setState(() => _crm = s.first),
        ),
      ),
      Expanded(child: _crm ? const _LeadsMap() : const PlacesMap(base: '/pins')),
    ]);
  }
}

class _LeadsMap extends StatefulWidget {
  const _LeadsMap();
  @override
  State<_LeadsMap> createState() => _LeadsMapState();
}

class _LeadsMapState extends State<_LeadsMap> {
  bool _loading = true;
  String _err = '';
  MapKind _kind = MapKind.street;
  List<Map<String, dynamic>> _data = [];

  @override
  void initState() {
    super.initState();
    MapPrefs.load().then((k) {
      if (mounted) setState(() => _kind = k);
    });
    _load();
  }

  Future<void> _load() async {
    try {
      _data = items(await Api.get('/leads')).where((e) => e['latitude'] != null && e['longitude'] != null).toList();
    } catch (e) {
      _err = '$e';
    }
    if (mounted) setState(() => _loading = false);
  }

  LatLng? _pt(Map<String, dynamic> e) {
    final la = double.tryParse('${e['latitude']}');
    final lo = double.tryParse('${e['longitude']}');
    return (la == null || lo == null) ? null : LatLng(la, lo);
  }

  void _show(Map<String, dynamic> e) {
    showModalBottomSheet(
      context: context,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${e['name']}', style: Theme.of(c).textTheme.titleLarge),
            const SizedBox(height: 6),
            Text('${e['company'] ?? ''} ${e['stage'] ?? ''}'),
            if ('${e['address'] ?? ''}'.isNotEmpty) Text('${e['address']}'),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final markers = <Marker>[];
    for (final e in _data) {
      final p = _pt(e);
      if (p == null) continue;
      markers.add(Marker(
        point: p,
        width: 44,
        height: 44,
        alignment: Alignment.topCenter,
        child: GestureDetector(onTap: () => _show(e), child: const Icon(Icons.location_on, size: 44, color: Colors.orange)),
      ));
    }
    return Column(children: [
      if (_err.isNotEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(_err)),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: Stack(children: [
              FlutterMap(
                options: MapOptions(
                  initialCenter: markers.isNotEmpty ? markers.first.point : const LatLng(23.0225, 72.5714),
                  initialZoom: 11,
                  maxZoom: 19,
                ),
                children: [...baseLayers(_kind), MarkerLayer(markers: markers)],
              ),
              Positioned(
                  left: 10,
                  bottom: 10,
                  child: MapKindSwitch(
                      value: _kind,
                      onChanged: (k) {
                        setState(() => _kind = k);
                        MapPrefs.save(k);
                      })),
              if (_loading) const Positioned(top: 8, right: 8, child: CircularProgressIndicator()),
            ]),
          ),
        ),
      ),
    ]);
  }
}
