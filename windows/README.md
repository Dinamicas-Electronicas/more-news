# Instalador Windows (todo-en-uno)

Este directorio construye `RSS2-Core-x.y.z-x64.msi` /
`RSS2-Desktop-x.y.z-x64.msi` para Windows 11 x64 (WiX 5/6). El programa
`RSS2.exe` abre una ventana Win32 con WebView2 privado. El backend sirve la SPA
en `http://127.0.0.1:8080`. El MSI es 100 % declarativo (sin custom actions):
copia el payload y registra el servicio `RSS2Bootstrap`, que en el primer
arranque ejecuta `bin\rss2ctl.exe` (motor Go, sin PowerShell) para instalar
los servicios, PostgreSQL y el esquema. `-CoreOnly` genera una variante interna
que abre la SPA en el navegador. El `.exe` de Inno Setup se conserva como
alternativa legacy.

> Estado: el paquete y los scripts estan preparados y validados de sintaxis,
> pero **el build real (MSVC + Inno + VM) esta pendiente** de ejecutarse en
> Windows. La guia de operacion esta en [`docs/WINDOWS.md`](../docs/WINDOWS.md)
> y la checklist de aceptacion en `windows/VM-TEST.md`.

---

## Que instala

```
C:\Program Files\RSS2\
  RSS2.exe                    ventana de escritorio
  webview2\                   runtime privado de WebView2 x64
  bin\server.exe              API + SPA embebida + scheduler SQL
  bin\rss-ingestor.exe        ingestor RSS
  bin\{scraper,discovery,topics,wiki_worker,event_clustering}.exe
  bin\{sanitize,entityscan}.exe                utilidades manuales
  bin\related.exe             worker legacy (no se instala: lo cubre el SQL job)
  bin\winsw.exe               wrapper de servicios (WinSW 2.12, 640 KB)
  pgsql\                      PostgreSQL 16 portable + pgvector
  ai\                         Python 3.11 embeddable + workers + modelos
  init-db\                    migraciones .sql
  feeds.csv                   lista curada de fuentes
  entity_config.json
  install.ps1 migrate.ps1 seed-feeds.ps1 uninstall.ps1 verify.ps1
  service-xml.ps1             XML de WinSW de cada servicio (install.ps1 lo carga)

C:\ProgramData\RSS2\
  pgdata\                    base de datos (NO borrar)
  services\                  XML de WinSW de cada servicio
  logs\                      install.log + <Servicio>.{out,err}.log
  wiki_images\ tts_audio\ tts_voices\ tts_tmp\ models\
  rss2.env                   configuracion (contrasena y SECRET_KEY)
  install-ok.txt
```

Servicios (todos `Automatic`, reinicio automatico y logs rotados a 10 MB):

| Servicio | Que es |
|---|---|
| `RSS2Postgres` | base de datos (servicio nativo de PostgreSQL) |
| `RSS2Server` | API + SPA + scheduler SQL |
| `RSS2Ingestor` | ingesta RSS |
| `RSS2Scraper`, `RSS2Discovery`, `RSS2Topics`, `RSS2Wiki`, `RSS2EventClustering` | workers Go |
| `RSS2Langdetect`, `RSS2NER`, `RSS2Embeddings`, `RSS2Translator` | workers de IA (si hay AI pack) |
| `RSS2TTS` | voz (solo con `-WithTTS`) |

El scheduler de traducciones, `related` y `cooccurrences` **no** son servicios:
son funciones SQL ejecutadas por el backend (`internal/sqljobs`) y el instalador
activa sus feature flags. `sql_translation_scheduler` solo se activa si el
modelo NLLB esta presente.

Los workers de Windows se lanzan mediante `ai\run-worker.py`, que selecciona
la raíz del componente dentro del Python privado. La compilación comprueba
NER, embeddings y traducción usando los modelos empaquetados. Con `-WithTTS`
también prepara los recursos de voz y comprueba que cada motor genera un WAV
con el acceso a Hugging Face desactivado.

### Cuenta de los servicios y secretos

Los servicios se registran como `NT AUTHORITY\NetworkService` (PostgreSQL se
queda con la cuenta de `pg_ctl register`, LocalSystem) y reciben en su entorno solo lo que necesitan: `SECRET_KEY` y
`TTS_API_KEY` llegan únicamente a `RSS2Server` y `RSS2TTS`, y la ruta al
fichero de configuración (`RSS2_ENV_FILE`) solo al API. El XML de cada servicio
lo genera `service-xml.ps1`, que se prueba con
`powershell -File windows\tests\service-xml.tests.ps1` sin tocar la máquina.

