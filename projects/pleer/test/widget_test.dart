import 'package:flutter_test/flutter_test.dart';
import 'package:pleer/main.dart';

void main() {
  testWidgets('приложение запускается', (tester) async {
    await tester.pumpWidget(const App());
    expect(find.text('Плеер'), findsOneWidget);
  });
}
