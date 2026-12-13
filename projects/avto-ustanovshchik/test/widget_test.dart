import 'package:flutter_test/flutter_test.dart';
import 'package:avto_ustanovshchik/main.dart';

void main() {
  testWidgets('приложение запускается', (tester) async {
    await tester.pumpWidget(const App());
    expect(find.text('Авто-установщик'), findsOneWidget);
  });
}
