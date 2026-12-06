; Установщик агента ПК-панели (Inno Setup 6).
; Сборка в CI на Windows:
;   dotnet publish ..\src\Agent.Win -c Release -r win-x64 --self-contained -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -o ..\publish
;   iscc /DAppVersion=1.0.0 setup.iss
; Если рядом с setup.iss лежит PawnIO_setup.exe, он будет вложен и поставлен тихо (нужен для температуры CPU).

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
DisableDirPage=auto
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
CloseApplications=no
RestartApplications=no

[Languages]
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"

[Files]
Source: "{#PublishDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
#if FileExists("PawnIO_setup.exe")
Source: "PawnIO_setup.exe"; DestDir: "{tmp}"; Flags: deleteafterinstall; Check: NeedPawnIO
#endif

[Code]
const
  TaskName = '{#TaskName}';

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
  Code: Integer;
  Exe: String;
begin
  Exe := ExpandConstant('{app}\{#AppExe}');
  if FileExists(Exe) then
  begin
    { Агент сам закрывается по --quit (событие, не убийство процесса). }
    Exec(Exe, '--quit', '', SW_HIDE, ewWaitUntilTerminated, Code);
    Sleep(2000);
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
  { Установщик PawnIO на NSIS: тихий режим /S. Сверить с README PawnIO при смене версии. }
  if not RunHidden(Setup, '/S', Code) or (Code <> 0) then
    Log('PawnIO не установлен, код ' + IntToStr(Code));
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
  SetArrayLength(Xml, 24);
  Xml[0] := '<?xml version="1.0" encoding="UTF-8"?>';
  Xml[1] := '<Task version="1.4" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">';
  Xml[2] := '  <RegistrationInfo><Description>Агент ПК-панели: запуск при входе, без окна UAC</Description></RegistrationInfo>';
  Xml[3] := '  <Triggers><LogonTrigger><Enabled>true</Enabled></LogonTrigger></Triggers>';
  Xml[4] := '  <Principals><Principal id="Author">';
  Xml[5] := '    <GroupId>S-1-5-32-545</GroupId>';
  Xml[6] := '    <RunLevel>HighestAvailable</RunLevel>';
  Xml[7] := '  </Principal></Principals>';
  Xml[8] := '  <Settings>';
  Xml[9] := '    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>';
  Xml[10] := '    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>';
  Xml[11] := '    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>';
  Xml[12] := '    <AllowHardTerminate>true</AllowHardTerminate>';
  Xml[13] := '    <StartWhenAvailable>true</StartWhenAvailable>';
  Xml[14] := '    <AllowStartOnDemand>true</AllowStartOnDemand>';
  Xml[15] := '    <Enabled>true</Enabled>';
  Xml[16] := '    <Hidden>false</Hidden>';
  Xml[17] := '    <ExecutionTimeLimit>PT0S</ExecutionTimeLimit>';
  Xml[18] := '    <Priority>7</Priority>';
  Xml[19] := '  </Settings>';
  Xml[20] := '  <Actions Context="Author">';
  Xml[21] := '    <Exec><Command>' + Exe + '</Command></Exec>';
  Xml[22] := '  </Actions>';
  Xml[23] := '</Task>';
  SaveStringsToUTF8File(XmlPath, Xml, False);

  RunHidden(Sys32('schtasks.exe'), '/Delete /TN "' + TaskName + '" /F', Code);
  if not RunHidden(Sys32('schtasks.exe'), '/Create /TN "' + TaskName + '" /XML "' + XmlPath + '" /F', Code) or (Code <> 0) then
  begin
    Log('XML-задача не создалась (код ' + IntToStr(Code) + '), пробую schtasks /SC ONLOGON');
    RunHidden(Sys32('schtasks.exe'),
      '/Create /TN "' + TaskName + '" /TR "\"' + Exe + '\"" /SC ONLOGON /RL HIGHEST /F', Code);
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
end;