Si en un equipo concreto la cuenta no arranca los servicios, el registro
degrada a `LocalSystem`, deja el aviso en `install.log` y lo muestra
`verify.ps1`. Detalle completo en [`docs/WINDOWS.md`](../docs/WINDOWS.md).

### Dependencias vendorizadas

`windows/vendor` evita depender de GitHub durante el build:

| Componente | Versión | Comprobación |
|---|---|---|
| `vendor/winsw.exe` | WinSW 2.12.0 | `build.ps1` verifica su SHA-256 (`-WinSWSha256`) |
| `vendor/pgvector` | 0.8.7 | se compila con `nmake /F Makefile.win` y debe producir `vector.dll` + `vector.control` |

Al actualizar cualquiera de los dos hay que cambiar la versión, el hash y el
inventario de este README en el mismo cambio.

---

## Variantes del paquete

| Variante | Comando | Tamaño orientativo |
|---|---|---|
| Núcleo sin IA | `build.ps1 -Msi -SkipInstaller -CoreOnly -WithAI:$false` | ~65 MB |
| Núcleo + IA | `build.ps1 -Msi -SkipInstaller -CoreOnly` | ~2,2 GB |
| Escritorio + IA | añade `-WebViewCab ... -WebViewSha256 ...` | ~2,6 GB |
| Escritorio + IA (runtime instalado) | añade `-WebViewDir $runtimeDir` | ~2,6 GB |
| Escritorio + IA + TTS | añade `-WithTTS` | ~5,5-7 GB |

Sin `-Msi` se genera el `.exe` de Inno Setup (`build.ps1 -CoreOnly -WithAI:$false`).
El pack de IA (langdetect, NER, embeddings y traductor NLLB) entra por defecto;
`-WithAI:$false` lo omite. TTS es opcional y experimental. La variante
escritorio + IA se instaló y verificó el 2026-11-24 (12 servicios,
`verify.ps1` correcto y `RSS2.exe --smoke-test` = 0).

## Instalador online

`build-online.ps1` trocea el payload en ZIP por componente, escribe
`payload-manifest.json` con SHA-256 y compila un Setup de ~2 MB que descarga,
verifica y extrae en tiempo de instalación:

```powershell
.\windows\build-online.ps1 -Version 1.0.0 -BaseUrl https://mi-cdn/rss2/1.0.0
```

Genera `dist\windows\components\rss2-<v>-<id>.zip` + `payload-manifest.json` +
`payload-files.csv` (inventario con el tamaño de cada uno de los ~31.500
ficheros), `dist\windows\stub\` y `dist\windows\RSS2-Setup-Online-<v>.exe`.

El Setup usa la página de descarga nativa de Inno (archivo, tamaño, velocidad,
porcentaje y SHA-256) y una página de progreso para PostgreSQL, migraciones y
servicios. El bootstrap (`bootstrap.ps1`) queda para modo silencioso y para
`-Offline -LocalDir`. Detalles y resultados de la prueba en
[`docs/INSTALACION-COMPLETA.md`](../docs/INSTALACION-COMPLETA.md).

## Release desde GitHub Actions

`.github/workflows/windows.yml` construye y prueba el MSI en
`windows-latest`. Al empujar un tag `vX.Y.Z` publica un GitHub Release con el
`.msi` y `SHA256SUMS.txt`:

```bash
git tag v1.2.3
git push origin v1.2.3
```

Un tag usa la edición de escritorio si existen las variables
`RSS2_WEBVIEW2_CAB`/`RSS2_WEBVIEW2_SHA256`; si no, el núcleo.
`workflow_dispatch` permite publicar a mano (`version` + `publish_release`) y
elegir `with_desktop`, `with_ai` y `with_tts`.

El MSI se firma si existen los secretos `RSS2_SIGN_PFX_BASE64` y
`RSS2_SIGN_PFX_PASSWORD`; sin firma, Windows puede mostrar el aviso de
SmartScreen al descargarlo (el formato `.msi` no lo evita por sí solo).

El MSI no contiene custom actions: instala ficheros y el servicio
`RSS2Bootstrap`, que inicializa PostgreSQL y el resto de servicios al
arrancar. Con `windows\build-msi.ps1 -NoStart` no se pide al SCM que lo
arranque durante la instalación; la inicialización ocurre al reiniciar.

---

## Construir

Requisitos en el equipo Windows de build:

- Go 1.26+ y Node 24+
- Visual Studio Build Tools (para compilar pgvector con `nmake`)
- .NET SDK 8+ (WiX se instala como herramienta global con `dotnet tool`)
- [Inno Setup 6 o 7](https://jrsoftware.org/isinfo.php) (`iscc`; solo para el `.exe` legacy)
- Conexion a Internet (PostgreSQL, WinSW y modelos se descargan en el build)

```powershell
# MSI de escritorio, con IA y TTS
.\windows\build.ps1 -Msi -SkipInstaller -WebViewCab $cab -WebViewSha256 $sha256 -WithTTS

