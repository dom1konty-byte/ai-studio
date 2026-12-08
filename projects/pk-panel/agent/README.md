# Агент ПК-панели (Windows, C# / .NET 10)

- Сборка и тесты (работает и на Linux): `cd agent && dotnet build PkPanelAgent.sln && dotnet test tests/Agent.Core.Tests`.
- `src/Agent.Core` — протокол, белый список действий, PIN/токены/HMAC, лимиты, фильтр сети, проверка tiles.json. Без Windows API.
- `src/Agent.Win` — трей (WinForms), Kestrel wss, UDP-поиск, датчики, звук, питание, запуск плиток через explorer, окно настроек плиток.
- `tests/Agent.Core.Tests` — xUnit, проверки безопасности и обходов.
- Exe: `dotnet publish src/Agent.Win -c Release -r win-x64 --self-contained -o publish` (без single-file и самораспаковки; только на Windows).
- Установщик: `installer/setup.iss` (Inno Setup 6, `iscc /DAppVersion=1.0.0 /DPublishDir=..\publish setup.iss`); `PawnIO_setup.exe` CI кладёт рядом с `setup.iss` сам (SHA-256 + подпись Valid, см. architecture.md).
- Файлы агента на ПК: `%ProgramData%\PkPanel` (tiles.json, devices.json, settings.json, cert.pfx, agent.log, crash.log). `PkPanelAgent.exe --quit` закрывает работающий агент.

- Новое в 1.1: «Что играет» (WinRT, TFM `net10.0-windows10.0.19041.0`), «Студия» (`gh api` + сессии Claude Code), `available` у плиток, автообновление, иконки 128 px из оболочки и обложки Steam до 256 px. Протокол — `docs/architecture.md`, раздел «Уточнения протокола».
- Для «Студии» на ПК нужен GitHub CLI в Program Files (`winget install GitHub.cli`) и `gh auth login`. Для автообновления релиз `pk-panel-agent-vX.Y.Z` должен содержать `setup.exe` и `setup.exe.sha256`.

- Сборка 2026-12-08: свежий релиз по просьбе Дамира (QR-сопряжение, PawnIO в установщике).
