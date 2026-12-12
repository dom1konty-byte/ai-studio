# Архитектура — Damir Trade

**Решение простыми словами:** обычное Flutter-приложение, всё хранится на телефоне в базе SQLite (sqflite), без интернета. Расчёт лота, сессий и статистики живёт в отдельной «чистой» папке без Flutter: его легко проверить тестами на примерах с известными ответами. Ни одного сервера, ни одной платной услуги.

## 1. Стек и структура
- **Flutter + Dart**, Android + iOS (sideload). Тёмная тема Material 3.
- **Состояние:** встроенные `ChangeNotifier` + `ListenableBuilder`, без пакетов. Контроллеры создаются в `main.dart` и передаются в экраны через конструктор. Отвергнуто: Riverpod/Bloc (лишняя сложность для 8 экранов), provider (не нужен при 4 контроллерах).
- **Навигация:** `NavigationBar` из 4 вкладок (Чек-лист / Калькулятор / Дневник / Статистика) + `IndexedStack` (вкладки не теряют ввод). Настройки — шестерёнка в AppBar → `Navigator.push`. Форма сделки — `Navigator.push`. Отвергнуто: go_router (не нужен без веба/ссылок).

```
lib/
  main.dart            открыть БД, создать репозитории и контроллеры, runApp
  app.dart             тема, NavigationBar, IndexedStack
  models/              Instrument, Trade, ChecklistItem, SessionBounds, enums (Direction, Zone, Result, Session, Violation)
  logic/               ЧИСТЫЙ Dart, без import 'package:flutter'
    lot_calculator.dart   checklist_logic.dart   session_logic.dart   stats.dart   csv_builder.dart
  data/
    db.dart (открытие + миграции)  instrument_repo.dart  checklist_repo.dart  trade_repo.dart
    settings_repo.dart  prefs.dart (shared_preferences)  screenshot_store.dart  export_service.dart
  state/               checklist_controller, calculator_controller, journal_controller, stats_controller
  ui/  checklist/ calculator/ journal/ (list, trade_form) stats/ settings/ (instruments, checklist_editor, sessions, export) widgets/
test/  logic/ (без БД)  data/ (sqflite_common_ffi в памяти)
```
Слои: экран → контроллер → репозиторий/logic → sqflite. Экран никогда не считает и не ходит в БД сам.

## 2. Расчёт лота (главное, деньги)
**Модель `Instrument`:** `symbol`, `contractSize` (единиц базового актива в 1 лоте), `pointSize` (сколько цены = 1 «пункт» в UI), `quoteCurrency`, `rateMode` (`none` — котировка в USD; `multiply` — курс вида XXXUSD, напр. EURUSD; `divide` — курс вида USDXXX, напр. USDJPY), `lastRate` (последний введённый курс), `minLot`, `lotStep`, `priceDigits`.

**Что такое «пункт» в UI** (подпись всегда видна рядом с полем: «1 п. = 0.0001»):
| Инструмент | 1 пункт = | Примечание |
|---|---|---|
| EURUSD, GBPUSD | 0.0001 (pip) | НЕ «пипетка» 0.00001 из MT5 — иначе ошибка ×10 |
| Пары с JPY | 0.01 (pip) | |
| XAUUSD | 0.01 $ цены | как «point» в MT5 (решение Дамира) |
| NAS100, GER40 | 1.0 пункт индекса | |

**Формулы** (`logic/lot_calculator.dart`, вход/выход — простые классы):
1. `riskUsd = balance × riskPct / 100` (или сумма $ напрямую).
2. Стоп: если задан SL ценой → `stopPrice = |entry − SL|`; если пунктами → `stopPrice = points × pointSize`, `SL = entry ∓ stopPrice` (buy −, sell +). `stopPoints = stopPrice / pointSize`.
3. Проверка: buy требует SL < entry, sell — SL > entry, stop > 0, курс > 0; иначе ошибка, лот не показываем.
4. Перевод валюты котировки в USD: `none` → ×1; `multiply` → ×rate; `divide` → ÷rate. Для USDxxx (USDJPY) курс в UI подставляется из цены входа, можно править.
5. `pointValueUsd (1 п. на 1 лот) = pointSize × contractSize → в USD`. Показывать в UI — сверка со спецификацией брокера.
6. `lossPerLotUsd = stopPrice × contractSize → в USD`.
7. `steps = floor(riskUsd / lossPerLotUsd / lotStep + 1e-9)`; `lot = steps × lotStep`, округлить до знаков lotStep. (1e-9 — защита от ошибок дробей: 0.4999999 не должно стать 0.49.)
8. Если `lot < minLot` → лот 0, предупреждение: «Лот меньше минимального {minLot}. При {minLot} риск = {minLot×lossPerLotUsd}$ ({%})». Округлять ВВЕРХ нельзя никогда.
9. `actualRiskUsd = lot × lossPerLotUsd` (всегда ≤ riskUsd).
10. `TP1 = entry + 5×stopPrice` (buy) / `entry − 5×stopPrice` (sell), округлить до `priceDigits`. Напоминание «На TP1 закрыть 50% и перевести стоп в БУ». TP2 — свободное поле.

