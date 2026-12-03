// Файл нужен: без него `flutter create` в CI кладёт сюда шаблонный тест.
import 'package:flutter_test/flutter_test.dart';
import 'package:profili_pk/models/templates.dart';

void main() {
  test('шаблоны: Игра, Работа, Кино', () {
    expect(profileTemplates().map((p) => p.name), ['Игра', 'Работа', 'Кино']);
  });
}
