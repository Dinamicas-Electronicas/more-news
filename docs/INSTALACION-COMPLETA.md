# Plan — Instalación completa de More News en Windows

**Estado**: F1-F3 implementadas y probadas (2026-11-24). El instalador online
descarga los componentes con manifiesto y SHA-256; quedan TTS (F4) y la matriz
completa de pruebas (F5).

### Nota de estado (2026-11-25)

- El **instalador nativo** `windows/setup` (F3) está verificado: pide UAC con
  manifiesto propio, reinstala desde cero con `more-newsctl install --fresh` y
  muestra el paso a paso con una tarjeta explicativa. Ver
  `windows/setup/README.md`.
- El artefacto **online** descrito en §8.4 es del 2026-11-24 y es anterior al
  layout versionado (`versions\<v>` + junction `current`) y al motor
  `more-newsctl`; hay que regenerarlo con `windows\build-online.ps1` antes de
  publicarlo. Los SHA-256 de §8.2 cambian al reempaquetar.
- `dist\` no se versiona (`.gitignore`): los `.exe` y `components\*.zip` son
  salida de build. En git están las fuentes y los scripts que los generan.
- El instalador necesita credenciales de administrador; una sesión estándar
  (token medio) no puede elevarse sin que el usuario acepte el UAC.

## 1. Objetivo

Que `MoreNews-Setup-<versión>.exe` deje una instalación **completa y autónoma**:

- binarios Go (API, ingestor, scraper, discovery, topics, wiki, clustering),
- PostgreSQL 16 portable + pgvector,
- SPA embebida y ventana `MoreNews.exe` con WebView2 privado,
- IA base: langdetect, NER y embeddings,
- traductor NLLB-200 (CTranslate2 int8),
- **TTS** (MeloTTS, OpenVoice, Chatterbox) y sus pesos,
- `feeds.csv`, `entity_config.json`, `database/schema.sql` y scripts.

Dos modos posibles:

| Modo | Qué es | Tamaño instalador | Red al instalar |
|---|---|---|---|
| **Offline total** | Todo dentro del `.exe` | ~5,5-7 GB | No |
| **Online por componentes** (recomendado) | Stub + manifiesto + descargas verificadas | ~60-80 MB | Sí (una vez) |
| **Híbrido** | Base offline + IA/TTS descargables | ~2,7 GB | Opcional |

Hoy ya existe la variante **escritorio + IA** (2.618 MB) y funciona; este plan
cubre el resto y el flujo de descarga.

## 2. Artefactos y tamaños medidos

| Componente | Contenido | Comprimido | Instalado |
|---|---|---|---|
| `core` | 9 binarios Go + SPA + scripts + esquema + feeds | ~65 MB | ~150 MB |
| `pgsql` | PostgreSQL 16 portable (bin/lib/share/include) | ~380 MB | ~1,1 GB |
| `pgvector` | `vector.dll` + SQL (se compila en el build) | <1 MB | ~5 MB |
| `webview2` | Runtime fijo WebView2 x64 | ~130-250 MB (CAB) | ~770 MB |
| `ai-base` | Python 3.11 embeddable + torch + spaCy + modelos NER/embeddings | ~1,5 GB | ~2,9 GB |
| `translator` | NLLB-200 600M → CTranslate2 int8 + tokenizer | ~600 MB | ~700 MB |
| `tts` | Motores + pesos Chatterbox/OpenVoice/MeloTTS | ~2,5-3,5 GB | ~4-6 GB |

Disco recomendado en destino: **16 GB libres** (instalación + extracción
temporal). Pico durante la instalación: ~1,6× el tamaño instalado.

## 3. Diseño del instalador online (recomendado)

### 3.1 Manifiesto

`payload-manifest.json` publicado junto al `.exe`:

```json
{
  "schema": 1,
  "app": "more-news",
  "version": "1.0.0",
  "generated_at": "2026-11-24T19:26:00",
  "components": [
    {
      "id": "core",
      "title": "Núcleo: binarios, SPA, scripts y feeds",
      "url": "https://.../more-news-1.0.0-core.zip",
      "sha256": "…",
      "size": 137019392,
      "required": true,
      "default": true,
      "order": 1
    },
    {
      "id": "ai-base",
      "title": "IA base: Python, langdetect, NER, embeddings",
      "url": "https://.../more-news-1.0.0-ai-base.zip",
      "sha256": "…",
      "size": 2644520960,
      "required": false,
      "default": true,
      "order": 4
    }
  ]
}
```

- Cada ZIP contiene rutas relativas a la raíz de instalación (`bin\`, `pgsql\`,
  `ai\`, `webview2\`, `MoreNews.exe`), así que se extrae directo en `{app}`.
- `required` distingue lo imprescindible (core, pgsql) de lo opcional
  (IA, traductor, TTS); `default` decide qué viene marcado.
- Cada artefacto se verifica con **SHA-256** antes de extraer.
- Opcional: firmar el manifiesto (Authenticode o minisign) y verificar en el
  bootstrap.

### 3.2 Flujo del Setup

Lo que hace hoy el bootstrap:

1. Inno comprueba Windows 11 x64 y admin (`PrivilegesRequired=admin`); el
   usuario elige componentes (core, PostgreSQL y WebView2 implícitos + IA,
   traductor y, cuando exista, TTS).
2. `bootstrap.ps1` lee `payload-manifest.json` y, por cada componente:
   - reutiliza el ZIP si ya está en `%TEMP%\more-news-cache` y su SHA-256 coincide;
   - si no, lo copia de `-LocalDir` (offline) o lo descarga con `curl.exe`
     (`--retry 3`, reanudación con `-C -`);
   - verifica el SHA-256 y extrae **directamente** en `{app}` con `tar.exe`.
3. Ejecuta el `install.ps1` actual (initdb, esquema, feeds, servicios,
   health check).
4. Si un componente **requerido** falla, el Setup devuelve 9 con mensaje y la
   ruta de `install.log`; si falla uno opcional, se omite con aviso. No hay
   staging temporal: un fallo deja ficheros extraídos que el desinstalador
   elimina.
5. La caché se conserva para reinstalar sin red; se puede borrar a mano.

### 3.3 Parámetros del bootstrap

`install.ps1` no cambia: sigue esperando el payload ya extraído. La descarga y
selección viven en `bootstrap.ps1`:

```powershell
bootstrap.ps1 -Manifest payload-manifest.json -Dest "C:\Program Files\MoreNews" `
              -Components core,pgsql,webview2,ai-base,translator,tts `
              [-BaseUrl "https://.../releases/1.0.0"] `
              [-LocalDir "D:\more-news-payload"] `
              [-CacheDir "$env:TEMP\more-news-cache"] `
              [-Offline]
```

