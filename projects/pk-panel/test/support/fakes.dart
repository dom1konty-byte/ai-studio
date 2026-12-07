import 'dart:async';
import 'dart:convert';

import 'package:pk_panel/models/pc.dart';
import 'package:pk_panel/services/app_services.dart';
import 'package:pk_panel/services/battery.dart';
import 'package:pk_panel/services/discovery.dart';
import 'package:pk_panel/services/pc_store.dart';
import 'package:pk_panel/services/qr_scanner.dart';
import 'package:material_ui/material_ui.dart' show BuildContext;
import 'package:pk_panel/services/screen_awake.dart';
import 'package:pk_panel/services/settings.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pk_panel/services/transport.dart';
import 'package:pk_panel/services/weather.dart';
import 'package:shared_preferences/shared_preferences.dart';

const testPc = PairedPc(
  agentId: 'a1',
  name: 'DAMIR-PC',
  ip: '192.168.1.10',
  port: 47800,
  certSha256: 'abc123',
  token: 'tok-secret',
);

/// Фейковый канал: тест сам «говорит» от имени агента и читает, что отправил телефон.
class FakeTransport implements PanelTransport {
  FakeTransport({this.certSha256 = 'abc123'});

  final _in = StreamController<String>();
  final sent = <Map<String, Object?>>[];
  bool closed = false;

  @override
  final String? certSha256;

  @override
  Stream<String> get incoming => _in.stream;

  @override
  void send(String text) => sent.add(jsonDecode(text) as Map<String, Object?>);

  @override
  Future<void> close() async {
    closed = true;
    if (!_in.isClosed) await _in.close();
  }

  void say(Object message) =>
      _in.add(message is String ? message : jsonEncode(message));

  /// Обрыв со стороны агента.
  void drop() => _in.close();

  Map<String, Object?>? lastCmd([String? action]) {
    for (final m in sent.reversed) {
      if (m['t'] == 'cmd' && (action == null || m['action'] == action)) {
        return m;
      }
    }
    return null;
  }
}

/// Фабрика: каждый вызов отдаёт следующий FakeTransport или бросает ошибку, если [failNext] > 0.
class FakeNet {
  final transports = <FakeTransport>[];
  final calls = <({String host, int port, String? pinned})>[];
  int failNext = 0;
  String cert = 'abc123';

  Future<PanelTransport> connect(
    String host,
    int port, {
    String? pinnedSha256,
  }) async {
    calls.add((host: host, port: port, pinned: pinnedSha256));
    if (failNext > 0) {
      failNext--;
      throw StateError('нет сети');
    }
    if (pinnedSha256 != null && pinnedSha256 != cert) {
      throw const CertMismatchException();
    }
    final t = FakeTransport(certSha256: cert);
    transports.add(t);
    return t;
  }

  FakeTransport get last => transports.last;
}

class FakeDiscovery implements Discovery {
  final controller = StreamController<DiscoveredPc>.broadcast();
  int searches = 0;

  /// Что ответит поиск сразу после подписки (как будто ПК нашёлся).
  List<DiscoveredPc> reply = const [];

  @override
  Stream<DiscoveredPc> discover() {
    searches++;
    if (reply.isEmpty) return controller.stream;
    return Stream.fromIterable(reply).asBroadcastStream();
  }
}

