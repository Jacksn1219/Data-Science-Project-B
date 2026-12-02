import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:csv/csv.dart';

class TaxiZone {
  const TaxiZone({
    required this.id,
    required this.name,
    required this.borough,
    required this.polygons,
  });

  final int id;
  final String name;
  final String borough;
  final List<List<List<Offset>>> polygons;
}

class ZoneTripStats {
  const ZoneTripStats({
    required this.pickups,
    required this.dropoffs,
    required this.fareTotal,
  });

  final int pickups;
  final int dropoffs;
  final double fareTotal;

  double get averageFare => pickups == 0 ? 0 : fareTotal / pickups;
}

class TaxiDataset {
  const TaxiDataset({
    required this.tripCount,
    required this.zoneStats,
    required this.headers,
    required this.sampleRows,
    required this.pickupRowsByZone,
    required this.dropoffRowsByZone,
  });

  final int tripCount;
  final Map<int, ZoneTripStats> zoneStats;
  final List<String> headers;
  final List<TaxiTripRow> sampleRows;
  final Map<int, List<TaxiTripRow>> pickupRowsByZone;
  final Map<int, List<TaxiTripRow>> dropoffRowsByZone;

  int get totalPickups =>
      zoneStats.values.fold(0, (total, stats) => total + stats.pickups);

  double get averageFare {
    final pickupCount = totalPickups;
    if (pickupCount == 0) return 0;
    final fares = zoneStats.values.fold(
      0.0,
      (total, stats) => total + stats.fareTotal,
    );
    return fares / pickupCount;
  }
}

class TaxiTripRow {
  const TaxiTripRow({
    required this.sequence,
    required this.year,
    required this.values,
    required this.columnIndices,
  });

  final int sequence;
  final int year;
  final List<String> values;
  final Map<String, int> columnIndices;

  String valueFor(String column) {
    final index = columnIndices[column];
    return index == null || index >= values.length ? '' : values[index];
  }
}

class TaxiDataLoader {
  static const sampleLimitPerZonePerYear = 25;
  static const sampleLimitOverall = 200;

  static List<TaxiZone> decodeTopology(Map<String, dynamic> topology) {
    final transform = topology['transform'] as Map<String, dynamic>;
    final scale = (transform['scale'] as List).cast<num>();
    final translate = (transform['translate'] as List).cast<num>();
    final arcs = (topology['arcs'] as List)
        .map((arc) => _decodeArc(arc as List, scale, translate))
        .toList(growable: false);
    final objects = topology['objects'] as Map<String, dynamic>;
    final collection = objects.values.first as Map<String, dynamic>;
    final geometries = collection['geometries'] as List;

    return geometries
        .map((rawGeometry) {
          final geometry = rawGeometry as Map<String, dynamic>;
          final properties = geometry['properties'] as Map<String, dynamic>;
          final geometryArcs = geometry['arcs'] as List;
          final polygons = <List<List<Offset>>>[];

          if (geometry['type'] == 'Polygon') {
            polygons.add(_decodePolygon(geometryArcs, arcs));
          } else if (geometry['type'] == 'MultiPolygon') {
            polygons.addAll(
              geometryArcs.map(
                (polygon) => _decodePolygon(polygon as List, arcs),
              ),
            );
          }

          return TaxiZone(
            id: (properties['location_i'] as num).toInt(),
            name: properties['zone'] as String,
            borough: properties['borough'] as String,
            polygons: polygons,
          );
        })
        .toList(growable: false);
  }

  static Future<List<TaxiZone>> loadZones(File file) async {
    final contents = await file.readAsString();
    final topology = jsonDecode(contents) as Map<String, dynamic>;
    return decodeTopology(topology);
  }

