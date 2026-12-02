; Inno Setup 6. Версия: iscc /DMyAppVersion=1.0.0 installer\setup.iss
#ifndef MyAppVersion
  #define MyAppVersion "1.0.0"
#endif

[Setup]
AppId={{77E14F86-AD1D-4783-ACBB-89359FC5E4C7}
AppName=Профили ПК
AppVersion={#MyAppVersion}
AppPublisher=Профили ПК
DefaultDirName={autopf}\ProfiliPK
DefaultGroupName=Профили ПК
PrivilegesRequired=lowest
OutputDir=output
OutputBaseFilename=ProfiliPK-setup
SetupIconFile=..\assets\icon\app_icon.ico
UninstallDisplayIcon={app}\profili_pk.exe
; Закрыть запущенную программу (в трее) при установке/удалении
AppMutex=ProfiliPKSingleInstance
CloseApplications=yes
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesInstallIn64BitMode=x64compatible

[Languages]
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"

[Tasks]
Name: "desktopicon"; Description: "Создать ярлык на рабочем столе"; GroupDescription: "Ярлыки:"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{userprograms}\Профили ПК"; Filename: "{app}\profili_pk.exe"
Name: "{userdesktop}\Профили ПК"; Filename: "{app}\profili_pk.exe"; Tasks: desktopicon

[UninstallRun]
; Сначала мягкое закрытие (программа сама вернёт профиль), затем принудительное
Filename: "{sys}\taskkill.exe"; Parameters: "/IM profili_pk.exe"; Flags: runhidden; RunOnceId: "CloseProfiliPK"
; Пауза ~5 с: программа успевает откатить профиль до принудительного завершения
Filename: "{sys}\cmd.exe"; Parameters: "/c ping -n 6 127.0.0.1 >nul"; Flags: runhidden; RunOnceId: "WaitProfiliPK"
Filename: "{sys}\taskkill.exe"; Parameters: "/F /IM profili_pk.exe"; Flags: runhidden; RunOnceId: "KillProfiliPK"

[Run]
Filename: "{app}\profili_pk.exe"; Description: "Запустить Профили ПК"; Flags: nowait postinstall

; Папку %APPDATA%\ProfiliPK (профили пользователя) удаление НЕ трогает: секции [UninstallDelete] нет.

[Code]
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  // Только своё значение автозапуска; остальное в Run не трогаем.
  if CurUninstallStep = usUninstall then
    RegDeleteValue(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Run', 'ProfiliPK');
end;
