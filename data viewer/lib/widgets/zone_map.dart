import 'dart:math' as math;
import 'package:flutter/material.dart';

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
  final _paintKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final painter = _ZoneMapPainter(
      zones: widget.zones,
      stats: widget.stats,
      borough: widget.borough,
      selectedZoneId: widget.selectedZoneId,
      showPickups: widget.showPickups,
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (details) {
        final renderBox =
            _paintKey.currentContext?.findRenderObject() as RenderBox?;
        if (renderBox == null) return;
        final zoneId = painter.zoneAt(details.localPosition, renderBox.size);
        if (zoneId != null) widget.onZoneSelected(zoneId);
      },
      child: CustomPaint(
        key: _paintKey,
        painter: painter,
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _ZoneMapPainter extends CustomPainter {
  _ZoneMapPainter({
    required this.zones,
    required this.stats,
    required this.borough,
    required this.selectedZoneId,
    required this.showPickups,
  });

  final List<TaxiZone> zones;
  final Map<int, ZoneTripStats> stats;
  final String? borough;
  final int? selectedZoneId;
  final bool showPickups;
  final Map<int, Path> _paths = {};

  static const _padding = 18.0;
  static const _noData = Color(0xFFE7ECEF);
  static const _low = Color(0xFFD8EEE9);
  static const _high = Color(0xFF087F73);
  static const _outline = Color(0xFFA8B5BA);
  static const _selected = Color(0xFFDC8B2C);

  @override
  void paint(Canvas canvas, Size size) {
    _paths.clear();
    if (zones.isEmpty) return;

    final coordinates = [
      for (final zone in zones)
        for (final polygon in zone.polygons)
          for (final ring in polygon)
            for (final point in ring) _project(point),
    ];
    if (coordinates.isEmpty) return;

    var minX = coordinates.first.dx;
    var maxX = minX;
    var minY = coordinates.first.dy;
    var maxY = minY;
    for (final point in coordinates.skip(1)) {
      minX = math.min(minX, point.dx);
      maxX = math.max(maxX, point.dx);
      minY = math.min(minY, point.dy);
      maxY = math.max(maxY, point.dy);
    }

    final width = math.max(maxX - minX, 0.000001);
    final height = math.max(maxY - minY, 0.000001);
    final scale = math.min(
      (size.width - _padding * 2) / width,
      (size.height - _padding * 2) / height,
    );
    final drawWidth = width * scale;
    final drawHeight = height * scale;
    final left = (size.width - drawWidth) / 2;
    final top = (size.height - drawHeight) / 2;

    Offset toCanvas(Offset point) => Offset(
      left + (_project(point).dx - minX) * scale,
      top + (maxY - _project(point).dy) * scale,
    );

    final maximum = zones.fold<int>(
      0,
      (value, zone) =>
          math.max(value, _countFor(stats[zone.id], showPickups)).toInt(),
    );

    for (final zone in zones) {
      final path = Path()..fillType = PathFillType.evenOdd;
      for (final polygon in zone.polygons) {
        for (final ring in polygon) {
          if (ring.isEmpty) continue;
          path.moveTo(toCanvas(ring.first).dx, toCanvas(ring.first).dy);
          for (final point in ring.skip(1)) {
            final canvasPoint = toCanvas(point);
            path.lineTo(canvasPoint.dx, canvasPoint.dy);
          }
          path.close();
        }
      }
      _paths[zone.id] = path;

      final active = borough == null || zone.borough == borough;
      final count = _countFor(stats[zone.id], showPickups);
      final fill = !active
          ? const Color(0xFFF2F4F5)
          : count == 0
          ? _noData
          : Color.lerp(
                  _low,
                  _high,
                  math.log(count + 1) / math.max(math.log(maximum + 1), 1),
                ) ??
                _low;
      canvas.drawPath(path, Paint()..color = fill);
      canvas.drawPath(
        path,
        Paint()
          ..color = zone.id == selectedZoneId ? _selected : _outline
          ..style = PaintingStyle.stroke
          ..strokeWidth = zone.id == selectedZoneId ? 2 : 0.65,
      );
    }
  }

  int? zoneAt(Offset position, Size size) {
    if (_paths.isEmpty || size.isEmpty) return null;
    for (final zone in zones.reversed) {
      if (_paths[zone.id]?.contains(position) ?? false) return zone.id;
    }
    return null;
  }

  @override
  bool shouldRepaint(covariant _ZoneMapPainter oldDelegate) =>
      oldDelegate.zones != zones ||
      oldDelegate.stats != stats ||
      oldDelegate.borough != borough ||
      oldDelegate.selectedZoneId != selectedZoneId ||
      oldDelegate.showPickups != showPickups;
}

int _countFor(ZoneTripStats? stats, bool pickups) =>
    pickups ? stats?.pickups ?? 0 : stats?.dropoffs ?? 0;

Offset _project(Offset point) =>
    Offset(point.dx * math.cos(40.7 * math.pi / 180), point.dy);