- `-Manifest` / `-Dest`: manifiesto y carpeta destino (obligatorios).
- `-Components`: lista explícita; por defecto los `default: true` del manifiesto.
- `-BaseUrl`: sustituye el host de las URLs del manifiesto.
- `-LocalDir`: instala desde una carpeta local (modo offline/air-gapped).
- `-Offline`: prohíbe cualquier descarga; falla claro si falta algo requerido.
- `-CacheDir`: caché de ZIP verificados (por defecto `%TEMP%\more-news-cache`).

### 3.4 Inno Setup

Implementado en `windows/installer-online.iss`:

- `[Files]` solo copia el stub: `bootstrap.ps1`, `run-install.ps1`,
  `install.ps1`, `uninstall.ps1`, `verify.ps1`,
  `seed-feeds.ps1`, `service-xml.ps1`, `payload-manifest.json` y licencias
  (~2 MB de Setup).
- `[Components]` ofrece IA base y traductor (TTS cuando exista el artefacto).
  Las descripciones llevan el tamaño de descarga y el instalado.
- **Página de descarga nativa** (`TDownloadWizardPage`): lista cada ZIP con su
  nombre, tamaño, bytes descargados, velocidad y porcentaje, y **verifica el
  SHA-256** de cada archivo. La pantalla *Ready* muestra la lista de
  componentes y el total a descargar.
