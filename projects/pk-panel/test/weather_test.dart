import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pk_panel/models/weather.dart';
import 'package:pk_panel/services/weather.dart';
import 'package:pk_panel/state/weather_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';

Future<SharedPreferences> _prefs([Map<String, Object> init = const {}]) async {
  SharedPreferences.setMockInitialValues(init);
  return SharedPreferences.getInstance();
}

void main() {
  group('коды WMO', () {
    test('русское описание', () {
      expect(wmoText(0), 'Ясно');
      expect(wmoText(2), 'Переменная облачность');
      expect(wmoText(3), 'Пасмурно');
      expect(wmoText(45), 'Туман');
      expect(wmoText(61), 'Слабый дождь');
      expect(wmoText(73), 'Снег');
      expect(wmoText(95), 'Гроза');
      expect(wmoText(99), 'Гроза с градом');
      expect(wmoText(1234), 'Погода');
    });

    test('у каждого кода из таблицы Open-Meteo есть значок и описание', () {
      const codes = [
        0,
        1,
        2,
        3,
        45,
        48,
        51,
        53,
        55,
        56,
        57,
        61,
        63,
        65,
        66,
        67,
        71,
        73,
        75,
        77,
        80,
        81,
        82,
        85,
        86,
        95,
        96,
        99,
      ];
      for (final c in codes) {
        expect(wmoText(c), isNot('Погода'), reason: '$c');
        expect(() => wmoIcon(c), returnsNormally);
      }
    });

    test('температура с настоящим минусом', () {
      expect(formatTemp(-4), '−4°');
      expect(formatTemp(-0.4), '0°');
      expect(formatTemp(12.6), '13°');
    });
  });

  group('WeatherService', () {
    test(
      'запросы: геокодинг по имени и прогноз по координатам, разбор ответа',
      () async {
        final urls = <Uri>[];
        final s = WeatherService(
          client: fakeWeatherClient(onRequest: urls.add),
          prefs: await _prefs(),
          now: () => DateTime.utc(2026, 12, 6, 23),
        );
        final w = await s.fetch('Конаев');
        expect(urls.first.host, 'geocoding-api.open-meteo.com');
        expect(urls.first.queryParameters, {
          'name': 'Конаев',
          'language': 'ru',
          'count': '1',
        });
        expect(urls.last.host, 'api.open-meteo.com');
        expect(urls.last.queryParameters['latitude'], '43.87');
        expect(urls.last.queryParameters['longitude'], '77.07');
        expect(
          urls.last.queryParameters['current'],
          'temperature_2m,weather_code',
        );
        expect(
          urls.last.queryParameters['daily'],
          'temperature_2m_max,temperature_2m_min',
        );
        expect(urls.last.queryParameters['timezone'], 'auto');
        expect(w.temp, -4);
        expect(w.code, 3);
        expect(w.tomorrowMin, -7);
        expect(w.tomorrowMax, -2);
      },
    );

    test('координаты города запоминаются: второй раз геокодинга нет', () async {
      final urls = <Uri>[];
      final s = WeatherService(
        client: fakeWeatherClient(onRequest: urls.add),
        prefs: await _prefs(),
      );
      await s.fetch('Конаев');
      urls.clear();
      await s.fetch('Конаев');
      expect(urls.map((u) => u.host), ['api.open-meteo.com']);
    });

    test('кеш: последнее значение возвращается для того же города, для другого — нет', () async {
      final prefs = await _prefs();
      final s = WeatherService(
        client: fakeWeatherClient(),
        prefs: prefs,
        now: () => DateTime.utc(2026, 12, 6, 23),
      );
      expect(s.cached('Конаев'), isNull);
      await s.fetch('Конаев');
      final c = s.cached('Конаев')!;
      expect(c.temp, -4);
      expect(c.fetchedAt, DateTime.utc(2026, 12, 6, 23));
      expect(s.cached('Алматы'), isNull);
    });

    test('нет интернета: исключение, кеш не затирается', () async {
      final prefs = await _prefs();
      await WeatherService(
        client: fakeWeatherClient(),
        prefs: prefs,
      ).fetch('Конаев');
      final bad = WeatherService(client: failingClient(), prefs: prefs);
      await expectLater(bad.fetch('Конаев'), throwsA(anything));
      expect(bad.cached('Конаев')!.temp, -4);
    });

    test('город не найден → CityNotFound', () async {
      final client = MockClient(
        (r) async => http.Response(jsonEncode({'generationtime_ms': 1}), 200),
      );
      final s = WeatherService(client: client, prefs: await _prefs());
      await expectLater(s.fetch('Ъъъ'), throwsA(isA<CityNotFound>()));
    });

    test('HTTP 500 и мусор вместо JSON — ошибка, а не падение', () async {
      final s500 = WeatherService(
        client: MockClient((r) async => http.Response('x', 500)),
        prefs: await _prefs(),
      );
      await expectLater(s500.fetch('Конаев'), throwsA(anything));
      final sBad = WeatherService(
        client: MockClient((r) async => http.Response('не json', 200)),
        prefs: await _prefs(),
      );
      await expectLater(sBad.fetch('Конаев'), throwsA(anything));
    });
  });

  group('WeatherController', () {
    test('обновляется раз в 30 минут; при сбое остаётся последнее значение и stale=true', () {
      fakeAsync((async) {
        var calls = 0;
        var online = true;
        late SharedPreferences prefs;
        _prefs().then((p) => prefs = p);
        async.flushMicrotasks();
        final client = MockClient((r) async {
          if (!online) throw http.ClientException('нет сети');
          if (r.url.host.startsWith('api')) calls++;
          return fakeWeatherClient().get(r.url);
        });
        final ctl = WeatherController(
          service: WeatherService(client: client, prefs: prefs),
          city: () => 'Конаев',
        );
        async.flushMicrotasks();
        expect(ctl.weather!.temp, -4);
        expect(ctl.stale, isFalse);
        expect(calls, 1);

        async.elapse(const Duration(minutes: 29));
        expect(calls, 1);
        async.elapse(const Duration(minutes: 2));
        expect(calls, 2);

        online = false;
        async.elapse(const Duration(minutes: 30));
        expect(ctl.stale, isTrue);
        expect(ctl.weather!.temp, -4);
        ctl.dispose();
      });
    });
  });
}
