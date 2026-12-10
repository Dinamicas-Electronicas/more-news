# More News en Windows (edición nativa)

Para una introducción sin tecnicismos: [`QUE-ES-MORE-NEWS.md`](QUE-ES-MORE-NEWS.md) y el
[`README`](../README.md).

**Estado**: integración en curso. El núcleo (API, SPA embebida, PostgreSQL,
pgvector, ingesta y workers Go) está implementado y compila; la variante de
escritorio con WebView2 y el AI pack requieren una ejecución real en una VM
Windows 11 antes de declararse listos. La checklist de aceptación está en
[`windows/VM-TEST.md`](../windows/VM-TEST.md) y el contrato en
[`specs/11-windows-desktop/spec.md`](../specs/11-windows-desktop/spec.md).

Esta edición no usa servicios externos: todo corre como servicios de Windows
sobre PostgreSQL portable. Comparte el mismo código Go y el mismo frontend que
la edición Linux.

## Qué se instala

| Ruta | Contenido |
|---|---|
| `C:\Program Files\MoreNews\` | binarios (`bin\`), PostgreSQL portable (`pgsql\`), AI pack (`ai\`), runtime WebView2 privado (`webview2\`), `database\`, `feeds.csv`, scripts de mantenimiento |
| `C:\ProgramData\MoreNews\` | `pgdata\` (**no borrar**), `services\` (XML de WinSW), `logs\`, `more-news.env`, `wiki_images\`, `tts_audio\`, `tts_voices\`, `tts_tmp\`, `models\`, `install-ok.txt` |
| `%LOCALAPPDATA%\MoreNews\WebView2\` | perfil del navegador embebido (por usuario) |

Servicios (`services.msc`): `MoreNewsPostgres`, `MoreNewsServer`, `MoreNewsIngestor`,
`MoreNewsScraper`, `MoreNewsDiscovery`, `MoreNewsTopics`, `MoreNewsWiki`, `MoreNewsEventClustering`
y, con AI pack, `MoreNewsLangdetect`, `MoreNewsNER`, `MoreNewsEmbeddings`, `MoreNewsTranslator`
(más `MoreNewsTTS` si se construyó con `-WithTTS`). Los envoltorios son de WinSW:
un `.exe` normal no implementa el protocolo del SCM y `New-Service` falla con el
error 1053.

Pasos detallados para construir el AI pack, añadirlo a una instalación existente,
verificarlo y usar GPU: [`INSTALACION-IA.md`](INSTALACION-IA.md).

`related` y `cooccurrences` **no** son servicios: son trabajos SQL
(`analytics.refresh_related_noticias()`, `analytics.refresh_entity_cooccurrences()`)
que ejecuta el backend (`internal/sqljobs`) cuando su feature flag está
encendida.

## Puertos

| Puerto | Interfaz | Uso |
|---|---|---|
| 8080 | 127.0.0.1 | API + SPA |
| 55432 | 127.0.0.1 | PostgreSQL |
| 6000 | 127.0.0.1 | embeddings (interno) |
| 7000 | 127.0.0.1 | TTS (interno) |
| 18081–18085 | 127.0.0.1 | `/health` de los workers Go |

No se abre ningún puerto en la LAN ni se crean reglas de firewall. El API
escucha en loopback porque `more-news.env` fija `SERVER_HOST=127.0.0.1`; con la
variable vacía escucha en todas las interfaces (solo recomendable detrás de un
proxy).

## Construcción

Requiere Windows 11 x64 con Go 1.26+, Node 24+, Visual Studio Build Tools
(`nmake`), [Inno Setup 6 o 7](https://jrsoftware.org/isinfo.php) (solo para el
`.exe` legacy) y .NET SDK 8+ (el script instala el CLI de WiX 5/6 como herramienta
global).

```powershell
.\preparar-entorno.ps1              # comprueba el entorno de build
.\preparar-entorno.ps1 -Instalar    # instala lo que falte con winget (admin)