- La extracción la hace Inno (`extractarchive`) durante la instalación normal,
  con su barra de progreso; el bootstrap solo se usa en modo silencioso.
- `run-install.ps1` + `install.ps1 -ProgressFile` alimentan una segunda página
  de progreso con las fases: PostgreSQL, configuración, esquema, feeds,
  servicios y health check.
- Si falla, `GetCustomSetupExitCode` devuelve **9** y un mensaje con la ruta de
  `install.log`; los servicios se detienen antes de copiar nada.
- El Setup sigue siendo **sin firma** hasta que haya certificado; documentar
  SmartScreen.
- Pendiente: rollback del staging (un fallo deja ficheros extraídos y el
  desinstalador los limpia).

### 3.5 Publicación

- CI (`.github/workflows/windows.yml`) genera los ZIP por componente, calcula
  SHA-256, escribe `payload-manifest.json` y los sube a **GitHub Releases**
  (o CDN propio).
- Versionado semántico; el manifiesto de la última release es el que consume
  el stub.
- Nunca se publican modelos con licencia incompatible (NLLB es CC BY-NC 4.0).

## 4. TTS: qué falta y cómo entra

Requisitos reales del repo:

- Python 3.11 embeddable + `requirements-tts-win.txt` (librosa, soundfile,
  diffusers, conformer, s3tokenizer, resemble-perth, spacy-pkuseg, pykakasi…).
- MeloTTS (git, con dependencias), OpenVoice y Chatterbox (`--no-deps`).
- Pesos: Chatterbox ~3,2 GB, OpenVoice ~130 MB, MeloTTS (cache HF).
- `scripts/prepare_tts_models.sh` con `MORENEWS_TTS_NATIVE_BUILD=1` y Git Bash.
- `verify-tts.py`: cada motor debe generar un WAV con `HF_HUB_OFFLINE=1`.
- `ai\TTS_INSTALLED` activa el servicio `MoreNewsTTS` en `install.ps1`.

Riesgos: ruedas nativas en Windows, modelos grandes, tiempo de verificación y
calidad. Por eso el plan lo trata como **componente opcional** (`tts`) y el
instalador debe poder completarse sin él (comportamiento actual del repo).

## 5. Fases

| Fase | Trabajo | Estado |
|---|---|---|
| F1 | Empaquetar core/pgsql/webview2/ai-base/translator y publicar manifiesto + hashes | 🟡 `build-online.ps1` genera todo; falta publicar en CI/CDN |
| F2 | `bootstrap.ps1` (descarga, hash, extracción, caché, reanudación) | ✅ |
| F3 | Integración en Inno (componentes, progreso, rollback) | 🟡 componentes y ejecución ✅; progreso propio/rollback pendiente |
| F4 | Empaquetar TTS y verificar los tres motores; marcar `TTS_INSTALLED` | ⏳ |
| F5 | Pruebas: VM limpia, red lenta, proxy, sin red (`-Offline`), reanudación, upgrade, desinstalación | 🟡 local OK; pendiente VM/offline |
| F6 | Documentación, README y release | 🟡 README y plan actualizados |

## 6. Criterios de aceptación

- Instalación limpia con red: 12-13 servicios `Running` (12 + TTS), `verify.ps1`
  "Todo correcto", ventana `MoreNews.exe --smoke-test` = 0.
- Instalación `-Offline` desde carpeta: idéntica, sin accesos a Internet.
- Un artefacto corrupto o un corte de red no deja servicios ni base a medias:
  el Setup devuelve error y el desinstalador limpia.
- Reinstalación: cada release se instala **de cero**. No se migran datos entre
  versiones: se desinstala, se borra `%ProgramData%\MoreNews` y se instala la nueva.
