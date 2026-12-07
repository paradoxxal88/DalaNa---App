import 'package:dalana_app/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('widget URI recognizes tomorrow target only', () {
    expect(isTomorrowWidgetUri(Uri.parse('dalana://widget/tomorrow')), isTrue);
    expect(isTomorrowWidgetUri(Uri.parse('dalana://widget/today')), isFalse);
    expect(isTomorrowWidgetUri(Uri.parse('https://example.com')), isFalse);
    expect(isTomorrowWidgetUri(null), isFalse);
  });
}
