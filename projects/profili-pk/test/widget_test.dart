import 'package:flutter_test/flutter_test.dart';
import 'package:profili_pk/main.dart';

void main() {
  testWidgets('приложение запускается', (tester) async {
    await tester.pumpWidget(const App());
    expect(find.text('Профили ПК'), findsOneWidget);
  });
}
