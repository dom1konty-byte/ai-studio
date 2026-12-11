import 'package:flutter_test/flutter_test.dart';
import 'package:damir_trade/main.dart';

void main() {
  testWidgets('приложение запускается', (tester) async {
    await tester.pumpWidget(const App());
    expect(find.text('Damir Trade'), findsOneWidget);
  });
}