- Hash incorrecto ⇒ se rechaza el artefacto con mensaje claro.
- Desinstalación elimina servicios y binarios; `ProgramData` se conserva, pero
  el flujo de release lo borra para arrancar limpio.

## 7. Decisiones abiertas

1. ¿TTS dentro del paquete por defecto o componente opcional? (recomendado:
   opcional, marcado como experimental). → **Pendiente (F4)**.
2. ¿Hosting de artefactos: GitHub Releases o CDN propio? → **Pendiente**; el
   manifiesto ya acepta cualquier URL o `-BaseUrl`.
3. ¿Firma de código del `.exe` y del manifiesto? (SmartScreen). → **Pendiente**
   de certificado.
4. ¿Caché de artefactos en `ProgramData` o en `%TEMP%`? → **`%TEMP%\more-news-cache`**
   (se puede borrar sin tocar los datos de la app).
5. ¿Instalador online también para la edición Core (diagnóstico)? → **Pendiente**;
   hoy `build-online.ps1` asume la variante de escritorio (`webview2` requerido).

## 8. Implementación (2026-11-24)

### 8.1 Ficheros

| Fichero | Función |
|---|---|
| `windows/build-online.ps1` | Empaqueta el payload en ZIP por componente (`tar.exe`, sin recompresión), calcula SHA-256, escribe `payload-manifest.json`, prepara el stub y compila el Setup con Inno |
| `windows/bootstrap.ps1` | Descarga/verifica/extrae los componentes seleccionados; caché, reanudación, `-Offline` y `-LocalDir` |
| `windows/installer-online.iss` | Setup mínimo (~2 MB); `[Components]` para IA/traductor y llamada al bootstrap + `install.ps1` desde `ssPostInstall` |
| `windows/desktop/build.ps1` | Nuevo `-RuntimeDir`: acepta un runtime WebView2 instalado (Evergreen) en vez de la CAB fija, con la misma verificación de firma Microsoft y x64 |
| `windows/build.ps1` | Nuevos `-WebViewDir` / `MORENEWS_WEBVIEW2_DIR`, excluyentes con `-WebViewCab` |

`bootstrap.ps1` usa `tar.exe` de Windows 11 (ZIP creado en modo *store*, así que
la extracción es copia directa). La descarga usa `curl.exe` con `-C -` para
reanudar y 3 reintentos; si el `.part` no se puede reanudar, empieza de cero.
Un artefacto opcional que falla se omite con aviso; uno requerido aborta.

### 8.2 Artefactos generados

Servidos en la prueba desde `dist\windows\components`:

| Componente | ZIP (descarga) | Instalado | Ficheros | SHA-256 |
|---|---:|---:|---:|---|
| `core` | 130,7 MB | 130,6 MB | 98 | `679092d666ce9b51ec370daff3759c3fa11cba34cd8d21ab0114d4847ca6d7e3` |
| `pgsql` | 156,0 MB | 155,0 MB | 4.175 | `20738f0f65897dfcb8ed87af5dda10cdb5b084fec6ce25dec5513ddf947a6278` |
| `webview2` | 1.150,8 MB | 1.150,5 MB | 919 | `8e49e544a23f80badac169fe74b8caf322c211510a8d3e7e4ed4e565edaa5564` |
| `ai-base` | 2.522,0 MB | 2.514,5 MB | 26.388 | `5e848440da27636f468d17f640e15d2fe9f0fdb4d7cf803001ec86739272b295` |
| `translator` | 630,4 MB | 630,4 MB | 7 | `9070b554b0633daccf5759a50316f82295570b79697f1038bf949ffede111d9e` |
| **Total** | **4.590,0 MB** | **4.581,0 MB** | **31.587** | — |
| `MoreNews-Setup-Online-1.0.0.exe` | 2,0 MB | — | — | ver §8.4 |