  static Future<TaxiDataset> loadTrips(
    List<File> files, {
    required void Function(String fileName, int rows) onProgress,
  }) async {
    final mutableStats = <int, _MutableZoneStats>{};
    final headers = <String>{};
    final sampleRows = <TaxiTripRow>[];
    var tripCount = 0;
    var sequence = 0;

    for (final file in files) {
      var columnIndices = <String, int>{};
      var fileHeaders = <String>[];
      var fileRows = 0;
      final year =
          int.tryParse(
            RegExp(r'\d{4}').firstMatch(file.uri.pathSegments.last)?.group(0) ??
                '',
          ) ??
          0;
      await for (final row
          in file.openRead().transform(utf8.decoder).transform(csv.decoder)) {
        if (row.isEmpty) continue;

        if (columnIndices.isEmpty) {
          fileHeaders = row
              .map(
                (column) => column.toString().replaceFirst('\uFEFF', '').trim(),
              )
              .toList(growable: false);
          columnIndices = {
            for (var index = 0; index < fileHeaders.length; index++)
              fileHeaders[index]: index,
          };
          headers.addAll(fileHeaders);
          if (!columnIndices.containsKey('PULocationID') ||
              !columnIndices.containsKey('DOLocationID')) {
            throw FormatException(
              '${file.path} is missing PULocationID or DOLocationID.',
            );
          }
          continue;
        }

        tripCount++;
        fileRows++;
        final pickupId = _readInt(row, columnIndices['PULocationID']!);
        final dropoffId = _readInt(row, columnIndices['DOLocationID']!);
        final fareIndex = columnIndices['fare_amount'];
        final fare = fareIndex == null ? 0.0 : _readDouble(row, fareIndex);
        final tripRow = TaxiTripRow(
          sequence: sequence++,
          year: year,
          values: row.map((value) => value.toString()).toList(growable: false),
          columnIndices: columnIndices,
        );
        if (sampleRows.length < sampleLimitOverall) sampleRows.add(tripRow);

        if (pickupId != null) {
          final stats = mutableStats.putIfAbsent(
            pickupId,
            _MutableZoneStats.new,
          );
          stats.pickups++;
          stats.fareTotal += fare;
          stats.addPickupSample(year, tripRow);
        }
        if (dropoffId != null) {
          final stats = mutableStats.putIfAbsent(
            dropoffId,
            _MutableZoneStats.new,
          );
          stats.dropoffs++;
          stats.addDropoffSample(year, tripRow);
        }

        if (fileRows % 100000 == 0) {
          onProgress(file.uri.pathSegments.last, fileRows);
        }
      }
      onProgress(file.uri.pathSegments.last, fileRows);
    }

    return TaxiDataset(
      tripCount: tripCount,
      zoneStats: {
        for (final entry in mutableStats.entries)
          entry.key: ZoneTripStats(
            pickups: entry.value.pickups,
            dropoffs: entry.value.dropoffs,
            fareTotal: entry.value.fareTotal,
          ),
      },
      headers: headers.toList(growable: false),
      sampleRows: sampleRows,
      pickupRowsByZone: {
        for (final entry in mutableStats.entries)
          entry.key: entry.value.pickupRows,
      },
      dropoffRowsByZone: {
        for (final entry in mutableStats.entries)
          entry.key: entry.value.dropoffRows,
      },
    );
  }

  static List<Offset> _decodeArc(
    List arc,
    List<num> scale,
    List<num> translate,
  ) {
    var x = 0;
    var y = 0;
    return arc
        .map((point) {
          final delta = point as List;
          x += (delta[0] as num).toInt();
          y += (delta[1] as num).toInt();
          return Offset(
            x * scale[0].toDouble() + translate[0].toDouble(),
            y * scale[1].toDouble() + translate[1].toDouble(),
          );
        })
        .toList(growable: false);
  }

  static List<List<Offset>> _decodePolygon(
    List rings,
    List<List<Offset>> arcs,
  ) {
    return rings
        .map((ring) {
          final points = <Offset>[];
          for (final arcReference in ring as List) {
            final reference = (arcReference as num).toInt();
            final arc = reference < 0
                ? arcs[~reference].reversed
                : arcs[reference];
            points.addAll(points.isEmpty ? arc : arc.skip(1));
          }
          return points;
        })
        .toList(growable: false);
  }

  static int? _readInt(List<dynamic> row, int index) {
    if (index >= row.length) return null;
    return int.tryParse(row[index].toString().trim());
  }

  static double _readDouble(List<dynamic> row, int index) {
    if (index >= row.length) return 0;
    return double.tryParse(row[index].toString().trim()) ?? 0;
  }
}

class _MutableZoneStats {
  int pickups = 0;
  int dropoffs = 0;
  double fareTotal = 0;
  final _pickupRows = <int, List<TaxiTripRow>>{};
  final _dropoffRows = <int, List<TaxiTripRow>>{};

  List<TaxiTripRow> get pickupRows =>
      _pickupRows.values.expand((rows) => rows).toList(growable: false);

  List<TaxiTripRow> get dropoffRows =>
      _dropoffRows.values.expand((rows) => rows).toList(growable: false);

  void addPickupSample(int year, TaxiTripRow row) {
    final rows = _pickupRows.putIfAbsent(year, () => []);
    if (rows.length < TaxiDataLoader.sampleLimitPerZonePerYear) rows.add(row);
  }

  void addDropoffSample(int year, TaxiTripRow row) {
    final rows = _dropoffRows.putIfAbsent(year, () => []);
    if (rows.length < TaxiDataLoader.sampleLimitPerZonePerYear) rows.add(row);
  }
}
