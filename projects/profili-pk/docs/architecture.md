# Архитектура — Профили ПК

**Коротко для Дамира:** программа запоминает, как было, делает профиль и после выхода из игры возвращает всё обратно. Используем только обычные функции Windows, права администратора не нужны. Если программа упадёт, при следующем запуске она сама предложит всё вернуть.

## Стек
- Flutter 3.50.1 (закреплён в CI), Dart, `material_ui`. Состояние: `ChangeNotifier`, без лишних пакетов.
- Вызовы Windows: `win32` + `ffi` из Dart. Звук: ~150 строк C++ в `windows/runner/` через MethodChannel (это COM, на Dart получается громоздко).
- Трей, окно, автозапуск, один экземпляр, установщик: те же подходы, что в `chistka-pk` (`tray_service.dart`, `single_instance.dart`, `win_registry.dart`, `installer/setup.iss` с `PrivilegesRequired=lowest`).
- Отвергнуто: nircmd/SoundVolumeView (чужой exe в установщике, антивирусы часто на него ругаются, лицензия разрешает только бесплатное распространение без изменений, а это лишняя зависимость); `hotkey_manager` 0.4 (нужен Dart 3.14+, новое ядро nativeapi) и 0.2.3 (не обновлялся с 2024); PowerShell-скрипты (медленно, мигает консоль).

## Действия: применить → откатить (всё без админа)
| Действие | Применить | Откат | Риски |
|---|---|---|---|
| Разрешение + Гц | `EnumDisplayDevicesW` (выбор монитора) → `EnumDisplaySettingsW(ENUM_CURRENT_SETTINGS)` (снимок) → `ChangeDisplaySettingsExW(dev, dm, CDS_TEST)` → если `DISP_CHANGE_SUCCESSFUL`, то `ChangeDisplaySettingsExW(dev, dm, 0)`. Без `CDS_UPDATEREGISTRY`: изменение временное | `ChangeDisplaySettingsExW(dev, NULL, NULL, 0)` возвращает режим из реестра; если не помогло, ставим режим из снимка | Имя `\\.\DISPLAYn` может смениться после обновления драйвера, поэтому храним ещё имя монитора, а если монитор не найден, пропускаем. Игра в эксклюзивном полноэкранном режиме сама меняет режим. После перезагрузки старый режим возвращается сам |
| Схема питания | `PowerGetActiveScheme` (снимок GUID) → `PowerSetActiveScheme(GUID)` (powrprof.dll). Список схем в настройках берём из `powercfg /list` (по GUID) | `PowerSetActiveScheme(старый GUID)` | На ноутбуках с Modern Standby схемы «Высокая производительность» может не быть: тогда выбираем из имеющихся, новую схему не создаём. Ползунок «режим питания» Win11 (overlay) не трогаем, у него нет документированного API |
| Закрыть программы | В профиле лежит список exe (путь, аргументы задаёт пользователь). Snapshot процессов, `EnumWindows` + `GetWindowThreadProcessId` → `PostMessageW(WM_CLOSE)` видимым окнам, ждём до 10 с | Запускаем снова **только те, что закрыли мы**: `ShellExecuteW(путь, аргументы из профиля)` | Программы из трея (Discord, Steam) на WM_CLOSE часто просто прячутся. Флаг «принудительно» (`TerminateProcess`) выключен по умолчанию, включается отдельно для каждой программы с предупреждением. Системные процессы и сама игра в выбор не попадают. Командную строку чужого процесса не читаем (нужен недокументированный PEB) |
| Приоритет игры | `OpenProcess(PROCESS_SET_INFORMATION\|QUERY_LIMITED)` → `SetPriorityClass(HIGH_PRIORITY_CLASS)`. Максимум HIGH, REALTIME никогда | `NORMAL_PRIORITY_CLASS`, если процесс ещё жив; иначе ничего не делаем | Защищённые античитом процессы (EAC/BattlEye/Vanguard) вернут отказ в доступе: пишем «не удалось» и не повторяем. Бана от этого не бывает (так делает Process Lasso), но **по умолчанию выключено**, это флажок в профиле |
| Не беспокоить / Режим игры | Публичного API нет ни в Win10, ни в Win11 (есть только WNF и реестр, а это хаки, бриф их запрещает). Делаем подсказку: кнопка «Настроить один раз» открывает `ms-settings:notifications` (Win11, правило «Во время игры») / `ms-settings:quiethours` (Win10) и `ms-settings:gaming-gamemode`. Во время профиля ничего не переключаем | Не нужен | Честно пишем в интерфейсе, что включает сама Windows |
| Звук | C++: `IMMDeviceEnumerator` (список устройств вывода: id + `PKEY_Device_FriendlyName`), `GetDefaultAudioEndpoint` (снимок) → `IPolicyConfig::SetDefaultEndpoint(id, eConsole)` и `(id, eMultimedia)`. Громкость: `IAudioEndpointVolume::Get/SetMasterVolumeLevelScalar`, `Get/SetMute` | Возвращаем сохранённый id устройства, громкость и mute | `IPolicyConfig` не документирован, но стабилен с Win7 (на нём SoundSwitch и EarTrumpet). Если сломается, показываем ошибку и кнопку `ms-settings:sound`. Если наушники отключили, откат устройства пропускаем с сообщением. Храним id, а не имя |
| Запуск игры | Один путь для всего, `ShellExecuteW(open)`: exe (рабочая папка = папка exe), `.lnk`, `steam://rungameid/<id>`, `com.epicgames.launcher://apps/<id>?action=launch&silent=true` | Не нужен | Для ярлыков и ссылок обязательно поле «процесс игры» (exe выбирается через диалог файла) |
| Выход из игры | Раз в 2 с: `CreateToolhelp32Snapshot` + `QueryFullProcessImageNameW`, ищем совпадение по exe (или папке игры). Состояния: ждём старта (тайм-аут 3 мин) → идёт игра → 2 пропуска подряд (около 4 с, переживаем перезапуск через лаунчер) → откат | — | Опрос только читает данные и для античитов безопасен. Код процессов взять из `chistka-pk/lib/platform/proc_ffi.dart` |
| Горячие клавиши | Свой код: отдельный isolate, `RegisterHotKey(NULL, id, MOD_*\|MOD_NOREPEAT, vk)` + цикл `GetMessageW` (WM_HOTKEY) → SendPort. Остановка: `PostThreadMessageW(tid, WM_QUIT)` | `UnregisterHotKey` | Если сочетание занято (`RegisterHotKey` вернул false), показываем ошибку в настройках |
| Трей / автозапуск | `tray_manager`: меню из профилей, «Вернуть всё», «Открыть», «Выход». Автозапуск: `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`, значение `ProfiliPK` = `"путь" --tray`. Это обычная настройка, не твик | Удаляем своё значение (и в деинсталляторе) | — |

