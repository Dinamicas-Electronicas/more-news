; RSS2 — instalador online (Inno Setup 6/7).
; El .exe solo lleva el bootstrap y el manifiesto; los componentes se descargan.
; Generado por windows/build-online.ps1. Ver docs/INSTALACION-COMPLETA.md.

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif

#define AppName "RSS2"
#define AppPublisher "Dinámicas Electrónicas"
#define AppURL "https://github.com/Dinamicas-Electronicas/rss2"

[Setup]
AppId={{8F2C1B7A-3D4E-4F5A-9B6C-1D2E3F4A5B6C}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher={#AppPublisher}
AppPublisherURL={#AppURL}
AppSupportURL={#AppURL}
DefaultDirName={autopf}\RSS2
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
OutputDir=..\dist\windows
OutputBaseFilename=RSS2-Setup-Online-{#AppVersion}
Compression=lzma2/fast
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=admin
MinVersion=10.0.22000
ArchitecturesAllowed=x64os
ArchitecturesInstallIn64BitMode=x64os
UninstallDisplayIcon={app}\RSS2.exe
SetupLogging=yes

[Languages]
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Components]
Name: "ai";         Description: "IA base: detección de idioma, NER y embeddings"; Types: full
Name: "translator"; Description: "Traductor NLLB-200 (CTranslate2)"; Types: full
; TTS se añadirá cuando el payload incluya ai\TTS_INSTALLED (ver docs/INSTALACION-COMPLETA.md).

[Tasks]
Name: "desktopicon"; Description: "Crear un acceso directo en el escritorio"; GroupDescription: "Accesos directos:"

[Files]
Source: "{#StubFolder}\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\RSS2.exe"; WorkingDir: "{app}"
Name: "{group}\Desinstalar {#AppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\RSS2.exe"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\RSS2.exe"; Description: "Abrir RSS2"; Flags: postinstall nowait skipifsilent runasoriginaluser; Check: InstallSucceeded

[UninstallRun]
; La ventana RSS2.exe no está registrada por Inno (la extrae el bootstrap):
; hay que cerrarla para poder borrar webview2 y el propio exe.
Filename: "powershell.exe"; \
  Parameters: "-NoProfile -Command ""Get-Process -Name RSS2 -ErrorAction SilentlyContinue | Stop-Process -Force; exit 0"""; \
  Flags: runhidden waituntilterminated; \
  RunOnceId: "RSS2CloseApp"
Filename: "powershell.exe"; \
  Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\uninstall.ps1"" -AppDir ""{app}"""; \
  Flags: runhidden waituntilterminated; \
  RunOnceId: "RSS2StopServices"

[UninstallDelete]
; Componentes descargados por bootstrap.ps1 (Inno no los conoce).
Type: filesandordirs; Name: "{app}\bin"
Type: filesandordirs; Name: "{app}\pgsql"
Type: filesandordirs; Name: "{app}\ai"
Type: filesandordirs; Name: "{app}\init-db"
Type: filesandordirs; Name: "{app}\webview2"
Type: files;          Name: "{app}\RSS2.exe"
Type: files;          Name: "{app}\feeds.csv"
Type: files;          Name: "{app}\entity_config.json"

[Code]
var
  InstallOK: Boolean;

function InstallSucceeded: Boolean;
begin
  Result := InstallOK;
end;

function GetCustomSetupExitCode: Integer;
begin
  if InstallOK then Result := 0 else Result := 9;
end;

function HasComp(const Selected, Name: String): Boolean;
begin
  Result := Pos(',' + Name + ',', ',' + Selected + ',') > 0;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  ResultCode: Integer;
begin
  WizardForm.StatusLabel.Caption := 'Deteniendo servicios de RSS2...';
  Result := '';
  if not Exec('powershell.exe',
    '-NoProfile -Command "Get-Process -Name RSS2 -ErrorAction SilentlyContinue | Stop-Process -Force; $names = ''RSS2TTS'', ''RSS2Translator'', ''RSS2Embeddings'', ''RSS2NER'', ''RSS2Langdetect'', ''RSS2EventClustering'', ''RSS2Wiki'', ''RSS2Topics'', ''RSS2Discovery'', ''RSS2Scraper'', ''RSS2Ingestor'', ''RSS2Server'', ''RSS2Postgres''; foreach ($name in $names) { $service = Get-Service -Name $name -ErrorAction SilentlyContinue; if ($service -and $service.Status -ne ''Stopped'') { try { Stop-Service -InputObject $service -ErrorAction Stop } catch { exit 1 } } }; exit 0"',
    '', SW_HIDE, ewWaitUntilTerminated, ResultCode) or (ResultCode <> 0) then
    Result := 'No se pudieron detener los servicios de RSS2. Revisa el Visor de eventos y vuelve a intentar.';
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  ResultCode: Integer;
  Selected, Components: String;
begin
  if CurStep = ssPostInstall then
  begin
    Selected := WizardSelectedComponents(False);
    Components := 'core,pgsql,webview2';
    if HasComp(Selected, 'ai') or HasComp(Selected, 'translator') or HasComp(Selected, 'tts') then
      Components := Components + ',ai-base';
    if HasComp(Selected, 'translator') then Components := Components + ',translator';
    if HasComp(Selected, 'tts') then Components := Components + ',tts';

    WizardForm.StatusLabel.Caption := 'Descargando e instalando componentes de RSS2 (puede tardar)...';
    if not Exec('powershell.exe',
      '-NoProfile -ExecutionPolicy Bypass -File "' + ExpandConstant('{app}\bootstrap.ps1') + '"' +
      ' -Manifest "' + ExpandConstant('{app}\payload-manifest.json') + '"' +
      ' -Dest "' + ExpandConstant('{app}') + '"' +
      ' -Components "' + Components + '"',
      ExpandConstant('{app}'), SW_HIDE, ewWaitUntilTerminated, ResultCode) or (ResultCode <> 0) then
    begin
      InstallOK := False;
      SuppressibleMsgBox('No se pudieron descargar los componentes de RSS2 (código ' + IntToStr(ResultCode) + ').' + #13#10 +
             'Comprueba la conexión y vuelve a ejecutar el instalador.', mbError, MB_OK, IDOK);
      exit;
    end;

    WizardForm.StatusLabel.Caption := 'Configurando PostgreSQL y los servicios...';
    if Exec('powershell.exe',
      '-NoProfile -ExecutionPolicy Bypass -File "' + ExpandConstant('{app}\install.ps1') + '" -AppDir "' + ExpandConstant('{app}') + '"',
      ExpandConstant('{app}'), SW_HIDE, ewWaitUntilTerminated, ResultCode) and (ResultCode = 0) then
    begin
      InstallOK := True;
    end
    else
    begin
      InstallOK := False;
      SuppressibleMsgBox('La configuración de RSS2 falló (código ' + IntToStr(ResultCode) + ').' + #13#10#13#10 +
             'Revisa:' + #13#10 +
             ExpandConstant('{commonappdata}') + '\RSS2\logs\install.log' + #13#10#13#10 +
             'Después puedes reintentar como administrador:' + #13#10 +
             'powershell -ExecutionPolicy Bypass -File "' + ExpandConstant('{app}\install.ps1') + '" -AppDir "' + ExpandConstant('{app}') + '"',
             mbError, MB_OK, IDOK);
    end;
  end;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usPostUninstall then
    MsgBox('Los datos y la configuración se conservan en C:\ProgramData\RSS2.' + #13#10 +
           'Borra esa carpeta a mano si quieres eliminar la base de datos.',
           mbInformation, MB_OK);
end;