# MSI (recomendado): núcleo interno, sin ventana propia
.\windows\build.ps1 -Msi -SkipInstaller -CoreOnly -WithAI:$false

# MSI de escritorio completo (CAB de WebView2 y su SHA-256)
.\windows\build.ps1 -Msi -SkipInstaller -WebViewCab $cab -WebViewSha256 $sha256 -WithTTS

# Alternativa sin CAB: runtime WebView2 ya instalado en el equipo
.\windows\build.ps1 -Msi -SkipInstaller -WebViewDir "C:\Program Files (x86)\Microsoft\EdgeWebView\Application\158.0.4370.33"

# Instalador .exe de Inno (legacy)
.\windows\build.ps1 -CoreOnly -WithAI:$false

# Instalador online (~2 MB) con componentes descargables y manifiesto
.\windows\build-online.ps1 -Version 1.0.0 -BaseUrl https://mi-cdn/more-news/1.0.0
```

> Nota (2026-11-25): el Setup online de `dist\windows` es anterior al layout
> versionado (`versions\<v>` + junction `current`) y al motor `more-newsctl`;
> regenéralo con `windows\build-online.ps1` antes de publicar. `dist\` no se
> versiona: es salida de build.

Salidas: `dist\windows\MoreNews-Desktop-<versión>-x64.msi` (escritorio),
`dist\windows\MoreNews-Core-<versión>-x64.msi` (núcleo interno), además de los
`MoreNews-Setup-*.exe` de Inno si no se pasa `-SkipInstaller`.

### Instalación del MSI

El MSI copia los ficheros de forma declarativa en `C:\Program Files\MoreNews`; no
ejecuta `install.ps1`. Un *custom action* lanza `bin\more-newsctl.exe` (motor Go,
sin PowerShell), que genera `more-news.env`, inicializa PostgreSQL, aplica
`database\schema.sql` + semilla, registra los servicios WinSW y espera a
`/health`. Al desinstalar, `more-newsctl` para y elimina los servicios y el MSI
borra los ficheros; `C:\ProgramData\MoreNews` se conserva.

### Publicación automática (GitHub Actions)

`.github/workflows/windows.yml` compila el MSI en un runner de Windows y lo
publica como **GitHub Release**:

```bash
git tag v1.2.3
git push origin v1.2.3
```

El tag debe ser `vX.Y.Z` (el `ProductVersion` de un MSI no admite sufijos como
`-rc1`). El release recibe `MoreNews-*.msi` + `SHA256SUMS.txt` como assets. Si el
repositorio tiene configuradas las variables `MORENEWS_WEBVIEW2_CAB` y
`MORENEWS_WEBVIEW2_SHA256` (Settings → Secrets and variables → Actions →
Variables) se construye la edición de escritorio; si no, el núcleo con la SPA
en el navegador.

Para publicar sin crear un tag se lanza a mano (Actions → Windows Installer →
Run workflow) con `version` y `publish_release`, o con `with_desktop`,
`with_ai` y `with_tts` para variantes completas.

### Aviso de SmartScreen y firma

Cambiar de `.exe` a `.msi` **no elimina** el aviso «Windows protegió su PC»:
SmartScreen decide por reputación y firma del binario descargado, no por el
formato. Para que un MSI descargado no muestre el aviso hay que firmarlo con un
certificado de firma de código (Authenticode); uno EV da reputación inmediata.
El workflow firma el MSI automáticamente si existen los secretos
`MORENEWS_SIGN_PFX_BASE64` (PFX en base64) y `MORENEWS_SIGN_PFX_PASSWORD`; sin ellos el
release se publica sin firmar.

> Un MSI con el pack de IA completo pesa ~2,2-2,6 GB y **supera el límite de
> 2 GiB por asset de GitHub Releases**. Por eso el release de un tag es el
> núcleo (o escritorio sin IA); para distribuir la variante con IA usa otro
> host o el instalador online por componentes.

Para compilar solo los binarios, sin MSVC ni Inno Setup:

```bash
cd frontend && npm run build && cd ..
make windows        # bin/windows/*.exe con la SPA dentro (-tags webui)
```

Pruebas que no necesitan instalar nada:

```powershell
.\windows\tests\service-xml.tests.ps1     # XML de WinSW, filtrado de secretos
.\windows\tests\install-script.tests.ps1  # usuario de PostgreSQL y dumps SQL
cd backend; go test ./...                 # incluye la SPA embebida (-tags webui en CI)
```

El workflow `.github/workflows/windows.yml` se lanza a mano o con un tag `v*`:
comprueba paridad de `textclean`, pruebas de los dos módulos Go y la SPA
embebida, construye el MSI, lo instala en el runner, ejecuta
`more-newsctl verify` (y `MoreNews.exe --smoke-test` en la edición de escritorio),
lo desinstala para comprobar servicios/ficheros y publica el `.msi` con su
SHA-256.

## Instalación, actualización y desinstalación

El MSI es **100 % declarativo**: no contiene *custom actions* ni ejecuta
scripts. Copia los ficheros en `C:\Program Files\MoreNews`, crea los accesos
directos y registra el servicio **`MoreNewsBootstrap`** (WinSW, LocalSystem,
Automático). Windows Installer lo arranca al terminar (`ServiceControl
Start="install"`) y ese servicio ejecuta `bin\more-newsctl.exe` (motor Go, sin
PowerShell), que:

1. crea `%ProgramData%\MoreNews` con ACL restringida (SYSTEM, Administradores y
   NetworkService) y genera contraseña de PostgreSQL y `SECRET_KEY`
   (`more-news.env`); en una reinstalación conserva las credenciales existentes;
2. `initdb` con `scram-sha-256`, UTF-8 y locale `C`, `listen_addresses=127.0.0.1`
   y puerto 55432;
3. registra `MoreNewsPostgres` y espera a que acepte conexiones;
4. crea la base `morenews` y aplica el **esquema monolítico** (`database\schema.sql` + semilla)
   solo si `app.schema` no existe (en upgrades se conserva);
5. siembra `feeds.csv` si la tabla `feeds` está vacía;
6. activa las feature flags de los trabajos SQL disponibles;
7. escribe `more-news.env` y registra cada servicio con WinSW;
8. espera `http://127.0.0.1:8080/health`, escribe `install-ok.txt` y deja
   `MoreNewsBootstrap` en **Manual** para no repetir la inicialización en cada
   arranque (los servicios de la aplicación son Automáticos).

