import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dalana_app/screen/home_screen.dart';

void main() {
  testWidgets('shows progress, switches days, and supports undo', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
    await tester.pumpAndSettle();

    expect(find.textContaining('Student!'), findsOneWidget);
    expect(find.text('2 of 7 packed'), findsOneWidget);
    expect(find.text('5 items left to pack'), findsOneWidget);
    expect(find.text('29%'), findsOneWidget);

    await tester.tap(find.textContaining('Tomorrow ·'));
    await tester.pumpAndSettle();

    expect(find.text('0 of 5 packed'), findsOneWidget);

    await tester.ensureVisible(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();

    expect(find.text('1 of 5 packed'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(find.text('0 of 5 packed'), findsOneWidget);
  });

  testWidgets('adds an item to the selected day', (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Add item'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add item'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Clinical workbook');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(find.text('Clinical workbook'), findsOneWidget);
    expect(find.text('2 of 8 packed'), findsOneWidget);
  });

  testWidgets('lays out on a narrow screen without overflow', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('2 of 7 packed'), findsOneWidget);
    expect(find.textContaining('Tomorrow ·'), findsOneWidget);
  });

  testWidgets('circle value matches the actual progress fraction', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
    await tester.pumpAndSettle();

    CircularProgressIndicator indicator() =>
        tester.widget<CircularProgressIndicator>(
          find.byType(CircularProgressIndicator),
        );

    expect(indicator().value, closeTo(2 / 7, 0.001));
    expect(indicator().value, lessThan(1));

    await tester.ensureVisible(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();

    expect(indicator().value, closeTo(3 / 7, 0.001));
  });
}
