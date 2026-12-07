import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models/pc.dart';
import 'screens/connect_screen.dart';
import 'screens/qr_scan_screen.dart';
import 'screens/shell.dart';
import 'services/app_services.dart';
import 'services/battery.dart';
import 'services/discovery.dart';
import 'services/pc_store.dart';
import 'services/settings.dart';
import 'services/transport.dart';
import 'services/updater.dart';
import 'services/weather.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  final prefs = await SharedPreferences.getInstance();
  runApp(
    App(
      services: AppServices(
        store: SecurePcStore(),
        discovery: UdpDiscovery(),
        transport: WsTransport.connect,
        battery: RealBatterySource(),
        settings: AppSettings(prefs),
        weather: WeatherService(client: http.Client(), prefs: prefs),
        scanner: const CameraQrScanner(),
        updates: UpdateController(
          UpdateService(
            client: http.Client(),
            installer: const AndroidApkInstaller(),
            currentBuild: realBuildNumber,
          ),
        ),
      ),
    ),
  );
}

class App extends StatelessWidget {
  const App({super.key, required this.services});

  final AppServices services;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ПК-панель',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: Root(services: services),
    );
  }
}

/// Выбор экрана: читаем сохранённый ПК → поиск/PIN или рабочая панель.
class Root extends StatefulWidget {
  const Root({super.key, required this.services});

  final AppServices services;

  @override
  State<Root> createState() => _RootState();
}

class _RootState extends State<Root> {
  bool _loaded = false;
  PairedPc? _pc;
  bool _changing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    PairedPc? pc;
    try {
      pc = await widget.services.store.load();
    } catch (_) {
      pc = null;
    }
    if (!mounted) return;
    setState(() {
      _pc = pc;
      _loaded = true;
    });
  }

  Future<void> _paired(PairedPc pc) async {
    await widget.services.store.save(pc);
    if (!mounted) return;
    setState(() {
      _pc = pc;
      _changing = false;
    });
  }

  Future<void> _logout() async {
    await widget.services.store.clear();
    if (!mounted) return;
    setState(() {
      _pc = null;
      _changing = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final pc = _pc;
    if (pc == null || _changing) {
      return ConnectScreen(
        key: ValueKey('connect-$_changing'),
        services: widget.services,
        onPaired: _paired,
        onCancel: pc != null ? () => setState(() => _changing = false) : null,
      );
    }
    return Shell(
      key: ValueKey('${pc.agentId}-${pc.token}'),
      pc: pc,
      services: widget.services,
      onChangePc: () => setState(() => _changing = true),
      onLogout: _logout,
    );
  }
}
