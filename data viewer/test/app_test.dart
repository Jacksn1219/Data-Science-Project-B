import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taxi_data_viewer/main.dart';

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
    expect(tester.takeException(), isNull);
  });
}
