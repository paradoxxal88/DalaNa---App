import 'package:dalana_app/screen/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    await initTestDatabase();
  });

  testWidgets('cold-start widget launch opens Home screen on Tomorrow',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: HomeScreen(initialShowTomorrow: true)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final segmented = tester.widget<SegmentedButton<String>>(
      find.byType(SegmentedButton<String>),
    );
    expect(segmented.selected, {'tomorrow'});
  });

  testWidgets('already-running app can navigate to Tomorrow view', (tester) async {
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navKey,
        home: const Scaffold(body: Text('Other screen')),
      ),
    );
    await tester.pump();

    navKey.currentState!.pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => const HomeScreen(initialShowTomorrow: true),
      ),
      (route) => false,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(HomeScreen), findsOneWidget);
    final segmented = tester.widget<SegmentedButton<String>>(
      find.byType(SegmentedButton<String>),
    );
    expect(segmented.selected, {'tomorrow'});
  });

  testWidgets('normal launch defaults to Today view', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: HomeScreen()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final segmented = tester.widget<SegmentedButton<String>>(
      find.byType(SegmentedButton<String>),
    );
    expect(segmented.selected, {'today'});
  });
}
