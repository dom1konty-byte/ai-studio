import 'dart:io';

import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'data/db.dart';
import 'data/prefs.dart';
import 'data/screenshot_store.dart';
import 'state/app_deps.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  final db = await openAppDatabase();
  final docs = await getApplicationDocumentsDirectory();
  final deps = AppDeps(
    db: db,
    prefs: await CalcPrefs.open(),
    screens: ScreenshotStore(Directory(p.join(docs.path, 'screens'))),
  );
  await deps.loadAll();
  runApp(DisciploApp(deps: deps));
  WidgetsBinding.instance.addPostFrameCallback((_) {
    deps.cleanOrphanScreens();
  });
}