El MSI no espera a que termine la inicialización: `Start="install"` solo pide
al SCM que arranque el servicio. Si falla, el diagnóstico queda en
`bootstrap\MoreNewsBootstrap.*.log` y en `%ProgramData%\MoreNews\logs`. Al
desinstalar, el propio MSI para y elimina los servicios (`ServiceControl`) y
borra los ficheros; `C:\ProgramData\MoreNews` se conserva.

Si quieres que el instalador **ni siquiera pida arrancar** el servicio de
bootstrap (cero ejecución durante la instalación), compila con
`windows\build-msi.ps1 -NoStart`: la inicialización ocurrirá en el siguiente
arranque del equipo.

El `.exe` legacy de Inno Setup copia los ficheros y ejecuta `install.ps1`, que
hace el mismo trabajo con PowerShell.

Reparar o actualizar sin instalador (como administrador):

```powershell
# Instalación MSI (motor Go)
& "C:\Program Files\MoreNews\bin\more-newsctl.exe" install --in-place --app-dir "C:\Program Files\MoreNews"

# Instalación legacy de Inno Setup
powershell -ExecutionPolicy Bypass -File "C:\Program Files\MoreNews\install.ps1" -AppDir "C:\Program Files\MoreNews"
```

Conserva `pgdata`, `more-news.env`, la contraseña y `SECRET_KEY`; si `app.schema`
existe, conserva el esquema y vuelve a registrar los servicios. Si la base no
tiene `app.schema`, el script pide desinstalar y borrar `%ProgramData%\MoreNews`.

