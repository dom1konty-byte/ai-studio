import 'models.dart';

/// Встроенный список (docs/brief.md). Порядок групп — как в брифе.
const _data = <String, List<(String, String)>>{
  '🌐 Браузеры': [
    ('Helium', 'ImputNet.Helium'),
  ],
  '🎮 Игры': [
    ('Steam', 'Valve.Steam'),
    ('FACEIT Client', 'FACEITLTD.FACEITClient'),
    ('FACEIT Anticheat', 'FACEITLTD.FACEITAC'),
    ('Discord', 'Discord.Discord'),
  ],
  '💻 Разработка': [
    ('VS Code', 'Microsoft.VisualStudioCode'),
    ('Git', 'Git.Git'),
    ('GitHub CLI', 'GitHub.cli'),
    ('Node.js LTS', 'OpenJS.NodeJS.LTS'),
    ('Python 3.12', 'Python.Python.3.12'),
    ('Python Launcher', 'Python.Launcher'),
    ('uv', 'astral-sh.uv'),
    ('OpenJDK 17', 'Microsoft.OpenJDK.17'),
    ('Unity Hub', 'Unity.UnityHub'),
    ('Unity 2020', 'Unity.Unity.2020'),
    ('Unity CLI', 'Unity.CLI'),
  ],
  '🤖 ИИ': [
    ('Claude', 'Anthropic.Claude'),
    ('ChatGPT', 'OpenAI.ChatGPT'),
  ],
  '📈 Трейдинг': [
    ('TradingView', 'TradingView.TradingViewDesktop'),
  ],
  '🛠 Утилиты': [
    ('7-Zip', '7zip.7zip'),
    ('Lightshot', 'Skillbrains.Lightshot'),
    ('DeskPins', 'EliasFotinis.DeskPins'),
    ('Mem Reduct', 'Henry++.MemReduct'),
    ('Windhawk', 'RamenSoftware.Windhawk'),
    ('Winhance', 'memstechtips.Winhance'),
    ('UniGetUI', 'Devolutions.UniGetUI'),
    ('Geek Uninstaller', 'GeekUninstaller.GeekUninstaller'),
    ('Bonjour (для AltStore/iPhone)', 'Apple.Bonjour'),
  ],
};

final List<Program> catalog = [
  for (final e in _data.entries)
    for (final (name, id) in e.value)
      Program(name: name, group: e.key, source: Source.winget, wingetId: id),
  // Нет в winget — последний релиз с GitHub (установщик NSIS).
  const Program(
    name: 'Island',
    group: _github,
    source: Source.github,
    url: 'https://github.com/exuupery/island',
    assetMask: '*x64-setup.exe',
  ),
  // Установщик Inno Setup (ставит в профиль пользователя).
  const Program(
    name: 'FluentSwitcher',
    group: _github,
    source: Source.github,
    url: 'https://github.com/DmitryN71/FluentSwitcher',
    assetMask: 'FluentSwitcher-*-setup.exe',
  ),
  // Ставим .msi из релиза (тихо через msiexec).
  const Program(
    name: 'RustDesk',
    group: _github,
    source: Source.github,
    url: 'https://github.com/rustdesk/rustdesk',
    assetMask: 'rustdesk-*-x86_64.msi',
  ),
  // Клиент Telegram (Inno Setup); релизы — beta, берётся свежий пред-релиз.
  const Program(
    name: 'MawGram',
    group: _github,
    source: Source.github,
    url: 'https://github.com/mawwki/MawGram',
    assetMask: 'MawGram-setup-x64.exe',
  ),
];

/// Названия групп встроенного списка по порядку.
const _github = '🔗 С GitHub';

final List<String> catalogGroups = [..._data.keys, _github];