## Восстановление после сбоя
- Папка `%APPDATA%\ProfiliPK\`: `profiles.json` (профили) и `session.json` (журнал активного профиля). Запись атомарная: `*.tmp`, потом rename.
- Перед каждым действием в журнал пишется `{action, before: снимок, status: applying}`, после применения `status: applied`. Откат идёт в обратном порядке, после каждого шага `reverted`. Когда всё откачено, `session.json` удаляется.
- При старте, если есть `session.json`, спрашиваем: «Профиль „X“ не был отменён. Вернуть как было?» → Да (откат по журналу) / Нет (забыть). Откат идемпотентный: если и так уже как было, ничего не делаем.
- Активен только один профиль. Новый профиль сначала откатывает текущий. «Выход» из трея тоже сначала откатывает.
- Порядок применения: питание → закрыть программы → экран → звук → запуск → приоритет (когда появится процесс). Откат строго в обратном порядке, программы перезапускаются последними.

## Структура кода
```
lib/models/    profile.dart, action_config.dart (sealed-классы действий), snapshot.dart; JSON туда и обратно, чистый Dart
lib/actions/   action.dart: abstract ProfileAction { Future<Snapshot> capture(); Future<void> apply(); Future<void> revert(Snapshot s); }
               display_ / power_ / close_apps_ / priority_ / audio_ / launch_ / dnd_hint_action.dart
lib/engine/    profile_runner.dart (порядок, журнал, ошибки), journal.dart, game_watcher.dart (таймер через Clock)
lib/platform/  интерфейсы DisplayApi, PowerApi, ProcessApi, AudioApi, ShellApi, HotkeyApi, AutostartApi
               windows/ (win32/ffi + MethodChannel 'profili/audio'), fake/ (заглушки для тестов)
lib/state/     app_controller.dart (ChangeNotifier)
lib/ui/        плитки профилей, редактор профиля, настройки
windows/runner/audio_switcher.cpp (+ регистрация канала в flutter_window.cpp, строка в CMakeLists.txt)
```
- Тесты (`flutter test` на Linux) работают только с `fake/`: порядок применения и отката, журнал и восстановление, автомат game_watcher на фальшивом списке процессов и часах, JSON туда и обратно. `windows/` в тестах не импортируется. `win32` на Linux компилируется, падает только при вызове.
- C++ и exe проверяются только в GitHub Actions на windows (`profili-pk.yml`), туда добавить шаг Inno Setup по образцу `chistka-pk.yml`.

## Пакеты (pubspec)
`ffi: ^2.1.0`, `win32: ^5.15.0` (есть 6.x, но там ломающие изменения API; переход только если этого потребует `pub get`), `window_manager: ^0.5.0`, `tray_manager: ^0.5.2` (обе версии проверены в chistka-pk на Flutter 3.50.1; 0.8+ переехал на nativeapi), `file_selector: ^1.0.3` (выбор exe/lnk), `path: ^1.9.0`. Больше ничего не нужно.

## Риски и цена
- Деньги: 0 ₽, сервера нет. Exe без подписи, поэтому SmartScreen один раз предупредит («Подробнее → Выполнить»).
- Хрупкие места: `IPolicyConfig` (недокументированный), имена мониторов, программы из трея не закрываются мягко, игры через лаунчер (нужен точный exe игры).
- **НЕ делаем:** твики реестра (Game Mode, DND, WNF, «оптимизации» сети и ЦП), остановку служб, «очистку RAM», timer resolution, overlay питания Win11, REALTIME-приоритет, kill по умолчанию, инъекции и чтение памяти игр, повышение прав до админа, автопоиск библиотек Steam/Epic (может быть позже).

## Задачи разработчикам (по порядку)
1. Модели + JSON, интерфейсы `platform/`, заглушки `fake/`, `ProfileRunner` с журналом, тесты движка.
2. Windows-реализации: питание, экран (с `CDS_TEST`), процессы и закрытие программ, приоритет, запуск через `ShellExecuteW` + `game_watcher`.
3. `audio_switcher.cpp` + канал `profili/audio` (устройства, по умолчанию, громкость, mute).
4. Горячие клавиши (isolate + `RegisterHotKey`), трей, автозапуск HKCU\Run, один экземпляр, диалог восстановления при старте.
5. UI: плитки профилей (свой дизайн), редактор действий, подсказка про «Не беспокоить».
6. CI: сборка exe + `installer/setup.iss` (`PrivilegesRequired=lowest`, удаление значения Run при деинсталляции), `ci_status.py`.