Desinstalar conserva `%ProgramData%\MoreNews` (base de datos, configuración y
audios). Borrar esa carpeta equivale a empezar de cero.

## Identidad de los servicios y secretos

Los servicios de la aplicación se registran como `NT AUTHORITY\NetworkService`,
no como `LocalSystem` (que es como los registraba la primera versión del
instalador). `MoreNewsPostgres` se queda con la cuenta que le da `pg_ctl register`
(LocalSystem): cambiarla exige desregistrar el servicio con la base en marcha y
no aporta nada, porque el proceso solo lee y escribe en `pgdata`.

Con esa cuenta:

- lectura sobre `C:\Program Files\MoreNews` y escritura solo en `ai\models`;
- lectura/escritura sobre `%ProgramData%\MoreNews` (base, logs, audios);
- `SECRET_KEY` y `TTS_API_KEY` **solo** llegan a `MoreNewsServer` y `MoreNewsTTS`; el
  resto de servicios no los ven en su entorno;
- `MORENEWS_ENV_FILE` (ruta a `more-news.env`) solo la recibe `MoreNewsServer`, como vía de
  reparación manual. Los workers reciben su configuración del XML de WinSW.

Si un equipo concreto no puede arrancar los servicios con esa cuenta,
`install.ps1 -ServiceAccount LocalSystem` los registra como antes y deja el
aviso en `install.log`; `verify.ps1` muestra la cuenta efectiva de cada
servicio. Es una degradación explícita, no el comportamiento por defecto.

## Logs y diagnóstico en cuenta estándar

`%ProgramData%\MoreNews\logs` y `install-ok.txt` son legibles por cualquier usuario
local; `more-news.env` y `pgdata` solo por SYSTEM, Administradores y NetworkService.

```powershell
powershell -File "C:\Program Files\MoreNews\verify.ps1" -AppDir "C:\Program Files\MoreNews"
```

Comprueba servicios (y su cuenta), `/health`, la SPA, `pg_dump` y `pg_isready`.
Sin elevación no puede leer `more-news.env`, así que omite pgvector, feeds y el
esquema con un aviso: ejecútalo como administrador para el diagnóstico
completo.

## Esquema monolítico

`database/schema.sql` es la única fuente de verdad. Se aplica **solo** sobre
una base vacía:

```powershell
psql -h 127.0.0.1 -p 55432 -U morenews -d morenews -v ON_ERROR_STOP=1 -f database\schema.sql
psql -h 127.0.0.1 -p 55432 -U morenews -d morenews -v ON_ERROR_STOP=1 -f database\seed\core.sql
```

No hay migraciones incrementales, `app.schema_migrations` ni `migrate.ps1`.
`app.schema` guarda una sola fila con la versión y el SHA-256 del esquema para
diagnóstico. Cada release se instala de cero: si la base no tiene `app.schema`,
el instalador se detiene y pide desinstalar y borrar `C:\ProgramData\MoreNews`.

En Linux, `more-newsctl db apply` aplica los mismos dos archivos
(`database/schema.sql` y `database/seed/core.sql`). Para desarrollo se recrea
la base; no se aplican parches sueltos.

**No se copia `PGDATA` de Linux.** Una base importada se restaura con
`pg_dump`/`pg_restore` o con la copia lógica que ofrece la propia aplicación.

## Panel de Sistema (administración)

La entrada **System** (`/admin/workers`) muestra en tiempo real:

- traducciones pendientes, hechas y con error, y el ritmo de los últimos 5 min;
- núcleos de CPU, RAM libre/total y disco libre;
- tabla de los 12 servicios `More News*` con su estado y botones **parar / iniciar /
  reiniciar**;
- configuración del traductor (CPU/GPU y número de workers);
- detección de GPU y preparación del pack CUDA.

