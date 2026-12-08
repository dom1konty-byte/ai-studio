; Установщик агента ПК-панели (Inno Setup 6).
; Сборка в CI на Windows:
;   dotnet publish ..\src\Agent.Win -c Release -r win-x64 --self-contained -o ..\publish
;   (без single-file и самораспаковки: нативные библиотеки лежат рядом с exe в Program Files, а не в %TEMP% пользователя)
;   iscc /DAppVersion=1.0.0 setup.iss
; Если рядом с setup.iss лежит PawnIO_setup.exe, он будет вложен и поставлен (-install -silent, при ошибке с окном; нужен для температуры CPU).

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#ifndef PublishDir
  #define PublishDir "..\publish"
#endif
#define AppExe "PkPanelAgent.exe"
#define TaskName "PkPanelAgent"
#define TcpPort "47800"
#define UdpPort "47801"

[Setup]
AppId={{6F2D1C54-8B7A-4E0C-9A31-5C0D7E2B94A1}
AppName=ПК-панель (агент)
AppVersion={#AppVersion}
AppPublisher=ai-studio
DefaultDirName={autopf}\PkPanel
DisableProgramGroupPage=yes
DisableDirPage=yes
UsePreviousAppDir=no
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=Output
OutputBaseFilename=PkPanelAgent-Setup-{#AppVersion}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
UninstallDisplayName=ПК-панель (агент)
UninstallDisplayIcon={app}\{#AppExe}
SetupIconFile=..\src\Agent.Win\app.ico
CloseApplications=no
RestartApplications=no

[Languages]
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"

[Dirs]
; Папка программы: изменять могут только SYSTEM и администраторы, обычным пользователям — чтение и запуск.
Name: "{app}"; Permissions: admins-full system-full users-readexec

[Files]
Source: "{#PublishDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
#if FileExists("PawnIO_setup.exe")
Source: "PawnIO_setup.exe"; DestDir: "{tmp}"; Flags: deleteafterinstall; Check: NeedPawnIO
#endif

[Code]
const
  TaskName = '{#TaskName}';

{ Агент работает с правами администратора, поэтому ставится только под Program Files (ключ /DIR=... не должен вывести папку за её пределы). }
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  Root, Dir: String;
begin
  Result := '';
  Root := AddBackslash(Lowercase(ExpandFileName(ExpandConstant('{autopf}'))));
  Dir := AddBackslash(Lowercase(ExpandFileName(ExpandConstant('{app}'))));
  if Pos(Root, Dir) <> 1 then
    Result := 'Агент можно установить только в Program Files (' + ExpandConstant('{autopf}') + '). Папка: ' + ExpandConstant('{app}');
end;

function XmlEscape(const S: String): String;
begin
  Result := S;
  StringChangeEx(Result, '&', '&amp;', True);
  StringChangeEx(Result, '<', '&lt;', True);
  StringChangeEx(Result, '>', '&gt;', True);
end;

{ Пользователь, под которым запущен установщик (после UAC-повышения это тот, кто подтвердил установку). Задача планировщика — только для него. }
function InstallerUser: String;
var
  Domain: String;
begin
  Domain := GetEnv('USERDOMAIN');
  if Domain = '' then Domain := GetEnv('COMPUTERNAME');
  Result := Domain + '\' + GetUserNameString;
end;

function Sys32(const Name: String): String;
begin
  Result := ExpandConstant('{sys}\' + Name);
end;

function RunHidden(const Exe, Params: String; var Code: Integer): Boolean;
begin
  Result := Exec(Exe, Params, '', SW_HIDE, ewWaitUntilTerminated, Code);
end;

procedure StopAgent;
var
  Code, I: Integer;
  Exe: String;
begin
  Exe := ExpandConstant('{app}\{#AppExe}');
  if FileExists(Exe) then
  begin
    { Агент сам закрывается по --quit (событие, не убийство процесса). }
    Exec(Exe, '--quit', '', SW_HIDE, ewWaitUntilTerminated, Code);
    { Ждём, пока процесс действительно завершится (до 20 с), иначе файлы заняты, а новая задача не стартует (IgnoreNew). }
    for I := 1 to 40 do
    begin
      if not Exec(ExpandConstant('{cmd}'), '/C tasklist /FI "IMAGENAME eq {#AppExe}" /NH | find /I "{#AppExe}" >nul', '', SW_HIDE, ewWaitUntilTerminated, Code) or (Code <> 0) then
        Break;
      Sleep(500);
    end;
  end;
end;

function PawnIOInstalled: Boolean;
begin
  Result := FileExists(ExpandConstant('{commonpf64}\PawnIO\PawnIOLib.dll'))
         or RegKeyExists(HKLM, 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\PawnIO');
end;

function NeedPawnIO: Boolean;
begin
  Result := not PawnIOInstalled;
end;

procedure InstallPawnIO;
var
  Code: Integer;
  Setup: String;
begin
  if PawnIOInstalled then Exit;
  Setup := ExpandConstant('{tmp}\PawnIO_setup.exe');
  if not FileExists(Setup) then
    Setup := ExtractFilePath(ExpandConstant('{srcexe}')) + 'PawnIO_setup.exe';
  if not FileExists(Setup) then Exit;
  { Тихая установка; не 0 - повторяем с окном PawnIO. Ошибки установку агента не валят. }
  if not Exec(Setup, '-install -silent', '', SW_HIDE, ewWaitUntilTerminated, Code) or (Code <> 0) then
  begin
    Log('PawnIO: тихая установка не удалась, код ' + IntToStr(Code) + '; повтор с окном');
    if not Exec(Setup, '-install', '', SW_SHOWNORMAL, ewWaitUntilTerminated, Code) or (Code <> 0) then
      Log('PawnIO не установлен, код ' + IntToStr(Code));
  end;
end;

procedure CreateTask;
var
  Xml: TArrayOfString;
  XmlPath: String;
  Code: Integer;
  Exe: String;
begin
  Exe := ExpandConstant('{app}\{#AppExe}');
  XmlPath := ExpandConstant('{tmp}\pkpanel-task.xml');
  SetArrayLength(Xml, 25);
  Xml[0] := '<?xml version="1.0" encoding="UTF-8"?>';
  Xml[1] := '<Task version="1.4" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">';
  Xml[2] := '  <RegistrationInfo><Description>Агент ПК-панели: запуск при входе, без окна UAC</Description></RegistrationInfo>';
  Xml[3] := '  <Triggers><LogonTrigger><Enabled>true</Enabled><UserId>' + XmlEscape(InstallerUser) + '</UserId></LogonTrigger></Triggers>';
  Xml[4] := '  <Principals><Principal id="Author">';
  Xml[5] := '    <UserId>' + XmlEscape(InstallerUser) + '</UserId>';
  Xml[6] := '    <LogonType>InteractiveToken</LogonType>';
  Xml[7] := '    <RunLevel>HighestAvailable</RunLevel>';
  Xml[8] := '  </Principal></Principals>';
  Xml[9] := '  <Settings>';
  Xml[10] := '    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>';
  Xml[11] := '    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>';
  Xml[12] := '    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>';
  Xml[13] := '    <AllowHardTerminate>true</AllowHardTerminate>';
  Xml[14] := '    <StartWhenAvailable>true</StartWhenAvailable>';
  Xml[15] := '    <AllowStartOnDemand>true</AllowStartOnDemand>';
  Xml[16] := '    <Enabled>true</Enabled>';
  Xml[17] := '    <Hidden>false</Hidden>';
  Xml[18] := '    <ExecutionTimeLimit>PT0S</ExecutionTimeLimit>';
  Xml[19] := '    <Priority>7</Priority>';
  Xml[20] := '  </Settings>';
  Xml[21] := '  <Actions Context="Author">';
  Xml[22] := '    <Exec><Command>' + Exe + '</Command></Exec>';
  Xml[23] := '  </Actions>';
  Xml[24] := '</Task>';
  SaveStringsToUTF8File(XmlPath, Xml, False);

  RunHidden(Sys32('schtasks.exe'), '/Delete /TN "' + TaskName + '" /F', Code);
  if not RunHidden(Sys32('schtasks.exe'), '/Create /TN "' + TaskName + '" /XML "' + XmlPath + '" /F', Code) or (Code <> 0) then
  begin
    Log('XML-задача не создалась (код ' + IntToStr(Code) + '), пробую schtasks /SC ONLOGON');
    RunHidden(Sys32('schtasks.exe'),
      '/Create /TN "' + TaskName + '" /TR "\"' + Exe + '\"" /SC ONLOGON /RL HIGHEST /RU "' + InstallerUser + '" /IT /F', Code);
  end;
end;

procedure AddFirewall;
var
  Code: Integer;
  Exe: String;
begin
  Exe := ExpandConstant('{app}\{#AppExe}');
  RunHidden(Sys32('netsh.exe'), 'advfirewall firewall delete rule name="PkPanel agent"', Code);
  { Только частная сеть и только своя подсеть. }
  RunHidden(Sys32('netsh.exe'),
    'advfirewall firewall add rule name="PkPanel agent" dir=in action=allow protocol=TCP localport={#TcpPort} profile=private remoteip=LocalSubnet program="' + Exe + '"', Code);
  RunHidden(Sys32('netsh.exe'),
    'advfirewall firewall add rule name="PkPanel agent discovery" dir=in action=allow protocol=UDP localport={#UdpPort} profile=private remoteip=LocalSubnet program="' + Exe + '"', Code);
end;

procedure RemoveFirewall;
var
  Code: Integer;
begin
  RunHidden(Sys32('netsh.exe'), 'advfirewall firewall delete rule name="PkPanel agent"', Code);
  RunHidden(Sys32('netsh.exe'), 'advfirewall firewall delete rule name="PkPanel agent discovery"', Code);
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  Code: Integer;
begin
  if CurStep = ssInstall then
    StopAgent;
  if CurStep = ssPostInstall then
  begin
    InstallPawnIO;
    AddFirewall;
    CreateTask;
    { Запускаем агента сразу, не дожидаясь следующего входа. }
    RunHidden(Sys32('schtasks.exe'), '/Run /TN "' + TaskName + '"', Code);
  end;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  Code: Integer;
begin
  if CurUninstallStep = usUninstall then
  begin
    StopAgent;
    RunHidden(Sys32('schtasks.exe'), '/Delete /TN "' + TaskName + '" /F', Code);
    RemoveFirewall;
  end;
  if CurUninstallStep = usPostUninstall then
  begin
    { Данные агента (сопряжённые телефоны, ключи, сертификат, журналы). Тихое удаление их не трогает. }
    if not UninstallSilent then
      if MsgBox('Удалить также данные агента (сопряжённые телефоны, сертификат, плитки, журналы)?' + #13#10 +
                ExpandConstant('{commonappdata}\PkPanel') + #13#10#13#10 +
                'Если оставить, при повторной установке телефоны подключатся без нового PIN.',
                mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
        DelTree(ExpandConstant('{commonappdata}\PkPanel'), True, True, True);
  end;
end;
