# Бриф — Авто-установщик

## Что это
Программа для Windows (Flutter desktop, .exe). После переустановки Windows ставит все нужные программы в один клик, без ручного поиска и кликанья «Далее».

## Для кого
Для Дамира (владелец). Личный инструмент, не для магазина.

## Главное действие
Открыл программу → отметил группы/программы галочками (или «Установить всё») → нажал кнопку → программа сама тихо скачала и поставила софт.

## Как ставим
- Основной движок — **winget** (встроенный в Windows 10/11 менеджер пакетов). Ставим по `PackageIdentifier` в тихом режиме (`winget install --silent --accept-package-agreements --accept-source-agreements`).
- Второй источник — **прямая ссылка / GitHub Releases** для софта, которого нет в winget: программа скачивает установщик по URL и запускает тихую установку. Нужно для FluentPatcher и будущих добавлений.
- Зависимости (VCRedist, VCLibs, WindowsAppRuntime и т.п.) winget доставляет сам — в список не включаем.

## Список программ (по группам)

### 🌐 Браузеры
- Helium — `ImputNet.Helium`

### 🎮 Игры
- Steam — `Valve.Steam`
- FACEIT Client — `FACEITLTD.FACEITClient`
- FACEIT Anticheat — `FACEITLTD.FACEITAC`

### 💻 Разработка
- VS Code — `Microsoft.VisualStudioCode`
- Git — `Git.Git`
- GitHub CLI — `GitHub.cli`
- Node.js LTS — `OpenJS.NodeJS.LTS`
- Python 3.12 — `Python.Python.3.12`
- Python Launcher — `Python.Launcher`
- uv — `astral-sh.uv`
- OpenJDK 17 — `Microsoft.OpenJDK.17`
- Unity Hub — `Unity.UnityHub`
- Unity 2020 — `Unity.Unity.2020`
- Unity CLI — `Unity.CLI`

### 🤖 ИИ
- Claude — `Anthropic.Claude`
- ChatGPT — `OpenAI.ChatGPT`

### 📈 Трейдинг
- TradingView — `TradingView.TradingViewDesktop`

### 🛠 Утилиты
- 7-Zip — `7zip.7zip`
- Lightshot — `Skillbrains.Lightshot`
- DeskPins — `EliasFotinis.DeskPins`
- Mem Reduct — `Henry++.MemReduct`
- Windhawk — `RamenSoftware.Windhawk`
- Winhance — `memstechtips.Winhance`
- UniGetUI — `Devolutions.UniGetUI`
- Bonjour (для AltStore/iPhone) — `Apple.Bonjour`

### 🔗 Только с GitHub (прямая ссылка, не в winget)
- FluentPatcher — ссылку на релиз уточнить (GitHub Releases, `.exe`/`.msi`).

## Что НЕ делаем
- Не храним сами установщики (.exe) — только названия/ссылки, свежие версии качает winget.
- Не включаем системные зависимости (ставятся сами).
- Без облака, аккаунтов, продажи — локальная программа.

## Открытые вопросы для этапа ТЗ
1. Точный URL релиза FluentPatcher.
2. Нужно ли сохранять/редактировать список внутри программы (добавлять свои программы через UI) или список зашит + файл конфигурации.
3. Прогресс установки: общий индикатор или по каждой программе.