Los SHA-256 cambian al reempaquetar; el manifiesto es la fuente de verdad.
`payload-files.csv` (en `components\`) lista los 31.587 ficheros con su tamaño
instalado, para auditar qué ocupa cada cosa.

El pack de IA se reparte en `ai-base` (Python, torch, spaCy, NER, embeddings) y
`translator` (NLLB-200 CTranslate2 int8 + tokenizer); `ai-base` excluye
`ai/translator`, `ai/models/nllb-*` y los pesos de TTS.

### 8.3 Cómo construir y probar

```powershell
# Payload de escritorio ya construido en dist\windows\payload-desktop
.\windows\build-online.ps1 -Version 1.0.0 -BaseUrl https://mi-cdn/more-news/1.0.0
# Prueba local: sirve dist\windows\components y apunta el manifiesto a localhost
python -m http.server 8899 --bind 127.0.0.1 --directory dist\windows\components
```

El instalador pasa a `bootstrap.ps1` los componentes elegidos:
`core,pgsql,webview2` + `ai-base` si se marca IA + `translator` + `tts`.

### 8.4 Resultado de las pruebas (2026-11-24)

Artefacto final: `MoreNews-Setup-Online-1.0.0.exe`, **2,48 MB**, SHA-256
`D217DD5A2BC0E26C6662A3E8DD329BAA5DEADC59F3227D41DFB752170BEDC8F4`.

Instalación en silencio con `/COMPONENTS=ai,translator` desde
`http://127.0.0.1:8899`:

- `EXITCODE=0` y `C:\ProgramData\MoreNews\install-ok.txt` con
  `service_account=NT AUTHORITY\NetworkService`.
- **12/12 servicios `Running`**, incluidos `MoreNewsLangdetect`, `MoreNewsNER`,
  `MoreNewsEmbeddings` y `MoreNewsTranslator`.
- `MoreNews.exe --smoke-test` = **0** (ventana WebView2).
- `GET /health` = 200; base **nueva**: 43.036 noticias y 1.625 feeds en los
  primeros minutos, traducciones en curso.
- Búsqueda semántica = 200 (los primeros intentos dan 500 mientras el worker de
  embeddings carga el modelo, ~3 min; no es un fallo de la instalación).
- `verify.ps1` (variante offline del mismo payload) = “Todo correcto”, 74
  esquema 1.0.0 y pgvector.
- Interfaz verificada con capturas: la página **Componentes** muestra
  “deteccion”, “instalados” y el aviso **4581 MB de app + ~1,5 GB de base**;
  la página **Destino** exige **5,88 GB** libres; **Ready** resume 4589 MB de
  descarga y 4581 MB instalados. Todos los textos del instalador van en ASCII
  (sin acentos) para evitar el mojibake que producía leer los `.iss` como ANSI.

Modo **offline** (`-Offline -LocalDir`): los 5 componentes se copian de la
carpeta local, se verifican y extraen (`EXIT=0`, `ai\python.exe`,
`ai\models\nllb-ct2\model.bin` y `MoreNews.exe` presentes). La primera pasada
destapó un fallo: el bootstrap omitía los componentes opcionales antes de
mirar `-LocalDir`; corregido y revalidado.

**Hash incorrecto**: con un SHA-256 alterado en el manifiesto, el bootstrap
aborta con “Checksum incorrecto…” y no extrae nada.

**Desinstalación y release limpio**: `unins000.exe /VERYSILENT` → exit 0,
0 servicios y `C:\Program Files\MoreNews` eliminado. **No se conservan datos entre
releases**: el flujo borra `C:\ProgramData\MoreNews` y la instalación arranca con
base nueva (con el esquema monolítico y sin recuperación de `pgdata`).

### 8.5 Pendiente

- **F4 TTS**: empaquetar `ai/TTS_INSTALLED` + pesos y añadir el componente
  `tts` al `.iss` (la línea está comentada).
- **F5**: probar corte de red a mitad, proxy, y una VM limpia (offline y hash
  corrupto ya están probados).
- Servir los artefactos desde un host real (GitHub Releases/CDN) y publicar el
  `payload-manifest.json` junto al Setup.
- Instalador online para la variante Core.
