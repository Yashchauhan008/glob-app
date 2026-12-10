import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../api.dart';
import '../theme.dart';
import 'common.dart';

// ---------------------------------------------------------------- map layers

enum MapKind { street, satellite, hybrid }

const _kUa = 'GlobApp/1.0 (pro.yashchauhan.glob_app)';
const _esri = 'https://server.arcgisonline.com/ArcGIS/rest/services';

/// The tile layers for a map type: street map, satellite photos, or satellite with names and borders on top.
List<Widget> baseLayers(MapKind k) => [
      if (k == MapKind.street)
        TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'pro.yashchauhan.glob_app'),
      if (k != MapKind.street)
        TileLayer(urlTemplate: '$_esri/World_Imagery/MapServer/tile/{z}/{y}/{x}', userAgentPackageName: 'pro.yashchauhan.glob_app', maxNativeZoom: 19),
      if (k == MapKind.hybrid)
        TileLayer(urlTemplate: '$_esri/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}', userAgentPackageName: 'pro.yashchauhan.glob_app', maxNativeZoom: 19),
    ];

String attributionFor(MapKind k) => k == MapKind.street ? '© OpenStreetMap contributors' : 'Imagery © Esri, Maxar, Earthstar Geographics';

/// Remembers the last map type between visits.
class MapPrefs {
  static Future<MapKind> load() async {
    final p = await SharedPreferences.getInstance();
    final v = p.getString('map_kind');
    return MapKind.values.firstWhere((e) => e.name == v, orElse: () => MapKind.street);
  }

  static Future<void> save(MapKind k) async => (await SharedPreferences.getInstance()).setString('map_kind', k.name);
}

/// Map / Satellite / Hybrid switch, like Google Maps.
class MapKindSwitch extends StatelessWidget {
  final MapKind value;
  final ValueChanged<MapKind> onChanged;
  const MapKindSwitch({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    Widget seg(MapKind k, String label) {
      final on = value == k;
      return GestureDetector(
        onTap: () => onChanged(k),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          color: on ? const Color(0xFF1A73E8) : Colors.transparent,
          child: Text(label,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: on ? Colors.white : context.ink)),
        ),
      );
    }

    return Material(
      elevation: 3,
      color: context.cardBg,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        seg(MapKind.street, 'Map'),
        seg(MapKind.satellite, 'Satellite'),
        seg(MapKind.hybrid, 'Hybrid'),
      ]),
    );
  }
}

// ---------------------------------------------------------------- places (OpenStreetMap data, no API key)

/// What we know about a place someone picked: enough to save a proper pin.
class PlaceInfo {
  final double lat, lng;
  String name, address, phone, website, hours, category;
  PlaceInfo(this.lat, this.lng, {this.name = '', this.address = '', this.phone = '', this.website = '', this.hours = '', this.category = ''});
}

String _pretty(String v) {
  final w = v.replaceAll('_', ' ').trim();
  return w.isEmpty ? '' : w[0].toUpperCase() + w.substring(1);
}

String _categoryOf(Map tags) {
  for (final k in ['amenity', 'shop', 'tourism', 'leisure', 'office', 'craft', 'healthcare', 'historic']) {
    final v = tags[k];
    if (v != null && '$v' != 'yes') return _pretty('$v');
  }
  return '';
}

String _addressFromTags(Map t) {
  final street = [t['addr:housenumber'], t['addr:street']].where((e) => e != null && '$e'.isNotEmpty).join(' ');
  final parts = [street, t['addr:suburb'], t['addr:city'] ?? t['addr:town'] ?? t['addr:village'], t['addr:postcode']]
      .where((e) => e != null && '$e'.isNotEmpty)
      .map((e) => '$e')
      .toList();
  return parts.join(', ');
}

PlaceInfo _fromTags(double lat, double lng, Map tags) => PlaceInfo(
      lat,
      lng,
      name: '${tags['name'] ?? ''}',
      address: _addressFromTags(tags),
      phone: '${tags['phone'] ?? tags['contact:phone'] ?? tags['contact:mobile'] ?? ''}',
      website: '${tags['website'] ?? tags['contact:website'] ?? ''}',
      hours: '${tags['opening_hours'] ?? ''}',
      category: _categoryOf(tags),
    );