**Пресеты** (все поля редактируемы; у индексов зависит от брокера — подсказка «сверь со спецификацией в MT5»):
| Символ | contract | пункт | валюта / курс | minLot / step | знаки |
|---|---|---|---|---|---|
| XAUUSD | 100 oz | 0.01 | USD | 0.01 / 0.01 | 2 |
| NAS100 | 1 (у брокеров бывает 1, 10, 20) | 1.0 | USD | 0.01 / 0.01 (бывает 0.1) | 2 |
| GER40 | 1 | 1.0 | EUR, ×EURUSD вручную | 0.01 / 0.01 (бывает 0.1) | 2 |
| EURUSD, GBPUSD | 100000 | 0.0001 | USD | 0.01 / 0.01 | 5 |
| USDJPY (доп. пресет) | 100000 | 0.01 | JPY, ÷USDJPY (= цена входа) | 0.01 / 0.01 | 3 |
Свои пары с JPY (GBPJPY и т.п.): JPY, `divide`, курс USDJPY вводится вручную.

**Тест-примеры** (обязательны в `test/logic/lot_calculator_test.dart`):
| # | Инструмент | Ввод | stop | Убыток на 1 лот | Лот | Факт. риск | TP1 |
|---|---|---|---|---|---|---|---|
| 1 | XAUUSD buy | 10 000$, 1%; 2650.00 / SL 2645.00 | 500 п. | 500$ | 0.20 | 100.00$ | 2675.00 |
| 2 | XAUUSD sell | 5 000$, 1%; 2650.00 / SL 2653.70 | 370 п. | 370$ | 0.13 | 48.10$ | 2631.50 |
| 3 | XAUUSD buy, стоп в пунктах | 10 000$, сумма 75$; 2650.00, стоп 300 п. → SL 2647.00 | 300 п. | 300$ | 0.25 | 75.00$ | 2665.00 |
| 4 | NAS100 buy (contract 1) | 10 000$, 1%; 20000.0 / SL 19962.5 | 37.5 п. | 37.50$ | 2.66 | 99.75$ | 20187.5 |
| 5 | GER40 sell, EURUSD 1.08 | 10 000$, 1%; 19000.0 / SL 19040.0 | 40 п. | 40€ = 43.20$ | 2.31 | 99.79$ | 18800.0 |
| 6 | EURUSD buy | 10 000$, 1%; 1.08500 / SL 1.08300 | 20 п. | 200$ | 0.50 | 100.00$ | 1.09500 |
| 7 | GBPUSD sell, стоп в пунктах | 3 000$, 2%; 1.27000, стоп 15 п. → SL 1.27150 | 15 п. | 150$ | 0.40 | 60.00$ | 1.26250 |
| 8 | USDJPY sell, курс = вход | 10 000$, 1%; 151.200 / SL 151.700 | 50 п. | 50 000¥ ÷151.2 = 330.69$ | 0.30 | 99.21$ | 148.700 |
| 9 | EURUSD, лот < minLot | 500$, 1% (5$); стоп 60 п. | 60 п. | 600$ | 0 + предупреждение «при 0.01 риск 6.00$ (1.2%)» | — | — |
| 10 | Ошибка | buy, SL 2655 > вход 2650 | — | — | ошибка «SL должен быть ниже входа» | — | — |

## 3. База данных (sqflite, файл `damir_trade.db`)
- `instruments(id PK, symbol TEXT UNIQUE, contract_size REAL, point_size REAL, quote_currency TEXT, rate_mode TEXT, last_rate REAL, min_lot REAL, lot_step REAL, price_digits INT, is_preset INT, sort_order INT, archived INT)`
- `checklist_items(id PK, text TEXT, sort_order INT, enabled INT)`
- `trades(id PK, opened_at TEXT /*ISO UTC*/, instrument_id INT, symbol TEXT /*копия на момент сделки*/, direction TEXT, zone TEXT, choch INT, rr REAL, result TEXT /*tp1,tp2,be,sl,partial*/, plan_followed INT, violations TEXT /*коды через запятую*/, session TEXT, session_manual INT, lot REAL NULL, risk_usd REAL NULL, screenshot TEXT NULL /*только имя файла*/, note TEXT, created_at TEXT, updated_at TEXT)`; индекс по `opened_at`.
- `settings(key TEXT PK, value TEXT)` — границы сессий (`asia_start=05:00` …), будущие настройки.
- **Миграции:** `openDatabase(version: N, onCreate, onUpgrade)`. v1 = создание таблиц + пресеты + чек-лист по ТЗ + сессии по умолчанию. Дальше только `if (oldVersion < 2) {...}`, `if (oldVersion < 3) {...}` по шагам; старые шаги не менять. Тест: открыть БД v1 → поднять до текущей → данные целы.
- `shared_preferences` — только последние вводы калькулятора (баланс, риск %, инструмент). Галочки чек-листа — в памяти (сброс кнопкой и после «Вход разрешён»).
- Чек-лист: `canEnter = есть включённые пункты && все отмечены`; `missing` = неотмеченные в порядке списка. Пустой список → кнопка неактивна, «Чек-лист пуст».

