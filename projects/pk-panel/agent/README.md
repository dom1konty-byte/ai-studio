# Агент ПК-панели (Windows, C# / .NET 10)

- Сборка и тесты (работает и на Linux): `cd agent && dotnet build PkPanelAgent.sln && dotnet test tests/Agent.Core.Tests`.
- `src/Agent.Core` — протокол, белый список действий, PIN/токены/HMAC, лимиты, фильтр сети, проверка tiles.json. Без Windows API.
- `src/Agent.Win` — трей (WinForms), Kestrel wss, UDP-поиск, датчики, звук, питание, запуск плиток через explorer, окно настроек плиток.
- `tests/Agent.Core.Tests` — xUnit, проверки безопасности и обходов.
- Exe: `dotnet publish src/Agent.Win -c Release -r win-x64 --self-contained -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -o publish` (только на Windows).
- Установщик: `installer/setup.iss` (Inno Setup 6, `iscc /DAppVersion=1.0.0 /DPublishDir=..\publish setup.iss`); `PawnIO_setup.exe` положить рядом с `setup.iss`.
- Файлы агента на ПК: `%APPDATA%\PkPanel` (tiles.json, devices.json, settings.json, cert.pfx, agent.log, crash.log). `PkPanelAgent.exe --quit` закрывает работающий агент.
