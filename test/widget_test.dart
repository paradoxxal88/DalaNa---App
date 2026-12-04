import 'package:dalana_app/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows the welcome screen', (WidgetTester tester) async {
    await tester.pumpWidget(const DalaNaApp());
    await tester.pumpAndSettle();

    expect(find.text('DalaNa'), findsOneWidget);
    expect(
      find.text('Remember what matters, every school day.'),
      findsOneWidget,
    );
    expect(find.text('Continue as Guest'), findsOneWidget);
  });
}
