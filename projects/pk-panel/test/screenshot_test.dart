// Скриншот Главной (погода, «Что играет», показатели) — для проверки и стора.
// Запуск: flutter test --update-goldens --dart-define=SCREENSHOTS=true test/screenshot_test.dart
// Обычный `flutter test` его пропускает. Картинка: build/telegram/screenshot.png
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pk_panel/main.dart';

import 'support/fakes.dart';
import 'support/fonts.dart';

const _enabled = bool.fromEnvironment('SCREENSHOTS');

void main() {
  testWidgets('скриншот главного экрана', skip: !_enabled, (tester) async {
    await loadFonts();
    tester.view.physicalSize = const Size(1480, 720);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final net = FakeNet();
    await tester.pumpWidget(App(services: await makeServices(net: net)));
    await tester.pump();
    await tester.pump();
    net.last.say(helloMsg());
    net.last.say({'t': 'authed'});
    net.last.say(catalogMsg());
    net.last.say(statsMsg());
    net.last.say(mediaMsg());
    net.last.say(studioMsg());
    await tester.pump();
    await tester.pump();
    await tester.pump(
      const Duration(seconds: 1),
    ); // доигрывают анимации (ползунок включается плавно)
    await expectLater(
      find.byType(MaterialApp).first,
      matchesGoldenFile('../build/telegram/screenshot.png'),
    );
  });
}
