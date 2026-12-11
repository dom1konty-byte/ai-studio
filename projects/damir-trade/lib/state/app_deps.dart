import 'package:sqflite/sqflite.dart';

import '../data/export_service.dart';
import '../data/prefs.dart';
import '../data/repos.dart';
import '../data/screenshot_store.dart';
import 'calculator_controller.dart';
import 'checklist_controller.dart';
import 'instruments_controller.dart';
import 'journal_controller.dart';

/// Все репозитории и контроллеры приложения. Создаётся в main.dart.
class AppDeps {
  AppDeps({
    required this.db,
    required this.prefs,
    required this.screens,
    ExportService? export,
  }) : export = export ?? ExportService(),
       settings = SettingsRepo(db),
       tradeRepo = TradeRepo(db) {
    instruments = InstrumentsController(InstrumentRepo(db));
    checklist = ChecklistController(ChecklistRepo(db));
    journal = JournalController(tradeRepo, screens);
    calculator = CalculatorController(instruments, prefs);
  }

  final Database db;
  final CalcPrefs? prefs;
  final ScreenshotStore screens;
  final ExportService export;
  final SettingsRepo settings;
  final TradeRepo tradeRepo;
  late final InstrumentsController instruments;
  late final ChecklistController checklist;
  late final JournalController journal;
  late final CalculatorController calculator;

  Future<void> loadAll() async {
    await instruments.load();
    await checklist.load();
    await journal.load();
  }
}
