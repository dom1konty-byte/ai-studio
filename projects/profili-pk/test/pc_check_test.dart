import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:profili_pk/core/pc_checks.dart';
import 'package:profili_pk/models/action_config.dart';
import 'package:profili_pk/platform/apis.dart';
import 'package:profili_pk/platform/open_whitelist.dart';
import 'package:profili_pk/ui/pc_check_screen.dart';

import 'support.dart';

final now = DateTime(2026, 12, 2);

void main() {
  group('8 проверок на чистых данных', () {
    test('1. режим игры: нет значения = включён, 0 = предупреждение', () {
      expect(checkGameMode(null).status, CheckStatus.ok);
      expect(checkGameMode(1).status, CheckStatus.ok);
      final r = checkGameMode(0);
      expect(r.status, CheckStatus.warn);
      expect(r.action!.target, 'ms-settings:gaming-gamemode');
    });

    test('2. фоновая запись Xbox', () {
      expect(checkGameDvr(null, null).status, CheckStatus.unknown);
      expect(checkGameDvr(0, 0).status, CheckStatus.ok);
      expect(checkGameDvr(0, null).status, CheckStatus.ok);
      expect(checkGameDvr(1, 0).status, CheckStatus.warn);
      expect(checkGameDvr(0, 1).status, CheckStatus.warn);
      expect(checkGameDvr(0, 0).action!.target, 'ms-settings:gaming-gamedvr');
    });

    test('3. планирование GPU: 2 = вкл, 1 = выкл, нет = не удалось', () {
      expect(checkHwScheduling(2).status, CheckStatus.ok);
      expect(checkHwScheduling(1).status, CheckStatus.warn);
      expect(checkHwScheduling(null).status, CheckStatus.unknown);
      expect(checkHwScheduling(7).status, CheckStatus.unknown);
      expect(checkHwScheduling(2).action!.target, 'ms-settings:display-advancedgraphics');
    });

    test('4. VRR и оконные игры', () {
      expect(checkVrr('VRROptimizeEnable=1; SwapEffectUpgradeEnable=1;').status, CheckStatus.ok);
      expect(checkVrr('SwapEffectUpgradeEnable=1;VRROptimizeEnable=0;').status, CheckStatus.warn);
      expect(checkVrr('VRROptimizeEnable=1;SwapEffectUpgradeEnable=0;').status, CheckStatus.warn);
      expect(checkVrr('AutoHDREnable=1;').status, CheckStatus.unknown);
      expect(checkVrr(null).status, CheckStatus.unknown);
      expect(checkVrr('').status, CheckStatus.unknown);
      expect(checkVrr('VRROptimizeEnable=1;').action!.target, 'ms-settings:display-advancedgraphics');
    });

    test('5. частота экрана: «работает на 60, а умеет 165»', () {
      const cur = DisplayMode(2560, 1440, 60);
      final modes = [cur, const DisplayMode(2560, 1440, 165), const DisplayMode(1920, 1080, 240)];
      expect(maxRefreshHz(cur, modes), 165); // только то же разрешение
      final r = checkRefreshRate(60, 165);
      expect(r.status, CheckStatus.warn);
      expect(r.text, 'Экран работает на 60 Гц, а умеет 165');
      expect(r.action!.target, 'ms-settings:display-advanced');
      expect(checkRefreshRate(165, 165).status, CheckStatus.ok);
      expect(checkRefreshRate(null, 165).status, CheckStatus.unknown);
      expect(checkRefreshRate(60, null).status, CheckStatus.unknown);
      expect(maxRefreshHz(cur, const []), isNull);
    });

    test('6. драйвер: дата, старше 6 месяцев, сайт производителя', () {
      final old = checkDriver(date: '3-10-2025', provider: 'NVIDIA', desc: 'NVIDIA GeForce RTX 3070', now: now);
      expect(old.status, CheckStatus.warn);
      expect(old.action!.web, isTrue);
      expect(old.action!.target, 'https://www.nvidia.com/ru-ru/geforce/drivers/');
      final fresh = checkDriver(date: '10-20-2026', provider: 'NVIDIA', desc: 'GeForce', now: now);
      expect(fresh.status, CheckStatus.ok);
      expect(checkDriver(date: '6-15-2026', provider: 'Advanced Micro Devices, Inc.', desc: 'AMD Radeon RX 6800', now: now)
          .status, CheckStatus.ok);
      expect(checkDriver(date: '1-1-2024', provider: 'Advanced Micro Devices, Inc.', desc: 'AMD Radeon', now: now)
          .action!.target, 'https://www.amd.com/ru/support/download/drivers.html');
      expect(checkDriver(date: '1-1-2024', provider: 'Intel Corporation', desc: 'Intel(R) UHD Graphics', now: now)
          .action!.target, 'https://www.intel.com/content/www/us/en/download-center/home.html');
      expect(checkDriver(date: null, provider: 'NVIDIA', desc: 'x', now: now).status, CheckStatus.unknown);
      expect(checkDriver(date: 'мусор', provider: 'NVIDIA', desc: 'x', now: now).status, CheckStatus.unknown);
      expect(checkDriver(date: '1-1-2020', provider: 'Microsoft', desc: 'Microsoft Basic Display Adapter', now: now)
          .status, CheckStatus.unknown);
      // ровно 6 месяцев назад — ещё свежий
      expect(checkDriver(date: '6-2-2026', provider: 'NVIDIA', desc: 'x', now: now).status, CheckStatus.ok);
      expect(checkDriver(date: '6-1-2026', provider: 'NVIDIA', desc: 'x', now: now).status, CheckStatus.warn);
    });

    test('разбор даты драйвера', () {
      expect(parseDriverDate('6-15-2023'), DateTime(2023, 6, 15));
      expect(parseDriverDate('6/15/2023'), DateTime(2023, 6, 15));
      expect(parseDriverDate('2023-06-15'), DateTime(2023, 6, 15));
      expect(parseDriverDate('13-40-2023'), isNull);
      expect(parseDriverDate(null), isNull);
    });

    test('7. схема питания', () {
      expect(checkPower(highPower).status, CheckStatus.ok);
      expect(checkPower('E9A42B02-D5DF-448D-AA00-03F14749EB61').status, CheckStatus.ok);
      final b = checkPower('381b4222-f694-41f0-9685-ff5bb260df2e');
      expect(b.status, CheckStatus.ok);
      expect(b.text, contains('профиль игры включает высокую сам'));
      expect(checkPower('a1841308-3541-4fab-bc81-f71556f20b4a').status, CheckStatus.warn);
      expect(checkPower(null).status, CheckStatus.unknown);
      expect(checkPower('11111111-1111-1111-1111-111111111111', 'Моя').text, startsWith('Моя'));
    });

    test('8. свободное место: меньше 10% = предупреждение', () {
      const gb = 1024 * 1024 * 1024;
      expect(checkDisk(49 * gb, 500 * gb).status, CheckStatus.warn);
      expect(checkDisk(50 * gb, 500 * gb).status, CheckStatus.ok); // ровно 10% — ещё нормально
      expect(checkDisk(100 * gb, 500 * gb).status, CheckStatus.ok);
      expect(checkDisk(null, 500 * gb).status, CheckStatus.unknown);
      expect(checkDisk(1, 0).status, CheckStatus.unknown);
      expect(checkDisk(50 * gb, 500 * gb).action!.target, 'ms-settings:storagesense');
    });

    test('все 8 пунктов; нет данных = ❔ у всех, кроме режима игры и питания по умолчанию', () {
      final list = runPcChecks(raw: const PcCheckRaw(), currentMode: null, modes: const [], powerGuid: null, now: now);
      expect(list.map((r) => r.id), ['gamemode', 'dvr', 'hwsch', 'vrr', 'refresh', 'driver', 'power', 'disk']);
      expect(list.where((r) => r.status == CheckStatus.unknown), hasLength(7));
      expect(CheckStatus.ok.icon + CheckStatus.warn.icon + CheckStatus.unknown.icon, '✅⚠️❔');
    });
  });

  group('белые списки адресов', () {
    test('все адреса действий проверок — из белых списков', () {
      final all = runPcChecks(
        raw: const PcCheckRaw(gameMode: 0, gameDvrEnabled: 1, hwSchMode: 1, gpuPrefs: 'VRROptimizeEnable=0;',
            driverDate: '1-1-2020', driverProvider: 'NVIDIA', driverDesc: 'x', diskFree: 1, diskTotal: 100),
        currentMode: const DisplayMode(1920, 1080, 60),
        modes: const [DisplayMode(1920, 1080, 144)],
        powerGuid: null,
        now: now,
      );
      for (final r in all) {
        final a = r.action;
        if (a == null) continue;
        expect(a.web ? isAllowedWebPage(a.target) : isAllowedSettingsPage(a.target), isTrue, reason: r.id);
      }
    });

    test('ms-settings: только из списка; чужое и похожее — нет', () {
      expect(isAllowedSettingsPage('ms-settings:gaming-gamemode'), isTrue);
      expect(isAllowedSettingsPage('ms-settings:notifications'), isTrue);
      expect(isAllowedSettingsPage('ms-settings:windowsupdate'), isFalse);
      expect(isAllowedSettingsPage('ms-settings:display-advanced '), isFalse);
      expect(isAllowedSettingsPage('ms-settings:display-advanced?x=1'), isFalse);
      expect(isAllowedSettingsPage('cmd.exe'), isFalse);
      expect(isAllowedSettingsPage(r'C:\x.exe'), isFalse);
    });

    test('https: только три адреса производителей', () {
      expect(allowedWebPages, hasLength(3));
      expect(isAllowedWebPage('https://www.nvidia.com/ru-ru/geforce/drivers/'), isTrue);
      expect(isAllowedWebPage('https://www.amd.com/ru/support/download/drivers.html'), isTrue);
      expect(isAllowedWebPage('https://www.intel.com/content/www/us/en/download-center/home.html'), isTrue);
      expect(isAllowedWebPage('https://www.nvidia.com/'), isFalse);
      expect(isAllowedWebPage('http://www.nvidia.com/ru-ru/geforce/drivers/'), isFalse);
      expect(isAllowedWebPage('https://evil.example/ru-ru/geforce/drivers/'), isFalse);
    });

    test('контроллер открывает только разрешённое', () {
      final r = Rig();
      addTearDown(r.close);
      r.c.openSettingsPage('ms-settings:gaming-gamedvr');
      r.c.openSettingsPage('ms-settings:windowsupdate');
      r.c.openSettingsPage('https://www.nvidia.com/ru-ru/geforce/drivers/');
      r.c.openWebPage('https://www.amd.com/ru/support/download/drivers.html');
      r.c.openWebPage('https://evil.example/');
      r.c.openWebPage('ms-settings:gaming-gamedvr');
      expect(r.w.shell.opened, ['ms-settings:gaming-gamedvr', 'https://www.amd.com/ru/support/download/drivers.html']);
    });
  });

  group('экран проверки', () {
    testWidgets('900×600: 8 пунктов без переполнения, кнопки открывают нужное', (t) async {
      t.view.physicalSize = const Size(900, 600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final rig = Rig();
      addTearDown(rig.close);
      rig.w.pcCheck.raw = const PcCheckRaw(
          gameMode: 0, driverDate: '1-1-2020', driverProvider: 'NVIDIA', driverDesc: 'GeForce RTX', diskFree: 5, diskTotal: 100);
      rig.w.display.currentMode = const DisplayMode(1920, 1080, 60);
      rig.w.display.modes = const [DisplayMode(1920, 1080, 60), DisplayMode(1920, 1080, 144)];
      await t.pumpWidget(MaterialApp(home: PcCheckScreen(controller: rig.c)));
      await t.pump();
      for (final id in ['gamemode', 'dvr', 'hwsch', 'vrr', 'refresh', 'driver', 'power', 'disk']) {
        await t.scrollUntilVisible(find.byKey(ValueKey('check-$id')), 200);
      }
      expect(find.text('⚠️'), findsWidgets);
      expect(find.text('Экран работает на 60 Гц, а умеет 144'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.scrollUntilVisible(find.byKey(const ValueKey('check-open-driver')), -200);
      await t.tap(find.byKey(const ValueKey('check-open-driver')));
      await t.scrollUntilVisible(find.byKey(const ValueKey('check-open-refresh')), 200);
      await t.tap(find.byKey(const ValueKey('check-open-refresh')));
      expect(rig.w.shell.opened, ['https://www.nvidia.com/ru-ru/geforce/drivers/', 'ms-settings:display-advanced']);
      expect(rig.w.log.where((l) => l.startsWith('display.') || l.startsWith('power.')), isEmpty); // ничего не меняли
    });

    testWidgets('окно 560 px: без переполнения', (t) async {
      t.view.physicalSize = const Size(560, 600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final rig = Rig();
      addTearDown(rig.close);
      rig.w.pcCheck.raw = const PcCheckRaw(
          gameMode: 0, driverDate: '1-1-2020', driverProvider: 'NVIDIA', driverDesc: 'GeForce RTX', diskFree: 5, diskTotal: 100);
      await t.pumpWidget(MaterialApp(home: PcCheckScreen(controller: rig.c)));
      await t.pump();
      for (final id in ['gamemode', 'dvr', 'hwsch', 'vrr', 'refresh', 'driver', 'power', 'disk']) {
        await t.scrollUntilVisible(find.byKey(ValueKey('check-$id')), 200);
      }
      expect(t.takeException(), isNull);
    });
  });
}
