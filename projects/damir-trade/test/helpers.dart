import 'dart:io';

import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:damir_trade/data/db.dart';
import 'package:damir_trade/data/prefs.dart';
import 'package:damir_trade/data/screenshot_store.dart';
import 'package:damir_trade/state/app_deps.dart';
import 'package:damir_trade/ui/theme.dart';

void initFfi() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
}

/// Приложение на БД в памяти. Вызывать внутри `tester.runAsync`.
Future<AppDeps> makeDeps() async {
  initFfi();
  SharedPreferences.setMockInitialValues({});
  final db = await openAppDatabase(
    path: inMemoryDatabasePath,
    factory: databaseFactoryFfi,
    singleInstance: false,
  );
  final deps = AppDeps(
    db: db,
    prefs: await CalcPrefs.open(),
    screens: ScreenshotStore(Directory.systemTemp.createTempSync('screens')),
  );
  await deps.loadAll();
  return deps;
}

/// Экран 360 dp шириной, как у обычного телефона.
void phoneSize(WidgetTester tester, {double h = 800}) {
  tester.view.physicalSize = Size(360, h);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Widget host(Widget child, {double textScale = 1}) => MaterialApp(
  theme: buildTheme(),
  builder: (ctx, c) => MediaQuery(
    data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(textScale)),
    child: c!,
  ),
  home: child,
);

/// Ждём загрузку шрифтов из assets (иначе тест закончится раньше шрифта).
Future<void> settleFonts(WidgetTester tester) async {
  await tester.runAsync(() => GoogleFonts.pendingFonts());
  await tester.pumpAndSettle();
}

Future<void> pumpApp(
  WidgetTester tester,
  Widget child, {
  double textScale = 1,
}) async {
  await tester.pumpWidget(host(child, textScale: textScale));
  await settleFonts(tester);
}