class Geo {
  static Future<dynamic> _json(Uri u, {String? post}) async {
    final h = {'User-Agent': _kUa, 'Accept': 'application/json'};
    final r = post == null
        ? await http.get(u, headers: h).timeout(const Duration(seconds: 12))
        : await http.post(u, headers: {...h, 'Content-Type': 'application/x-www-form-urlencoded'}, body: post).timeout(const Duration(seconds: 12));
    if (r.statusCode >= 400) throw ApiError('The map lookup is busy. Try again in a moment.', r.statusCode);
    return jsonDecode(utf8.decode(r.bodyBytes));
  }

  /// The place at a spot: its street address, and its name and contact details if it is a shop, cafe and so on.
  static Future<PlaceInfo> reverse(double lat, double lng) async {
    try {
      final d = await _json(Uri.https('nominatim.openstreetmap.org', '/reverse', {
        'format': 'jsonv2', 'lat': '$lat', 'lon': '$lng', 'zoom': '18', 'addressdetails': '1', 'extratags': '1', 'namedetails': '1',
      }));
      if (d is! Map) return PlaceInfo(lat, lng);
      final tags = {...(d['extratags'] is Map ? d['extratags'] as Map : {}), if (d['name'] != null) 'name': d['name']};
      final p = _fromTags(lat, lng, tags);
      p.address = '${d['display_name'] ?? ''}';
      if (p.category.isEmpty && '${d['category']}' != 'highway' && '${d['category']}' != 'place' && '${d['type']}' != 'yes') {
        p.category = _pretty('${d['type'] ?? ''}');
      }
      return p;
    } catch (_) {
      return PlaceInfo(lat, lng);
    }
  }

  /// Named shops, cafes, offices and landmarks within a few metres of a tap, nearest first.
  static Future<List<PlaceInfo>> nearby(double lat, double lng, {int radius = 35}) async {
    const keys = 'amenity|shop|tourism|leisure|office|craft|healthcare|historic';
    final q = '[out:json][timeout:8];(node(around:$radius,$lat,$lng)[name][~"^($keys)\$"~"."];'
        'way(around:$radius,$lat,$lng)[name][~"^($keys)\$"~"."];);out center tags 12;';
    try {
      final d = await _json(Uri.https('overpass-api.de', '/api/interpreter'), post: 'data=${Uri.encodeQueryComponent(q)}');
      final out = <PlaceInfo>[];
      for (final e in (d is Map ? d['elements'] as List? : null) ?? const []) {
        if (e is! Map || e['tags'] is! Map) continue;
        final c = e['center'] is Map ? e['center'] as Map : e;
        final la = (c['lat'] as num?)?.toDouble(), lo = (c['lon'] as num?)?.toDouble();
        if (la == null || lo == null) continue;
        out.add(_fromTags(la, lo, e['tags'] as Map));
      }
      const dist = Distance();
      final here = LatLng(lat, lng);
      out.sort((a, b) => dist(here, LatLng(a.lat, a.lng)).compareTo(dist(here, LatLng(b.lat, b.lng))));
      return out.take(6).toList();
    } catch (_) {
      return [];
    }
  }

  /// Search by name or address ("Starbucks Navrangpura", "Law Garden").
  static Future<List<PlaceInfo>> search(String q, {LatLng? near}) async {
    final params = {
      'format': 'jsonv2', 'q': q, 'limit': '8', 'addressdetails': '1', 'extratags': '1', 'namedetails': '1',
      if (near != null) 'viewbox': '${near.longitude - 1},${near.latitude + 1},${near.longitude + 1},${near.latitude - 1}',
    };
    final d = await _json(Uri.https('nominatim.openstreetmap.org', '/search', params));
    final out = <PlaceInfo>[];
    for (final e in d is List ? d : const []) {
      if (e is! Map) continue;
      final la = double.tryParse('${e['lat']}'), lo = double.tryParse('${e['lon']}');
      if (la == null || lo == null) continue;
      final tags = {...(e['extratags'] is Map ? e['extratags'] as Map : {}), 'name': e['name'] ?? ''};
      final p = _fromTags(la, lo, tags);
      p.address = '${e['display_name'] ?? ''}';
      if (p.category.isEmpty && '${e['category']}' != 'highway' && '${e['category']}' != 'boundary' && '${e['category']}' != 'place') {
        p.category = _pretty('${e['type'] ?? ''}');
      }
      out.add(p);
    }
    return out;
  }
}

