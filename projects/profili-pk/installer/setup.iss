; Inno Setup 6. Версия: iscc /DMyAppVersion=1.5.1 installer\setup.iss
#ifndef MyAppVersion
  #define MyAppVersion "1.5.1"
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
; AppMutex не ставим: Inno проверяет его до [Code]/[UninstallRun] и просит закрыть вручную.
; Запущенную программу закрывает `profili_pk.exe --quit` в [Code] (сама вернёт профиль).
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
; Запасной вариант, если --quit не сработал
Filename: "{sys}\taskkill.exe"; Parameters: "/F /IM profili_pk.exe"; Flags: runhidden; RunOnceId: "KillProfiliPK"

[Run]
Filename: "{app}\profili_pk.exe"; Description: "Запустить Профили ПК"; Flags: nowait postinstall skipifsilent
; Тихое обновление из программы (/SILENT): запустить программу после установки.
Filename: "{app}\profili_pk.exe"; Flags: nowait; Check: WizardSilent

; Папку %APPDATA%\ProfiliPK (профили пользователя) удаление НЕ трогает: секции [UninstallDelete] нет.

[Code]
// Мягкий выход запущенной программы: сама вернёт профиль и закроется (до 60 с).
procedure QuitRunningApp;
var
  exe: String;
  rc: Integer;
begin
  exe := ExpandConstant('{app}\profili_pk.exe');
  if FileExists(exe) then
    Exec(exe, '--quit', '', SW_HIDE, ewWaitUntilTerminated, rc);
end;

function InitializeUninstall: Boolean;
begin
  QuitRunningApp;
  Result := True;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  QuitRunningApp;
  Result := '';
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  // Только своё значение автозапуска; остальное в Run не трогаем.
  if CurUninstallStep = usUninstall then
    RegDeleteValue(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Run', 'ProfiliPK');
end;
