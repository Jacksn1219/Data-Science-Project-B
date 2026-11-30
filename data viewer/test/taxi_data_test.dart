import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:taxi_data_viewer/data/taxi_data.dart';

void main() {
  group('TaxiDataLoader', () {
    test('decodes a zone polygon and its properties from TopoJSON', () {
      final zones = TaxiDataLoader.decodeTopology({
        'transform': {
          'scale': [1, 1],
          'translate': [0, 0],
        },
        'arcs': [
          [
            [0, 0],
            [1, 0],
            [0, 1],
            [-1, 0],
            [0, -1],
          ],
        ],
        'objects': {
          'zones': {
            'type': 'GeometryCollection',
            'geometries': [
              {
                'type': 'Polygon',
                'arcs': [
                  [0],
                ],
                'properties': {
                  'location_i': 42,
                  'borough': 'Manhattan',
                  'zone': 'Test Zone',
                },
              },
            ],
          },
        },
      });

      expect(zones, hasLength(1));
      expect(zones.single.id, 42);
      expect(zones.single.name, 'Test Zone');
      expect(zones.single.borough, 'Manhattan');
      expect(zones.single.polygons.single.single, hasLength(5));
      expect(zones.single.polygons.single.single.last, const Offset(0, 0));
    });

    test('streams multiple CSVs and aggregates by header names', () async {
      final directory = await Directory.systemTemp.createTemp('taxi-viewer-');
      try {
        final first = File(p.join(directory.path, 'first.csv'));
        final second = File(p.join(directory.path, 'second.csv'));
        await first.writeAsString(
          'PULocationID,DOLocationID,fare_amount\n'
          '10,20,5.5\n'
          '10,10,6.5\n',
        );
        await second.writeAsString(
          'fare_amount,DOLocationID,PULocationID,congestion_surcharge\n'
          '3.0,10,30,0\n',
        );

        final progress = <String, int>{};
        final result = await TaxiDataLoader.loadTrips([
          first,
          second,
        ], onProgress: (name, rows) => progress[name] = rows);

        expect(result.tripCount, 3);
        expect(result.zoneStats[10]?.pickups, 2);
        expect(result.zoneStats[10]?.dropoffs, 2);
        expect(result.zoneStats[10]?.averageFare, 6);
        expect(result.zoneStats[20]?.dropoffs, 1);
        expect(result.zoneStats[30]?.pickups, 1);
        expect(progress['first.csv'], 2);
        expect(progress['second.csv'], 1);
      } finally {
        await directory.delete(recursive: true);
      }
    });
  });
}