# MSI de núcleo para diagnóstico
.\windows\build.ps1 -Msi -SkipInstaller -CoreOnly -WithAI:$false

# Edición de escritorio con detección de idioma y traducción CPU
.\windows\build-translation.ps1 -Output $translationPack -PythonArchive $pythonZip `
  -BuildPython $buildPython -ModelDirectory $preparedModels
.\windows\build.ps1 -Msi -SkipInstaller -WebViewCab $cab -WebViewSha256 $sha256 -TranslationPayload $translationPack
```

Para la edición de traducción, `$translationPack` debe ser una ruta nueva.
Usa el ZIP de Python embebido, un Python de build con pip y el directorio
de modelos locales que contiene `nllb-ct2` y `nllb-tokenizer`.

`$cab` apunta a una CAB x64 de WebView2 Fixed Version obtenida de Microsoft.
`$sha256` contiene su SHA-256 verificado. En GitHub Actions se puede usar una
URL HTTPS y configurar `RSS2_WEBVIEW2_CAB` y `RSS2_WEBVIEW2_SHA256` como
variables del repositorio. El equipo de build prepara estas entradas. El
usuario recibe el runtime dentro del instalador.
[Descarga de WebView2 Fixed Version](https://developer.microsoft.com/microsoft-edge/webview2/#download-section)

Salidas: `dist\windows\RSS2-Setup-<version>.exe` y, para el núcleo interno,
`dist\windows\RSS2-Setup-Core-<version>.exe`.

Tamanos orientativos: nucleo ~400-600 MB; AI pack base ~1,5-2 GB; traductor
NLLB ~2,4 GB; TTS ~2-4 GB. El build completo necesita ~15 GB libres.

El script:

1. compila el frontend y lo copia a `backend/internal/webui/dist`;
2. compila los binarios Go con `-tags webui` (SPA dentro del `.exe`);
3. descarga y **verifica** WinSW (`-WinSWSha256`) y PostgreSQL (`-PgSha256`,
   opcional pero recomendado en CI);
4. clona pgvector y lo compila con `nmake /F Makefile.win`;
5. construye el AI pack (`build-ai.ps1`) con Python embeddable y modelos;
6. copia `init-db\`, `feeds.csv`, `entity_config.json` y los scripts;
7. genera el instalador con Inno Setup.

Para probar sin MSVC/Inno: `make windows` (desde WSL/Git Bash, con
`frontend/dist` ya compilado) genera los `.exe` con la SPA dentro en
`bin\windows`. Sin `vector.dll` esa copia no sirve para busqueda semantica:
eso solo lo produce `build.ps1` con `nmake`.

---

## Instalacion (lo que hace el `.exe`)

Inno copia los ficheros, para los servicios de una instalacion anterior
(`PrepareToInstall`) y ejecuta `install.ps1`, que:

1. crea `%ProgramData%\RSS2` y genera contrasena de base (hex) y `SECRET_KEY`;
2. `initdb` con `scram-sha-256`, codificacion UTF8, locale ICU `es` (fallback a
   `C`), puerto **55432** y `listen_addresses=127.0.0.1`;
3. registra y arranca `RSS2Postgres`;
4. crea la base `rss` y aplica **solo las migraciones pendientes** con
   `migrate.ps1` (registro con checksum en `app.schema_migrations`);
5. siembra `feeds.csv` si la tabla `feeds` esta vacia;
6. activa las feature flags SQL disponibles;
7. escribe `rss2.env` (incluye `SERVER_HOST=127.0.0.1`, `PG_BIN_DIR`,
   `DOCKER_CONTROL_ENABLED=false`, `REDIS_URL=` vacio);
8. registra cada servicio con **WinSW** (no con `New-Service`: un `.exe` normal
   no implementa el protocolo del SCM y falla con el error 1053);
9. espera `http://127.0.0.1:8080/health` y **aborta con error visible** si no
   responde (el instalador muestra el codigo y la ruta del log).

Abrir la app: `http://127.0.0.1:8080` (acceso directo del instalador). El primer
usuario que se registre sera administrador.

### Actualizar / reparar

Ejecutar el instalador nuevo sobre el anterior o, sin instalador:

```powershell
powershell -ExecutionPolicy Bypass -File "C:\Program Files\RSS2\install.ps1" `
  -AppDir "C:\Program Files\RSS2"
```

Conserva `pgdata`, `rss2.env`, la contrasena y `SECRET_KEY`; solo aplica las
migraciones nuevas y reinstala los servicios. Para ver el estado del esquema:

```powershell
powershell -File "C:\Program Files\RSS2\migrate.ps1" -AppDir "C:\Program Files\RSS2" -Mode status
```

Si la base viene de una instalacion anterior al registro de migraciones o de la
edicion Docker (cuyo entrypoint aplica `init-db/` sin registrar nada), `apply`
se niega a correr encima. En ese caso, una sola vez:

```powershell
powershell -File "C:\Program Files\RSS2\migrate.ps1" -AppDir "C:\Program Files\RSS2" -Mode baseline
```

### Comprobar la instalacion

```powershell
powershell -File "C:\Program Files\RSS2\verify.ps1" -AppDir "C:\Program Files\RSS2"
```

Muestra la cuenta y el estado de cada servicio, `/health`, la SPA, `pg_dump`,
migraciones, feeds y noticias. Desde una cuenta estandar omite las
comprobaciones de base de datos (no puede leer `rss2.env`) con un aviso: para
el diagnostico completo hace falta elevacion.

### Utilidades de mantenimiento

```cmd
call "C:\Program Files\RSS2\bin\rss2-env.cmd"
cd /d "C:\Program Files\RSS2"
bin\sanitize.exe                 :: simulacro de limpieza de texto
bin\sanitize.exe -apply -requeue
bin\entityscan.exe               :: simulacro de entidades dudosas
bin\entityscan.exe -apply
bin\entityscan.exe -alertas -apply
```

---

## IA incluida (y sus limites)

`build-ai.ps1` instala un **Python 3.11 embeddable** con las ruedas de
`requirements-win.txt` y descarga los modelos durante el build. Los workers
corren como servicios; no hace falta Python en el sistema.

- **TTS es experimental en Windows**: MeloTTS/Chatterbox/OpenVoice necesitan
  toolchain C++ y algunas ruedas no oficiales. Si falla, el build sigue sin TTS.
- **PDF/informes** (`weasyprint`) quedan fuera: necesita GTK/Pango.
- Los modelos se descargan/convierten en el **build**, no en el equipo del
  usuario (el instalador es offline).
- Sin el modelo NLLB el instalador omite `RSS2Translator` y no activa el
  scheduler de traducciones; el resto de la app funciona.

---

## Puertos

| Puerto | Interface | Uso |
|---|---|---|
| 8080 | 127.0.0.1 | API + SPA |
| 55432 | 127.0.0.1 | PostgreSQL |
| 6000 | 127.0.0.1 | embeddings (interno) |
| 7000 | 127.0.0.1 | TTS (interno) |
| 18081-18085 | 127.0.0.1 | health de los workers Go |

No se abre ningun puerto en la LAN ni se crean reglas de firewall.

---

## Que NO incluye

- **Docker**: no se usa en ningun punto del paquete.
- **Redis**: la cache es en memoria (`internal/cache/memory.go`).
- **remote-worker**: cliente de traduccion distribuida; no aplica a una
  instalacion local.
- **nginx**: el propio `server.exe` sirve la SPA.

---

## Desinstalar

El desinstalador para y elimina todos los servicios `RSS2*`, desregistra
PostgreSQL y borra los ficheros del programa. **Conserva**
`%ProgramData%\RSS2` (base de datos y configuracion). Borrarla a mano si se
quiere empezar de cero.

---

## Notas y problemas conocidos

- **Servicios**: si algo no arranca, revisa
  `%ProgramData%\RSS2\logs\<Servicio>.err.log` y `install.log`. Los servicios se
  gestionan con `services.msc` o `sc.exe`.
- **Puerto 8080 ocupado**: el instalador se detiene con un mensaje claro antes
  de tocar la base.
- **pgvector**: si `CREATE EXTENSION vector` falla, el build no copio
  `vector.dll`/`vector.control` a `pgsql\`. Recompilar con `nmake`.
- **Antivirus/SmartScreen**: el `.exe` no esta firmado todavia; Windows puede
  pedir confirmacion. La firma y el inventario de componentes son la fase de
  publicacion de `specs/11-windows-desktop/spec.md` (§5).
- **MSI**: hoy se genera un instalador `.exe` (Inno Setup). Para despliegue
  corporativo por GPO/Intune hace falta un wrapper MSI; no esta incluido.
