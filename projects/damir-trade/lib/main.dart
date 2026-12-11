import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app.dart';
import 'data/db.dart';
import 'data/prefs.dart';
import 'data/screenshot_store.dart';
import 'services/updater.dart';
import 'state/app_deps.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  final db = await openAppDatabase();
  final docs = await getApplicationDocumentsDirectory();
  final updates = _makeUpdates();
  final deps = AppDeps(
    updates: updates,
    db: db,
    prefs: await CalcPrefs.open(),
    screens: ScreenshotStore(Directory(p.join(docs.path, 'screens'))),
  );
  await deps.loadAll();
  if (updates != null) {
    try {
      updates.currentVersion = (await currentAppVersion()).version;
    } catch (_) {}
  }
  runApp(DisciploApp(deps: deps));
  WidgetsBinding.instance.addPostFrameCallback((_) {
    deps.cleanOrphanScreens();
  });
}

/// Автообновление только на Android и iPhone.
UpdateController? _makeUpdates() {
  final UpdatePlatform pf;
  if (Platform.isAndroid) {
    pf = UpdatePlatform.android;
  } else if (Platform.isIOS) {
    pf = UpdatePlatform.ios;
  } else {
    return null;
  }
  return UpdateController(
    UpdateService(
      client: http.Client(),
      platform: pf,
      installer: pf == UpdatePlatform.android
          ? const AndroidApkInstaller()
          : null,
      currentBuild: () async => (await currentAppVersion()).build,
    ),
    openUrl: (u) => launchUrl(u, mode: LaunchMode.externalApplication),
  );
}
