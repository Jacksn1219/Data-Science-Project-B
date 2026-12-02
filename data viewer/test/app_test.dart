import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:taxi_data_viewer/main.dart';
import 'package:taxi_data_viewer/data/taxi_data.dart';
import 'package:taxi_data_viewer/widgets/zone_map.dart';

void main() {
  testWidgets('dashboard starts with data source controls', (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const TaxiDataViewerApp());
    await tester.pumpAndSettle();

    expect(find.text('NYC taxi explorer'), findsOneWidget);
    expect(find.text('Explore trips by neighborhood'), findsOneWidget);
    expect(find.text('Analyze data'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Trip rows'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Trip rows'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping an overlaid taxi zone selects it', (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    int? selectedZoneId;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 800,
              height: 500,
              child: ZoneMap(
                zones: [
                  TaxiZone(
                    id: 1,
                    name: 'Test Zone',
                    borough: 'Manhattan',
                    polygons: [
                      [
                        [
                          const Offset(-75, 39.9),
                          const Offset(-73, 39.9),
                          const Offset(-73, 41.5),
                          const Offset(-75, 41.5),
                          const Offset(-75, 39.9),
                        ],
                      ],
                    ],
                  ),
                ],
                stats: const {},
                borough: null,
                selectedZoneId: null,
                showPickups: true,
                onZoneSelected: (id) => selectedZoneId = id,
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.byType(FlutterMap), findsOneWidget);
    await tester.tapAt(const Offset(400, 300));
    await tester.pump();
    expect(selectedZoneId, 1);
    expect(tester.takeException(), isNull);
  });
}
