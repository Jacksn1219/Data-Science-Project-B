import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/taxi_data.dart';

class ZoneMap extends StatefulWidget {
  const ZoneMap({
    super.key,
    required this.zones,
    required this.stats,
    required this.borough,
    required this.selectedZoneId,
    required this.showPickups,
    required this.onZoneSelected,
  });

  final List<TaxiZone> zones;
  final Map<int, ZoneTripStats> stats;
  final String? borough;
  final int? selectedZoneId;
  final bool showPickups;
  final ValueChanged<int> onZoneSelected;

  @override
  State<ZoneMap> createState() => _ZoneMapState();
}

class _ZoneMapState extends State<ZoneMap> {
  final _mapController = MapController();
  final LayerHitNotifier<int> _hitNotifier = ValueNotifier(null);

  List<Polygon<int>> get _polygons {
    final maximum = widget.zones.fold<int>(
      0,
      (value, zone) =>
          math.max(value, _countFor(widget.stats[zone.id])).toInt(),
    );

    return [
      for (final zone in widget.zones)
        for (final rings in zone.polygons)
          if (rings.isNotEmpty && rings.first.length >= 3)
            Polygon<int>(
              points: _toLatLng(rings.first),
              holePointsList: [
                for (final ring in rings.skip(1))
                  if (ring.length >= 3) _toLatLng(ring),
              ],
              color: _fillColor(zone, maximum),
              borderColor: zone.id == widget.selectedZoneId
                  ? const Color(0xFFFF9E3D)
                  : const Color(0xFF415B63).withValues(alpha: 0.72),
              borderStrokeWidth: zone.id == widget.selectedZoneId ? 2.4 : 0.8,
              hitValue: zone.id,
            ),
    ];
  }

  @override
  void dispose() {
    _mapController.dispose();
    _hitNotifier.dispose();
    super.dispose();
  }

  Color _fillColor(TaxiZone zone, int maximum) {
    if (widget.borough != null && widget.borough != zone.borough) {
      return const Color(0xFF83939A).withValues(alpha: 0.18);
    }
    if (zone.id == widget.selectedZoneId) {
      return const Color(0xFFFF9E3D).withValues(alpha: 0.62);
    }
    final count = _countFor(widget.stats[zone.id]);
    if (count == 0) return const Color(0xFFE7ECEF).withValues(alpha: 0.58);
    final intensity = math.log(count + 1) / math.max(math.log(maximum + 1), 1);
    return Color.lerp(
          const Color(0xFFB7DED6),
          const Color(0xFF087F73),
          intensity,
        )?.withValues(alpha: 0.66) ??
        const Color(0xFFB7DED6);
  }

  int _countFor(ZoneTripStats? stats) =>
      widget.showPickups ? stats?.pickups ?? 0 : stats?.dropoffs ?? 0;

  List<LatLng> _toLatLng(List<Offset> ring) => [
    for (final point in ring) LatLng(point.dy, point.dx),
  ];

  void _selectTappedZone() {
    final hitValues = _hitNotifier.value?.hitValues;
    if (hitValues == null || hitValues.isEmpty) return;
    widget.onZoneSelected(hitValues.first);
  }

  Future<void> _openOsmCopyright() async {
    final opened = await launchUrl(
      Uri.parse('https://www.openstreetmap.org/copyright'),
    );
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the OpenStreetMap page.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return FlutterMap(
      mapController: _mapController,
      options: const MapOptions(
        initialCenter: LatLng(40.7128, -74.0060),
        initialZoom: 9.5,
        minZoom: 8,
        maxZoom: 18,
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.jacksn1219.taxi_data_viewer',
        ),
        GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: _selectTappedZone,
          child: PolygonLayer<int>(
            polygons: _polygons,
            hitNotifier: _hitNotifier,
            simplificationTolerance: 0,
          ),
        ),
        RichAttributionWidget(
          alignment: AttributionAlignment.bottomRight,
          attributions: [
            TextSourceAttribution(
              'OpenStreetMap contributors',
              prependCopyright: false,
              onTap: _openOsmCopyright,
            ),
          ],
        ),
        Align(
          alignment: Alignment.topRight,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _MapControl(
                  icon: Icons.add,
                  tooltip: 'Zoom in',
                  onPressed: () {
                    final camera = _mapController.camera;
                    _mapController.move(camera.center, camera.zoom + 1);
                  },
                ),
                const SizedBox(height: 4),
                _MapControl(
                  icon: Icons.remove,
                  tooltip: 'Zoom out',
                  onPressed: () {
                    final camera = _mapController.camera;
                    _mapController.move(camera.center, camera.zoom - 1);
                  },
                ),
                const SizedBox(height: 4),
                _MapControl(
                  icon: Icons.my_location,
                  tooltip: 'Recenter on New York City',
                  onPressed: () =>
                      _mapController.move(const LatLng(40.7128, -74.0060), 9.5),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MapControl extends StatelessWidget {
  const _MapControl({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 2,
      borderRadius: BorderRadius.circular(8),
      child: IconButton(
        onPressed: onPressed,
        tooltip: tooltip,
        visualDensity: VisualDensity.compact,
        icon: Icon(icon, size: 19),
      ),
    );
  }
}
