import 'package:flutter_test/flutter_test.dart';
import 'package:pk_panel/main.dart';

void main() {
  testWidgets('приложение запускается', (tester) async {
    await tester.pumpWidget(const App());
    expect(find.text('ПК-панель'), findsOneWidget);
  });
}