Future<AppServices> makeServices({
  FakeNet? net,
  FakeDiscovery? discovery,
  PcStore? store,
  DateTime? now,
  Map<String, Object> prefs = const {},
  http.Client? weatherClient,
  ScreenAwake? awake,
  QrScanner? scanner,
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final p = await SharedPreferences.getInstance();
  final time = now ?? DateTime.utc(2026, 12, 6, 23, 41);
  return AppServices(
    store: store ?? MemoryPcStore(testPc),
    discovery: discovery ?? FakeDiscovery(),
    transport: (net ?? FakeNet()).connect,
    battery: const FakeBatterySource(),
    settings: AppSettings(p),
    weather: WeatherService(
      client: weatherClient ?? fakeWeatherClient(),
      prefs: p,
      now: () => time,
    ),
    scanner: scanner ?? FakeQrScanner(),
    awake: awake ?? FakeScreenAwake(),
    now: () => time,
  );
}

class FakeQrScanner implements QrScanner {
  FakeQrScanner([this.result = const QrScanResult(QrScanStatus.cancelled)]);
  QrScanResult result;
  int calls = 0;

  @override
  Future<QrScanResult> scan(BuildContext context) async {
    calls++;
    return result;
  }
}

class FakeScreenAwake implements ScreenAwake {
  final calls = <String>[];

  @override
  Future<void> enable() async => calls.add('enable');

  @override
  Future<void> disable() async => calls.add('disable');

  @override
  Future<void> dim() async => calls.add('dim');

  @override
  Future<void> undim() async => calls.add('undim');
}

Map<String, Object?> helloMsg([String nonce = 'n0nce']) => {
  't': 'hello',
  'proto': 1,
  'agent': '1.0.0',
  'name': 'DAMIR-PC',
  'nonce': nonce,
};

Map<String, Object?> statsMsg({double cpu = 34, double? gpuTemp = 79}) => {
  't': 'stats',
  'cpu': {'load': cpu, 'temp': 58},
  'gpu': {'load': 88, 'temp': gpuTemp, 'memUsed': 4e9, 'memTotal': 8e9},
  'ram': {'used': 20.4 * 1073741824, 'total': 32 * 1073741824},
  'disks': [
    {
      'name': 'C:',
      'active': 6,
      'free': 200 * 1073741824,
      'total': 500 * 1073741824,
    },
  ],
  'net': {'down': 18.4e6 / 8, 'up': 2.1e6 / 8},
};

Map<String, Object?> catalogMsg({int tiles = 7, bool missingLast = false}) {
  const kinds = [
    'steam',
    'steam',
    'app',
    'app',
    'url',
    'folder',
    'folder',
    'steam',
  ];
  return {
    't': 'catalog',
    'tiles': [
      for (var i = 0; i < tiles; i++)
        {
          'id': 't$i',
          'name':
              [
                'Dota 2',
                'Cyberpunk',
                'Chrome',
                'Spotify',
                'YouTube',
                'Загрузки',
                'Проекты',
                'CS2',
              ][i % 8] +
              (i >= 8 ? ' $i' : ''),
          'kind': kinds[i % 8],
          'iconPng': '',
          if (missingLast && i == tiles - 1) 'available': false,
        },
    ],
    'audio': {
      'devices': [
        {'id': 'd1', 'name': 'Колонки'},
        {'id': 'd2', 'name': 'Наушники'},
      ],
      'current': 'd1',
      'volume': 62,
      'muted': false,
    },
  };
}

const testDiscovered = DiscoveredPc(
  agentId: 'a1',
  name: 'DAMIR-PC',
  ip: '192.168.1.10',
  port: 47800,
);

/// Open-Meteo без интернета: Конаев, −4°, код 3, завтра −7° / −2°.
http.Client fakeWeatherClient({
  int code = 3,
  double temp = -4,
  void Function(Uri)? onRequest,
}) => MockClient((r) async {
  onRequest?.call(r.url);
  if (r.url.host == 'geocoding-api.open-meteo.com') {
    return http.Response(
      jsonEncode({
        'results': [
          {'name': 'Конаев', 'latitude': 43.87, 'longitude': 77.07},
        ],
      }),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }
  return http.Response(
    jsonEncode({
      'current': {'temperature_2m': temp, 'weather_code': code},
      'daily': {
        'temperature_2m_min': [-9.0, -7.0],
        'temperature_2m_max': [-3.0, -2.0],
      },
    }),
    200,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
});

/// Как у агента: `{t:"media", media:{...}|null}`; `coverPng` есть, только когда обложка новая.
Map<String, Object?> mediaMsg({
  bool canSeek = true,
  bool canNext = true,
  String title = 'Blinding Lights',
  bool withCover = false,
  String artist = 'The Weeknd',
}) => {
  't': 'media',
  'media': {
    'title': title,
    'artist': artist,
    'app': 'Spotify',
    'playing': true,
    'position': 12.5,
    'duration': 200,
    'canPrev': true,
    'canNext': canNext,
    'canPlayPause': true,
    'canSeek': canSeek,
    if (withCover) 'coverPng': base64Encode(_pixel),
  },
};

Map<String, Object?> mediaNone() => {'t': 'media', 'media': null};

/// PNG 1×1.
final _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

/// Два аккаунта Claude: один в порядке (5 ч — 85%, красная), второй с устаревшим входом.
List<Map<String, Object?>> accountsFixture() => [
  {
    'name': 'main',
    'status': 'ok',
    'fiveHour': {'used': 85, 'resetsAt': '2026-12-06T13:40:00Z'},
    'week': {'used': 30, 'resetsAt': '2026-12-07T04:00:00Z'},
    'weekModel': null,
  },
  {'name': 'work', 'status': 'expired'},
];

Map<String, Object?> studioMsg({
  bool ghOk = true,
  List<Map<String, Object?>>? accounts,
  int extraSessions = 0,
}) => {
  't': 'studio',
  if (accounts != null) 'accounts': accounts,
  'gh': {
    'ok': ghOk,
    if (!ghOk) 'error': 'gh не вошёл в аккаунт',
    'runs': ghOk
        ? [
            {
              'project': 'pk-panel',
              'name': 'сборка APK',
              'branch': 'pk-panel',
              'status': 'in_progress',
              'conclusion': null,
              'startedAt': '2026-12-06T23:39:00Z',
              'updatedAt': '2026-12-06T23:40:00Z',
            },
            {
              'project': 'profili-pk',
              'name': 'сборка Windows',
              'branch': 'profili-pk',
              'status': 'completed',
              'conclusion': 'success',
              'startedAt': '2026-12-06T23:00:00Z',
              'updatedAt': '2026-12-06T23:27:00Z',
            },
            {
              'project': 'pleer',
              'name': 'тесты',
              'branch': 'pleer',
              'status': 'completed',
              'conclusion': 'failure',
              'startedAt': '2026-12-06T22:00:00Z',
              'updatedAt': '2026-12-06T22:41:00Z',
            },
          ]
        : [],
  },
  'projects': [
    {
      'slug': 'pk-panel',
      'name': 'ПК-панель',
      'stage': 'разработка',
      'waitingYes': false,
    },
    {'slug': 'pleer', 'name': 'Плеер', 'stage': 'Дизайн', 'waitingYes': true},
  ],
  'sessions': [
    {
      'project': 'pk-panel',
      'title': 'сделать панель',
      'where': 'pc',
      'activeMinutes': 40,
      'idleMinutes': 0,
      if (accounts != null) 'account': 'main',
    },
    {
      'project': 'zzz-old',
      'title': '',
      'where': 'pc',
      'activeMinutes': 5,
      'idleMinutes': 12,
    },
    for (var i = 0; i < extraSessions; i++)
      {
        'project': 'extra-$i',
        'title': 'задача $i',
        'where': 'pc',
        'activeMinutes': 5,
        'idleMinutes': 3,
        'account': i.isEven ? 'main' : 'work',
      },
  ],
};

/// Интернета нет.
http.Client failingClient() =>
    MockClient((r) async => throw http.ClientException('нет сети'));