// ---------------------------------------------------------------- the map of saved places

/// Saved places on a map. `base` is the pins API: '/personal/pins' (only you) or '/pins' (the workspace).
///
/// Tap a shop, cafe or landmark to pin it with its details filled in; long-press anywhere to pin that exact spot
/// with its street address; or search by name. Nobody types coordinates.
class PlacesMap extends StatefulWidget {
  final String base;
  final VoidCallback? onChanged;
  const PlacesMap({super.key, required this.base, this.onChanged});
  @override
  State<PlacesMap> createState() => _PlacesMapState();
}

class _PlacesMapState extends State<PlacesMap> {
  final _map = MapController();
  final _q = TextEditingController();
  MapKind _kind = MapKind.street;
  bool _loading = true, _busy = false, _searching = false;
  String _err = '';
  List<Map<String, dynamic>> _pins = [];
  List<String> _tags = ['visited', 'next meet point', 'good place'];
  List<PlaceInfo> _results = [];
  LatLng? _draft;
  bool _fitted = false;

  @override
  void initState() {
    super.initState();
    MapPrefs.load().then((k) {
      if (mounted) setState(() => _kind = k);
    });
    _load();
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _err = '';
    });
    try {
      _pins = items(await Api.get(widget.base)).where((e) => e['latitude'] != null && e['longitude'] != null).toList();
      final t = await Api.get('${widget.base}/tags');
      if (t is Map && t['items'] is List) _tags = (t['items'] as List).map((e) => '$e').toList();
    } catch (e) {
      _err = '$e';
    }
    if (!mounted) return;
    setState(() => _loading = false);
    if (!_fitted && _pins.isNotEmpty) {
      _fitted = true;
      final pts = _pins.map(_pt).whereType<LatLng>().toList();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || pts.isEmpty) return;
        try {
          if (pts.length == 1) {
            _map.move(pts.first, 14);
          } else {
            _map.fitCamera(CameraFit.coordinates(coordinates: pts, padding: const EdgeInsets.all(60), maxZoom: 16));
          }
        } catch (_) {}
      });
    }
  }

  LatLng? _pt(Map<String, dynamic> e) {
    final la = double.tryParse('${e['latitude']}');
    final lo = double.tryParse('${e['longitude']}');
    return (la == null || lo == null) ? null : LatLng(la, lo);
  }

  void _setKind(MapKind k) {
    setState(() => _kind = k);
    MapPrefs.save(k);
  }

  // ---- picking

  /// Tap: the shops, cafes and landmarks right there, plus "this exact spot".
  Future<void> _tap(LatLng p) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _draft = p;
      _results = [];
    });
    final found = await Geo.nearby(p.latitude, p.longitude);
    if (!mounted) return;
    setState(() => _busy = false);
    if (found.length == 1) return _pinSheet(found.first);
    if (found.isEmpty) return _spot(p);
    await showModalBottomSheet(
      context: context,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(12), children: [
          const Padding(padding: EdgeInsets.fromLTRB(8, 4, 8, 8), child: Text('Which place?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
          for (final f in found)
            ListTile(
              tileColor: Colors.transparent,
              leading: const Icon(Icons.storefront_outlined),
              title: Text(f.name),
              subtitle: Text([f.category, f.address].where((e) => e.isNotEmpty).join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () {
                Navigator.pop(c);
                _pinSheet(f);
              },
            ),
          ListTile(
            tileColor: Colors.transparent,
            leading: const Icon(Icons.place_outlined),
            title: const Text('Just this spot'),
            onTap: () {
              Navigator.pop(c);
              _spot(p);
            },
          ),
        ]),
      ),
    );
    if (mounted && _draft == p) setState(() => _draft = null);
  }

  /// Long-press: that exact spot, with whatever the map knows is there.
  Future<void> _spot(LatLng p) async {
    setState(() {
      _busy = true;
      _draft = p;
    });
    final info = await Geo.reverse(p.latitude, p.longitude);
    if (!mounted) return;
    setState(() => _busy = false);
    await _pinSheet(info);
  }

  Future<void> _runSearch() async {
    final q = _q.text.trim();
    if (q.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() => _searching = true);
    try {
      final r = await Geo.search(q, near: _map.camera.center);
      if (!mounted) return;
      setState(() => _results = r);
      if (r.isEmpty) toast(context, 'Nothing found for “$q”.');
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
    if (mounted) setState(() => _searching = false);
  }

  void _chooseResult(PlaceInfo r) {
    final p = LatLng(r.lat, r.lng);
    setState(() {
      _results = [];
      _draft = p;
    });
    _map.move(p, 17);
    _pinSheet(r);
  }

  // ---- the pin sheet (new or existing)

  Future<void> _pinSheet(PlaceInfo info, {Map<String, dynamic>? pin}) async {
    final title = TextEditingController(text: pin != null ? '${pin['title']}' : info.name);
    final tag = TextEditingController(text: pin != null ? '${pin['tag']}' : (_tags.isNotEmpty ? _tags.first : 'visited'));
    final phone = TextEditingController(text: pin != null ? '${pin['phone'] ?? ''}' : info.phone);
    final website = TextEditingController(text: pin != null ? '${pin['website'] ?? ''}' : info.website);
    final hours = TextEditingController(text: pin != null ? '${pin['opening_hours'] ?? ''}' : info.hours);
    final category = TextEditingController(text: pin != null ? '${pin['category'] ?? ''}' : info.category);
    final note = TextEditingController(text: pin != null ? '${pin['note'] ?? ''}' : '');
    final address = TextEditingController(text: pin != null ? '${pin['address'] ?? ''}' : info.address);
    var more = website.text.isNotEmpty || hours.text.isNotEmpty;

    final res = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(c).viewInsets.bottom),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(pin == null ? 'Pin this place' : 'Edit pin', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              TextField(controller: title, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Name of the place')),
              const SizedBox(height: 8),
              TextField(controller: address, minLines: 1, maxLines: 3, decoration: const InputDecoration(labelText: 'Address', prefixIcon: Icon(Icons.place_outlined))),
              const SizedBox(height: 8),
              TextField(controller: tag, decoration: const InputDecoration(labelText: 'Tag (pick one, or type your own)')),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 0, children: [
                for (final t in _tags) ActionChip(label: Text(t), onPressed: () => set(() => tag.text = t)),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                    child: TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone', prefixIcon: Icon(Icons.call_outlined)))),
                const SizedBox(width: 8),
                Expanded(child: TextField(controller: category, decoration: const InputDecoration(labelText: 'Type, e.g. Cafe'))),
              ]),
              const SizedBox(height: 8),
              if (!more)
                TextButton.icon(onPressed: () => set(() => more = true), icon: const Icon(Icons.public), label: const Text('Add website and opening hours'))
              else ...[
                TextField(controller: website, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'Website', prefixIcon: Icon(Icons.public))),
                const SizedBox(height: 8),
                TextField(controller: hours, minLines: 1, maxLines: 3, decoration: const InputDecoration(labelText: 'Opening hours', prefixIcon: Icon(Icons.schedule))),
              ],
              const SizedBox(height: 8),
              TextField(controller: note, minLines: 1, maxLines: 4, decoration: const InputDecoration(labelText: 'Note (optional)')),
              const SizedBox(height: 14),
              Row(children: [
                if (pin != null) ...[
                  TextButton.icon(onPressed: () => Navigator.pop(c, 'delete'), icon: const Icon(Icons.delete_outline), label: const Text('Delete')),
                ],
                TextButton.icon(
                    onPressed: () => Navigator.pop(c, 'open'), icon: const Icon(Icons.directions_outlined), label: const Text('Open in Maps')),
                const Spacer(),
                FilledButton(onPressed: () => Navigator.pop(c, 'save'), child: Text(pin == null ? 'Save pin' : 'Save')),
              ]),
            ]),
          ),
        ),
      ),
    );

    if (!mounted) return;
    if (mounted) setState(() => _draft = null);
    if (res == null) return;
    if (res == 'open') {
      launchUrl(Uri.parse('https://www.google.com/maps/search/?api=1&query=${info.lat},${info.lng}'), mode: LaunchMode.externalApplication);
      return;
    }
    try {
      if (res == 'delete') {
        if (!await confirmDelete(context, '“${pin!['title']}”')) return;
        await Api.del('${widget.base}/${pin['id']}');
      } else {
        if (title.text.trim().isEmpty) return toast(context, 'Give the place a name');
        final body = {
          'title': title.text.trim(),
          'tag': tag.text.trim().isEmpty ? 'saved' : tag.text.trim(),
          'note': note.text.trim(),
          'address': address.text.trim(),
          'phone': phone.text.trim(),
          'website': website.text.trim(),
          'opening_hours': hours.text.trim(),
          'category': category.text.trim(),
          'latitude': info.lat,
          'longitude': info.lng,
        };
        if (pin == null) {
          await Api.post(widget.base, body);
        } else {
          await Api.patch('${widget.base}/${pin['id']}', body);
        }
      }
      await _load();
      widget.onChanged?.call();
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  void _openPin(Map<String, dynamic> e) {
    final p = _pt(e)!;
    _pinSheet(PlaceInfo(p.latitude, p.longitude, address: '${e['address'] ?? ''}'), pin: e);
  }

  // ---- build

  @override
  Widget build(BuildContext context) {
    final markers = <Marker>[];
    for (final e in _pins) {
      final p = _pt(e);
      if (p == null) continue;
      markers.add(Marker(
        point: p,
        width: 44,
        height: 44,
        alignment: Alignment.topCenter,
        child: GestureDetector(onTap: () => _openPin(e), child: const Icon(Icons.location_on, size: 44, color: Color(0xFFE5483B))),
      ));
    }
    if (_draft != null) {
      markers.add(Marker(
        point: _draft!,
        width: 44,
        height: 44,
        alignment: Alignment.topCenter,
        child: const Icon(Icons.location_on, size: 44, color: Color(0xFF1A73E8)),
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
                mapController: _map,
                options: MapOptions(
                  initialCenter: const LatLng(23.0225, 72.5714),
                  initialZoom: 11,
                  maxZoom: 19,
                  onTap: (tp, p) => _tap(p),
                  onLongPress: (tp, p) => _spot(p),
                ),
                children: [
                  ...baseLayers(_kind),
                  MarkerLayer(markers: markers),
                ],
              ),
              // search + results
              Positioned(
                top: 10,
                left: 10,
                right: 10,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Material(
                    elevation: 3,
                    color: context.cardBg,
                    borderRadius: BorderRadius.circular(26),
                    child: TextField(
                      controller: _q,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _runSearch(),
                      decoration: InputDecoration(
                        hintText: 'Search a place, shop or address',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: _searching
                            ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
                            : (_q.text.isNotEmpty || _results.isNotEmpty)
                                ? IconButton(
                                    icon: const Icon(Icons.close),
                                    onPressed: () => setState(() {
                                      _q.clear();
                                      _results = [];
                                    }))
                                : null,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                      ),
                    ),
                  ),
                  if (_results.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(top: 6),
                      constraints: const BoxConstraints(maxHeight: 280),
                      decoration: BoxDecoration(color: context.cardBg, borderRadius: BorderRadius.circular(20), boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 10)]),
                      child: ListView(shrinkWrap: true, padding: EdgeInsets.zero, children: [
                        for (final r in _results)
                          ListTile(
                            tileColor: Colors.transparent,
                            dense: true,
                            leading: const Icon(Icons.place_outlined),
                            title: Text(r.name.isNotEmpty ? r.name : r.address.split(',').first, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(r.address, maxLines: 2, overflow: TextOverflow.ellipsis),
                            onTap: () => _chooseResult(r),
                          ),
                      ]),
                    ),
                ]),
              ),
              Positioned(left: 10, bottom: 10, child: MapKindSwitch(value: _kind, onChanged: _setKind)),
              Positioned(
                right: 8,
                bottom: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  color: const Color(0xAAFFFFFF),
                  child: Text(attributionFor(_kind), style: const TextStyle(fontSize: 9, color: Colors.black87)),
                ),
              ),
              if (_loading || _busy)
                const Positioned(top: 70, right: 14, child: SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3))),
              if (_pins.isEmpty && !_loading)
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: 64,
                  child: Card(
                      child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Text('Tap a shop or landmark to pin it, or long-press anywhere on the map.',
                              textAlign: TextAlign.center, style: TextStyle(color: context.muted)))),
                ),
            ]),
          ),
        ),
      ),
    ]);
  }
}
