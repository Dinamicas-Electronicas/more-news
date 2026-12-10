; More News — instalador Windows todo-en-uno (Inno Setup 6/7; probado con 7.1.1)
; Generado por windows/build.ps1. Ver windows/README.md.

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif

#define AppName "More News"
#define AppPublisher "Dinámicas Electrónicas"
#define AppURL "https://github.com/Dinamicas-Electronicas/more-news"

#ifdef CoreBuild
  #define AppLauncher "MoreNews.url"
  #define SetupFilename "MoreNews-Setup-Core-" + AppVersion
#else
  #define AppLauncher "MoreNews.exe"
  #define SetupFilename "MoreNews-Setup-" + AppVersion
#endif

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
OutputDir=..\dist\windows
OutputBaseFilename={#SetupFilename}
SetupIconFile=assets\more-news.ico
WizardImageFile=assets\wizard-large.bmp
WizardSmallImageFile=assets\wizard-small.bmp
WizardImageStretch=yes
InfoBeforeFile=assets\INSTALL-INFO.txt
InfoAfterFile=assets\INSTALL-AFTER.txt
#ifdef FastBuild
Compression=lzma2/fast
#else
Compression=lzma2/max
#endif
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=admin
MinVersion=10.0.22000
ArchitecturesAllowed=x64os
ArchitecturesInstallIn64BitMode=x64os
UninstallDisplayIcon={app}\more-news.ico
; PostgreSQL y los datos viven fuera de Archivos de programa.
SetupLogging=yes

[Languages]
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Crear un acceso directo en el escritorio"; GroupDescription: "Accesos directos:"

[Files]
Source: "{#PayloadFolder}\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppLauncher}"; WorkingDir: "{app}"; IconFilename: "{app}\more-news.ico"
Name: "{group}\Desinstalar {#AppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppLauncher}"; WorkingDir: "{app}"; IconFilename: "{app}\more-news.ico"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppLauncher}"; Description: "Abrir More News"; Flags: postinstall nowait shellexec skipifsilent runasoriginaluser; Check: InstallSucceeded

[UninstallRun]
Filename: "powershell.exe"; \
  Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\uninstall.ps1"" -AppDir ""{app}"""; \
  Flags: runhidden waituntilterminated; \
  RunOnceId: "MoreNewsStopServices"

[UninstallDelete]
; Solo binarios y ficheros instalados. %ProgramData%\MoreNews se conserva.
Type: filesandordirs; Name: "{app}\bin"
Type: filesandordirs; Name: "{app}\pgsql"
Type: filesandordirs; Name: "{app}\ai"
Type: filesandordirs; Name: "{app}\database"
Type: files;          Name: "{app}\more-news.ico"
Type: filesandordirs; Name: "{app}\__pycache__"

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

// Antes de copiar los ficheros hay que parar los servicios: si no, Inno no
// puede reemplazar binarios bloqueados (actualizacion sobre una instalacion
// anterior). Se paran tambien las replicas antiguas registradas con sc.exe.
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  ResultCode: Integer;
begin
  WizardForm.StatusLabel.Caption := 'Deteniendo servicios de More News...';
  Result := '';
  if not Exec('powershell.exe',
    '-NoProfile -Command "$names = ''MoreNewsTTS'', ''MoreNewsTranslator'', ''MoreNewsEmbeddings'', ''MoreNewsNER'', ''MoreNewsLangdetect'', ''MoreNewsEventClustering'', ''MoreNewsWiki'', ''MoreNewsTopics'', ''MoreNewsDiscovery'', ''MoreNewsScraper'', ''MoreNewsIngestor'', ''MoreNewsServer'', ''MoreNewsPostgres''; foreach ($name in $names) { $service = Get-Service -Name $name -ErrorAction SilentlyContinue; if ($service -and $service.Status -ne ''Stopped'') { try { Stop-Service -InputObject $service -ErrorAction Stop } catch { exit 1 } } }; exit 0"',
    '', SW_HIDE, ewWaitUntilTerminated, ResultCode) or (ResultCode <> 0) then
    Result := 'No se pudieron detener los servicios de More News. Revisa el Visor de eventos y vuelve a intentar la actualización.';
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  ResultCode: Integer;
begin
  if CurStep = ssPostInstall then
  begin
    WizardForm.StatusLabel.Caption := 'Configurando PostgreSQL y los servicios (puede tardar unos minutos)...';
    if Exec('powershell.exe',
      '-NoProfile -ExecutionPolicy Bypass -File "' + ExpandConstant('{app}\install.ps1') + '" -AppDir "' + ExpandConstant('{app}') + '"',
      ExpandConstant('{app}'), SW_HIDE, ewWaitUntilTerminated, ResultCode) and (ResultCode = 0) then
    begin
      InstallOK := True;
    end
    else
    begin
      InstallOK := False;
      SuppressibleMsgBox('La configuracion de More News fallo (codigo ' + IntToStr(ResultCode) + ').' + #13#10 + #13#10 +
             'Revisa:' + #13#10 +
             ExpandConstant('{commonappdata}') + '\MoreNews\logs\install.log' + #13#10 + #13#10 +
             'Despues puedes reintentar como administrador:' + #13#10 +
             'powershell -ExecutionPolicy Bypass -File "' + ExpandConstant('{app}\install.ps1') + '" -AppDir "' + ExpandConstant('{app}') + '"',
             mbError, MB_OK, IDOK);
    end;
  end;
end;

// Aviso: el desinstalador NO borra la base de datos.
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usPostUninstall then
    MsgBox('Los datos y la configuracion se conservan en C:\ProgramData\MoreNews.' + #13#10 +
           'Borra esa carpeta a mano si quieres eliminar la base de datos.',
           mbInformation, MB_OK);
end;
