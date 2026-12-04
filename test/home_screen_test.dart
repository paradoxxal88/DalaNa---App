import 'package:dalana_app/screen/home_screen.dart';
import 'package:dalana_app/screen/lists_screen.dart';
import 'package:dalana_app/screen/statistics_screen.dart';
import 'package:dalana_app/screen/template/template_screen.dart';
import 'package:dalana_app/services/database_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_database.dart';

Future<void> pumpDatabaseUi(WidgetTester tester, Widget widget) async {
  await tester.runAsync(() async {
    await tester.pumpWidget(widget);
    await Future<void>.delayed(const Duration(milliseconds: 500));
  });
  await tester.pumpAndSettle();
}

Future<void> tapDatabaseAction(WidgetTester tester, Finder finder) async {
  await tester.runAsync(() async {
    await tester.tap(finder);
    await tester.pump();

    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  });
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(initTestDatabase);

  tearDown(() async {
    await DatabaseService.instance.resetForTesting();
  });

  testWidgets('shows progress, switches days, and supports undo', (
    WidgetTester tester,
  ) async {
    await pumpDatabaseUi(
      tester,
      MaterialApp(home: HomeScreen(initialDate: DateTime(2026, 11, 30))),
    );

    expect(find.textContaining('Student!'), findsOneWidget);
    expect(find.text('0 of 7 packed'), findsOneWidget);
    expect(find.text('7 items left to pack'), findsOneWidget);
    expect(find.text('0%'), findsOneWidget);
    expect(find.textContaining('Tomorrow ·'), findsOneWidget);

    await tester.tap(find.textContaining('Tomorrow ·'));
    await tester.pumpAndSettle();

    expect(find.text('0 of 5 packed'), findsOneWidget);

    await tester.ensureVisible(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    await tapDatabaseAction(tester, find.byType(Checkbox).first);

    expect(find.text('1 of 5 packed'), findsOneWidget);

    await tapDatabaseAction(tester, find.text('Undo'));
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    expect(find.text('0 of 5 packed'), findsOneWidget);
  });

  testWidgets('adds an item to the selected day', (WidgetTester tester) async {
    await pumpDatabaseUi(
      tester,
      MaterialApp(home: HomeScreen(initialDate: DateTime(2026, 11, 30))),
    );

    await tester.ensureVisible(find.text('Add item'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add item'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Clinical workbook');
    await tapDatabaseAction(tester, find.text('Add'));

    expect(find.text('Clinical workbook'), findsOneWidget);
    expect(find.text('0 of 8 packed'), findsOneWidget);
  });

  testWidgets('lays out on a narrow screen without overflow', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpDatabaseUi(
      tester,
      MaterialApp(home: HomeScreen(initialDate: DateTime(2026, 11, 30))),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('0 of 7 packed'), findsOneWidget);
    expect(find.textContaining('Tomorrow ·'), findsOneWidget);
  });

  testWidgets('circle value matches the actual progress fraction', (
    WidgetTester tester,
  ) async {
    await pumpDatabaseUi(
      tester,
      MaterialApp(home: HomeScreen(initialDate: DateTime(2026, 11, 30))),
    );

    CircularProgressIndicator indicator() =>
        tester.widget<CircularProgressIndicator>(
          find.byType(CircularProgressIndicator),
        );

    expect(indicator().value, closeTo(0, 0.001));

    await tester.ensureVisible(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    await tapDatabaseAction(tester, find.byType(Checkbox).first);

    expect(indicator().value, closeTo(1 / 7, 0.001));
  });

  testWidgets('lists screen loads the seeded weekly checklist', (
    WidgetTester tester,
  ) async {
    await pumpDatabaseUi(tester, const MaterialApp(home: ListsScreen()));

    expect(find.text('My Lists'), findsOneWidget);
    expect(find.text('Books (2)'), findsOneWidget);
    expect(find.text('Fundamentals of Nursing'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('templates screen loads the seeded templates', (
    WidgetTester tester,
  ) async {
    await pumpDatabaseUi(tester, const MaterialApp(home: TemplatesScreen()));

    expect(find.text('Templates'), findsWidgets);
    expect(find.text('Class Day Essentials'), findsOneWidget);
    expect(find.text('Laboratory Day'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Duty Day Essentials'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Duty Day Essentials'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('statistics screen loads local summaries', (
    WidgetTester tester,
  ) async {
    await pumpDatabaseUi(tester, const MaterialApp(home: StatisticsScreen()));

    expect(find.text('Statistics'), findsWidgets);
    expect(find.text('Last 30 Days'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Most Forgotten Items'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Most Forgotten Items'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Last 7 Days'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Last 7 Days'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
