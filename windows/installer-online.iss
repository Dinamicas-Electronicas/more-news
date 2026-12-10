; More News - instalador online (Inno Setup 7).
; El .exe solo lleva los scripts y el manifiesto; los componentes se descargan
; con la pagina nativa de Inno (nombre, tamano, velocidad y SHA-256).
; Generado por windows\build-online.ps1. Ver docs/INSTALACION-COMPLETA.md.

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#ifndef OutDir
  #define OutDir "..\dist\windows"
#endif
#ifndef ExtraDiskSpace
  #define ExtraDiskSpace "0"
#endif

#define AppName "More News"
#define AppPublisher "Dinamicas Electronicas"
#define AppURL "https://github.com/Dinamicas-Electronicas/more-news"

[Setup]
AppId={{8F2C1B7A-3D4E-4F5A-9B6C-1D2E3F4A5B6C}
AppName={#AppName}
AppVerName={#AppName} {#AppVersion}
AppVersion={#AppVersion}
AppPublisher={#AppPublisher}
AppComments=Agregador multilingue de noticias RSS con traduccion local
AppPublisherURL={#AppURL}
AppSupportURL={#AppURL}
DefaultDirName={autopf}\MoreNews
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
DisableWelcomePage=no
OutputDir={#OutDir}
OutputBaseFilename=MoreNews-Setup-Online-{#AppVersion}
SetupIconFile=assets\more-news.ico
WizardImageFile=assets\wizard-large.bmp
WizardSmallImageFile=assets\wizard-small.bmp
WizardImageStretch=yes
InfoBeforeFile=assets\INSTALL-INFO.txt
InfoAfterFile=assets\INSTALL-AFTER.txt
Compression=lzma2/fast
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=admin
MinVersion=10.0.22000
ArchitecturesAllowed=x64os
ArchitecturesInstallIn64BitMode=x64os
UninstallDisplayIcon={app}\more-news.ico
SetupLogging=yes
ArchiveExtraction=auto
ExtraDiskSpaceRequired={#ExtraDiskSpace}

[Languages]
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

; [Components] y [Files] de los ZIP descargados (generado por build-online.ps1).
#include "components-section.iss"

[Tasks]
Name: "desktopicon"; Description: "Crear un acceso directo en el escritorio"; GroupDescription: "Accesos directos:"

[Files]
; Scripts, manifiesto y licencias. Siempre se copian antes de configurar.
Source: "{#StubFolder}\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion
; ZIP de componentes extraidos por Inno (modo interactivo).
#include "components-files.iss"

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\MoreNews.exe"; WorkingDir: "{app}"; IconFilename: "{app}\more-news.ico"
Name: "{group}\Desinstalar {#AppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\MoreNews.exe"; WorkingDir: "{app}"; IconFilename: "{app}\more-news.ico"; Tasks: desktopicon

[Run]
Filename: "{app}\MoreNews.exe"; Description: "Abrir More News"; Flags: postinstall nowait skipifsilent runasoriginaluser; Check: InstallSucceeded

[UninstallRun]
; La ventana MoreNews.exe no esta registrada por Inno (la extraen los componentes):
; hay que cerrarla para poder borrar webview2 y el propio exe.
Filename: "powershell.exe"; \
  Parameters: "-NoProfile -Command ""Get-Process -Name More News -ErrorAction SilentlyContinue | Stop-Process -Force; exit 0"""; \
  Flags: runhidden waituntilterminated; \
  RunOnceId: "MoreNewsCloseApp"
Filename: "powershell.exe"; \
  Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\uninstall.ps1"" -AppDir ""{app}"""; \
  Flags: runhidden waituntilterminated; \
  RunOnceId: "MoreNewsStopServices"

[UninstallDelete]
; Componentes extraidos por el instalador (Inno no los conoce).
Type: filesandordirs; Name: "{app}\bin"
Type: filesandordirs; Name: "{app}\pgsql"
Type: filesandordirs; Name: "{app}\ai"
Type: filesandordirs; Name: "{app}\database"
Type: files;          Name: "{app}\more-news.ico"
Type: filesandordirs; Name: "{app}\webview2"
Type: files;          Name: "{app}\MoreNews.exe"
Type: files;          Name: "{app}\feeds.csv"
Type: files;          Name: "{app}\entity_config.json"

[Code]
#include "components-code.iss"

var
  InstallOK: Boolean;
  DownloadPage: TDownloadWizardPage;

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

function IsCompSelected(const Id: String): Boolean;
begin
  if (Id = 'core') or (Id = 'pgsql') or (Id = 'webview2') then
    Result := True
  else if Id = 'ai-base' then
    Result := WizardIsComponentSelected('ai') or WizardIsComponentSelected('translator') or WizardIsComponentSelected('tts')
  else if Id = 'translator' then
    Result := WizardIsComponentSelected('translator')
  else if Id = 'tts' then
    Result := WizardIsComponentSelected('tts')
  else
    Result := False;
end;

function SelectedInstalledBytes: Int64;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to CompCount - 1 do
    if IsCompSelected(CompId[I]) then
      Result := Result + CompInstalled[I];
end;

procedure UpdateComponentsDiskSpace;
begin
  if WizardForm = nil then exit;
  WizardForm.ComponentsDiskSpaceLabel.Caption :=
    'La seleccion necesita al menos ' + IntToStr(SelectedInstalledBytes div (1024 * 1024)) +
    ' MB de disco para la aplicacion; la base de datos ocupa ~1,5 GB aparte.';
end;

procedure ComponentsClickCheck(Sender: TObject);
begin
  UpdateComponentsDiskSpace;
end;

procedure CurPageChanged(CurPageID: Integer);
begin
  if CurPageID = wpSelectComponents then UpdateComponentsDiskSpace;
end;

// --- Extraccion con Inno (modo interactivo). En silencio lo hace bootstrap. ---
function ExtractCore: Boolean;       begin Result := not WizardSilent; end;
function ExtractPgsql: Boolean;      begin Result := not WizardSilent; end;
function ExtractWebView2: Boolean;   begin Result := not WizardSilent; end;
function ExtractAIBase: Boolean;     begin Result := not WizardSilent and (WizardIsComponentSelected('ai') or WizardIsComponentSelected('translator') or WizardIsComponentSelected('tts')); end;
function ExtractTranslator: Boolean; begin Result := not WizardSilent and WizardIsComponentSelected('translator'); end;
function ExtractTTS: Boolean;        begin Result := not WizardSilent and WizardIsComponentSelected('tts'); end;

procedure InitializeWizard;
begin
  InitComponents;
  if WizardForm <> nil then
    WizardForm.ComponentsList.OnClickCheck := @ComponentsClickCheck;
  if not WizardSilent then
  begin
    DownloadPage := CreateDownloadPage(
      'Descargando More News',
      'Se descargan los componentes seleccionados. Cada archivo se verifica con SHA-256.',
      nil);
    DownloadPage.ShowBaseNameInsteadOfUrl := True;
  end;
end;

function UpdateReadyMemo(Space, NewLine, MemoUserInfoInfo, MemoDirInfo, MemoTypeInfo,
  MemoComponentsInfo, MemoGroupInfo, MemoTasksInfo: String): String;
var
  I: Integer;
  Total, Installed: Int64;
  S: String;
begin
  S := MemoUserInfoInfo + MemoDirInfo + MemoTypeInfo + MemoComponentsInfo + MemoGroupInfo + MemoTasksInfo;
  S := S + NewLine + 'Componentes que se descargaran:' + NewLine;
  Total := 0;
  Installed := 0;
  for I := 0 to CompCount - 1 do
    if IsCompSelected(CompId[I]) then
    begin
      S := S + Space + CompTitle[I] + ' - ' + IntToStr(CompBytes[I] div (1024 * 1024)) + ' MB' + NewLine;
      Total := Total + CompBytes[I];
      Installed := Installed + CompInstalled[I];
    end;
  S := S + NewLine + 'Total a descargar: ' + IntToStr(Total div (1024 * 1024)) + ' MB' + NewLine;
  S := S + 'Espacio instalado: ' + IntToStr(Installed div (1024 * 1024)) + ' MB' + NewLine;
  Result := S;
end;

function StopPreviousServices: String;
var
  ResultCode: Integer;
begin
  Result := '';
  if not Exec('powershell.exe',
    '-NoProfile -Command "Get-Process -Name More News -ErrorAction SilentlyContinue | Stop-Process -Force; $names = ''MoreNewsTTS'', ''MoreNewsTranslator'', ''MoreNewsEmbeddings'', ''MoreNewsNER'', ''MoreNewsLangdetect'', ''MoreNewsEventClustering'', ''MoreNewsWiki'', ''MoreNewsTopics'', ''MoreNewsDiscovery'', ''MoreNewsScraper'', ''MoreNewsIngestor'', ''MoreNewsServer'', ''MoreNewsPostgres''; foreach ($name in $names) { $service = Get-Service -Name $name -ErrorAction SilentlyContinue; if ($service -and $service.Status -ne ''Stopped'') { try { Stop-Service -InputObject $service -ErrorAction Stop } catch { exit 1 } } }; exit 0"',
    '', SW_HIDE, ewWaitUntilTerminated, ResultCode) or (ResultCode <> 0) then
    Result := 'No se pudieron detener los servicios de More News. Revisa el Visor de eventos y vuelve a intentar.';
end;

function DownloadSelectedComponents: String;
var
  I: Integer;
begin
  Result := '';
  if WizardSilent then exit;
  DownloadPage.Clear;
  for I := 0 to CompCount - 1 do
    if IsCompSelected(CompId[I]) then
      DownloadPage.Add(CompUrl[I], CompFile[I], CompSha[I]);
  DownloadPage.Show;
  try
    try
      DownloadPage.Download;
    except
      if DownloadPage.AbortedByUser then
        Result := 'Descarga cancelada. No se ha modificado la instalacion.'
      else
        Result := 'No se pudo descargar ' + DownloadPage.LastBaseNameOrUrl + ':' + #13#10 + GetExceptionMessage;
    end;
  finally
    DownloadPage.Hide;
  end;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  if not WizardSilent then
    WizardForm.StatusLabel.Caption := 'Deteniendo servicios de More News...';
  Result := StopPreviousServices;
  if Result <> '' then exit;
  if not WizardSilent then
    WizardForm.StatusLabel.Caption := 'Descargando componentes...';
  Result := DownloadSelectedComponents;
end;

function SelectedComponentsParam: String;
begin
  Result := 'core,pgsql,webview2';
  if WizardIsComponentSelected('ai') or WizardIsComponentSelected('translator') or WizardIsComponentSelected('tts') then
    Result := Result + ',ai-base';
  if WizardIsComponentSelected('translator') then Result := Result + ',translator';
  if WizardIsComponentSelected('tts') then Result := Result + ',tts';
end;

function ReadFirstLine(const FileName: String): String;
var
  Lines: TStringList;
begin
  Result := '';
  if not FileExists(FileName) then exit;
  Lines := TStringList.Create;
  try
    try
      Lines.LoadFromFile(FileName);
      if Lines.Count > 0 then Result := Lines[0];
    except
      Result := '';
    end;
  finally
    Lines.Free;
  end;
end;

function RunInstallWithProgress(const AppDir: String): Integer;
var
  ResultCode, Pct, Waited: Integer;
  Page: TOutputProgressWizardPage;
  S, Msg, ProgressFile, DoneFile, ArgLine: String;
begin
  ProgressFile := ExpandConstant('{tmp}\more-news-install.progress');
  DoneFile := ProgressFile + '.done';
  if FileExists(ProgressFile) then DeleteFile(ProgressFile);
  if FileExists(DoneFile) then DeleteFile(DoneFile);

  ArgLine := '-NoProfile -ExecutionPolicy Bypass -File "' + AppDir + '\run-install.ps1"' +
             ' -AppDir "' + AppDir + '" -ProgressFile "' + ProgressFile + '"';
  if not Exec('powershell.exe', ArgLine, AppDir, SW_HIDE, ewNoWait, ResultCode) then
  begin
    Result := 1;
    exit;
  end;

  Page := nil;
  if not WizardSilent then
  begin
    Page := CreateOutputProgressPage('Configurando More News',
      'Inicializando PostgreSQL, aplicando migraciones y registrando los servicios.');
    Page.SetText('Configurando More News', 'Iniciando...');
    Page.SetProgress(0, 100);
    Page.Show;
  end;
  try
    Waited := 0;
    while (not FileExists(DoneFile)) and (Waited < 6000) do
    begin
      S := ReadFirstLine(ProgressFile);
      if S <> '' then
      begin
        Pct := StrToIntDef(Copy(S, 1, Pos('|', S) - 1), 0);
        Msg := Copy(S, Pos('|', S) + 1, Length(S));
        if Page <> nil then
        begin
          Page.SetText('Configurando More News', Msg);
          Page.SetProgress(Pct, 100);
        end;
      end;
      Sleep(300);
      Waited := Waited + 1;
    end;
  finally
    if Page <> nil then Page.Hide;
  end;

  S := ReadFirstLine(DoneFile);
  if S <> '' then
    Result := StrToIntDef(Trim(S), 1)
  else
    Result := 1;
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  ResultCode, InstallCode: Integer;
begin
  if CurStep = ssPostInstall then
  begin
    // En modo silencioso no hay pagina de descarga: bootstrap baja y extrae.
    if WizardSilent then
    begin
      if not Exec('powershell.exe',
        '-NoProfile -ExecutionPolicy Bypass -File "' + ExpandConstant('{app}\bootstrap.ps1') + '"' +
        ' -Manifest "' + ExpandConstant('{app}\payload-manifest.json') + '"' +
        ' -Dest "' + ExpandConstant('{app}') + '"' +
        ' -Components "' + SelectedComponentsParam + '"' +
        ' -SkipScriptFiles',
        ExpandConstant('{app}'), SW_HIDE, ewWaitUntilTerminated, ResultCode) or (ResultCode <> 0) then
      begin
        InstallOK := False;
        SuppressibleMsgBox('No se pudieron descargar los componentes de More News (codigo ' + IntToStr(ResultCode) + ').' + #13#10 +
               'Comprueba la conexion y vuelve a ejecutar el instalador.', mbError, MB_OK, IDOK);
        exit;
      end;
    end;

    if not WizardSilent then
      WizardForm.StatusLabel.Caption := 'Configurando PostgreSQL y los servicios...';
    InstallCode := RunInstallWithProgress(ExpandConstant('{app}'));
    if InstallCode = 0 then
    begin
      InstallOK := True;
    end
    else
    begin
      InstallOK := False;
      SuppressibleMsgBox('La configuracion de More News fallo (codigo ' + IntToStr(InstallCode) + ').' + #13#10#13#10 +
             'Revisa:' + #13#10 +
             ExpandConstant('{commonappdata}') + '\MoreNews\logs\install.log' + #13#10#13#10 +
             'Despues puedes reintentar como administrador:' + #13#10 +
             'powershell -ExecutionPolicy Bypass -File "' + ExpandConstant('{app}\install.ps1') + '" -AppDir "' + ExpandConstant('{app}') + '"',
             mbError, MB_OK, IDOK);
    end;
  end;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usPostUninstall then
    MsgBox('Los binarios y servicios se han eliminado.' + #13#10 +
           'Los datos siguen en C:\ProgramData\MoreNews. Borrala para empezar de cero.',
           mbInformation, MB_OK);
end;