## 4. Сессии и статистика
- **Сессии:** время входа хранится в UTC; для сессии и группировки по дням/неделям берём **UTC+5 фиксированно** (`utc.add(5h)`), не часовой пояс телефона (Казахстан без перехода на летнее время). Границы — минуты от полуночи. Попадание: если `start < end` → `start ≤ m < end`; если `start > end` (через полночь) → `m ≥ start || m < end`. Проверка по порядку Азия → Лондон → Нью-Йорк, иначе «Вне сессии». Проверки: 01:30→NY, 02:00→Вне, 04:59→Вне, 05:00→Азия, 12:00→Лондон, 17:00→NY, 23:59→NY. Ручная правка ставит `session_manual=1` и больше не пересчитывается.
- **Статистика** (`logic/stats.dart`, на вход — список Trade):
  - win: TP1, TP2, «частично» с rr > 0; loss: SL и «частично» с rr < 0; BE и «частично» с rr = 0 — отдельно, в винрейт не входят.
  - `winrate = win / (win + loss)`; знаменатель 0 → «—».
  - `avgRR = среднее rr по всем сделкам среза` (SL обычно −1, BE 0).
  - `% по плану = plan_followed / все сделки`.
  - Срезы: `groupBy(key)` — неделя ISO (пн, по дате UTC+5), месяц, символ, зона, сессия. Графики: накопленный RR по порядку сделок (линия), % по плану по неделям (столбцы).

## 5. Пакеты (все с iOS)
`sqflite`, `shared_preferences`, `image_picker`, `fl_chart`, `intl`, `path_provider`, `path`, `share_plus`; dev: `sqflite_common_ffi` (тесты БД на компьютере). CSV пишем сами (экранирование кавычек, разделитель `;`/`,` — выбрать `,` + UTF-8 BOM для Excel), без csv-пакета.
- **Скрин:** `image_picker` (галерея, `maxWidth 2000`, `imageQuality 85`) → копия в `<documents>/screens/<id>_<время>.jpg`; в БД — **только имя файла**, полный путь собирается при показе (на iOS путь к папке приложения меняется после переустановки). Удаление сделки удаляет файл.
- iOS: в `Info.plist` — `NSPhotoLibraryUsageDescription`. Экспорт: файл во временную папку → `SharePlus` (сохранить/отправить).

## 6. Риски и цена
- Деньги: 0. Интернет не нужен.
- Главный риск — неверные параметры инструмента у брокера (NAS100/GER40). Защита: показ «1 п. на 1 лот = X$» для сверки с MT5, подсказка в пресетах, округление только вниз.
- Потеря данных при удалении приложения (облака нет до v2) — экспорт CSV как ручной бэкап.

## 7. Модули для тестов
1. `logic/lot_calculator` — все 10 примеров выше + курс 0/пустой, lotStep 0.1.
2. `logic/checklist_logic` — все отмечены / часть / пусто / выключенные пункты не считаются.
3. `logic/session_logic` — границы и полночь (список выше), неделя по UTC+5.
4. `logic/stats` — винрейт с BE и «частично», avgRR, % по плану, пустой список, срезы.
5. `logic/csv_builder` — все поля, запятые/кавычки/переносы в заметке.
6. `data/` — миграции, сохранение/чтение сделки, пресеты после первого запуска.

## Задачи для разработчиков (по порядку)
1. Каркас: проект, тема, NavigationBar + IndexedStack, папки как выше.
2. `logic/lot_calculator` + тесты (10 примеров) — до любого UI.
3. БД v1 (таблицы, пресеты, чек-лист, сессии) + репозитории + тесты.
4. Чек-лист + редактор чек-листа.
5. Калькулятор (оба режима стопа, курс, предупреждения, TP1) + настройки инструментов.
6. Дневник: список, форма сделки, скрин, авто-сессия + настройки сессий.
7. Статистика (срезы, 2 графика) + экспорт CSV.
8. Info.plist, сборка APK/.ipa, `flutter analyze`/`flutter test` чисто.

## Решения Дамира (ТЗ ✅)
- Название: **Disciplo**.
- Пункт XAUUSD = 0.01 (как MT5).
- Размер контракта индексов — редактируемый в Настройках, подсказка «сверь со спецификацией в MT5», показ «1 п. на 1 лот = X$».
