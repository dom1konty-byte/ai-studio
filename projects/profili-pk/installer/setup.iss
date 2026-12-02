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
; Закрытие запущенной программы (в трее): profili_pk.exe --quit в [Code]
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

; (AppMutex не ставим: Inno проверяет его до [UninstallRun]
; Запасной вариант, если --quit не сработал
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