`install.ps1` concede al servicio del API (`NetworkService`) los permisos
`RP`/`WP` sobre los servicios `More News*` para que el panel pueda arrancarlos y
pararlos sin elevar cada acción. `MoreNewsPostgres` y `MoreNewsServer` aparecen como
**protegidos**: pararlos desde el propio panel dejaría la base o la interfaz sin
servicio.

Al guardar la configuración, el backend escribe `CT2_DEVICE`,
`CT2_COMPUTE_TYPE` y `CT2_INTER_THREADS` en el XML de WinSW del traductor y
reinicia `MoreNewsTranslator`.

## GPU

El panel detecta NVIDIA con `nvidia-smi` (nombre, controlador y VRAM). Se
considera compatible con CTranslate2 CUDA si el controlador es 535 o superior y
hay al menos 4 GB de VRAM. Si no hay GPU, el traductor sigue en CPU.

Para preparar la traducción por GPU:

1. Publica un ZIP con las DLL de CUDA/cuBLAS/cuDNN y el runtime compatible en
   una URL accesible.
2. Define en el entorno del servicio `MoreNewsServer`:
   `MORENEWS_GPU_PACK_URL=https://.../more-news-gpu-pack.zip` y, opcionalmente,
   `MORENEWS_GPU_PACK_SHA256=<sha256>`.
3. En **System → GPU**, pulsa **Preparar GPU**. El backend descarga el ZIP,
   verifica el hash, lo extrae en `%ProgramData%\MoreNews\gpu\cuda`, escribe el
   marcador `pack.json` y configura el traductor con `CT2_DEVICE=cuda` y
   `CT2_COMPUTE_TYPE=int8_float16`.

En esta máquina de prueba (VirtualBox, sin NVIDIA) el panel muestra “No se
detecta NVIDIA” y el botón queda deshabilitado; el mecanismo está listo para
un equipo con GPU.

## Funcionamiento sin red

Tras la instalación, la búsqueda del corpus, la traducción, los embeddings, el
NER y el audio funcionan sin Internet: los modelos van dentro del paquete y los
workers usan `HF_HUB_OFFLINE=1`. La SPA no carga tipografías ni recursos
remotos. Solo necesitan red la ingesta RSS, el scraping, Wikipedia y el
descubrimiento de feeds.

## Límites conocidos

- **Escritorio**: requiere un runtime WebView2 x64: o una CAB *fixed version* y
  su SHA-256 (`-WebViewCab`/`-WebViewSha256`), o la carpeta de un runtime
  instalado (`-WebViewDir`). Sin ninguno solo se puede construir `-CoreOnly`
  (abre la SPA en el navegador).
- **Firma de código**: el MSI se firma solo si el workflow tiene los secretos
  `MORENEWS_SIGN_PFX_BASE64`/`MORENEWS_SIGN_PFX_PASSWORD`; sin certificado, Windows
  puede mostrar el aviso de SmartScreen al descargarlo.
- **TTS**: experimental en Windows (MeloTTS/Chatterbox/OpenVoice necesitan
  toolchain C++ y alguna rueda no oficial). Si falla, el build continúa sin TTS.
- **PDF**: `weasyprint` requiere GTK/Pango y queda fuera de la edición nativa.
- **Traducción**: `NLLB-200 distilled 600M` está bajo CC BY-NC 4.0; una
  distribución comercial necesita derechos compatibles o un modelo sustituto
  (ver §redistribución de la spec).
- **Assets de GitHub**: el MSI con el pack de IA completo supera el límite de
  2 GiB por asset de GitHub Releases; el release de un tag es el núcleo o la
  edición de escritorio sin IA. Para GPO/Intune el `.msi` sirve directamente.
- **Un solo equipo**: la caché es en memoria (`internal/cache/memory.go`), no
  hay Redis ni varias réplicas. `remote-worker` y los perfiles de
  monitorización/GPU son de la edición servidor.
