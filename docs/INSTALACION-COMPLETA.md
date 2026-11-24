# Plan — Instalación completa de RSS2 en Windows

**Estado**: propuesta (2026-11-24). El instalador actual ya incluye escritorio,
WebView2 y el pack de IA; falta TTS y convertir la descarga en un flujo por
componentes.

## 1. Objetivo

Que `RSS2-Setup-<versión>.exe` deje una instalación **completa y autónoma**:

- binarios Go (API, ingestor, scraper, discovery, topics, wiki, clustering),
- PostgreSQL 16 portable + pgvector,
- SPA embebida y ventana `RSS2.exe` con WebView2 privado,
- IA base: langdetect, NER y embeddings,
- traductor NLLB-200 (CTranslate2 int8),
- **TTS** (MeloTTS, OpenVoice, Chatterbox) y sus pesos,
- `feeds.csv`, `entity_config.json`, migraciones y scripts.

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
| `core` | 9 binarios Go + SPA + scripts + migraciones + feeds | ~65 MB | ~150 MB |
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
  "app": "rss2",
  "version": "1.0.0",
  "min_windows": "10.0.22000",
  "components": [
    {
      "id": "core",
      "required": true,
      "url": "https://.../rss2-1.0.0-core.zip",
      "sha256": "…",
      "size": 68123456,
      "dest": "payload"
    },
    {
      "id": "ai-base",
      "required": false,
      "url": "https://.../rss2-1.0.0-ai-base.zip",
      "sha256": "…",
      "size": 1610612736,
      "dest": "payload/ai"
    }
  ]
}
```

- `required` distingue lo imprescindible (core, pgsql) de lo opcional (IA, TTS).
- Cada artefacto se verifica con **SHA-256** antes de extraer.
- Opcional: firmar el manifiesto (Authenticode o minisign) y verificar en el
  bootstrap.

### 3.2 Flujo del Setup

1. Comprobaciones: Windows 11 x64, admin, puertos 8080/55432 libres, disco.
2. El usuario elige componentes (por defecto: core + pgsql + webview2 + IA).
3. Descarga con **BITS** (`Start-BitsTransfer`) o `curl.exe` con reanudación:
   - reintentos con backoff, timeout por artefacto, progreso por componente;
   - caché local (`%ProgramData%\RSS2\cache`) para reinstalar sin red.
4. Verifica SHA-256 y extrae a `payload\` (staging) con `Expand-Archive`/`tar`.
5. Ejecuta el `install.ps1` actual (initdb, migraciones, feeds, servicios,
   health check).
6. Si algo falla: borra staging, conserva `pgdata` si ya existía y devuelve el
   código de error visible (el Setup ya devuelve 9 con mensaje y ruta del log).
7. Limpia la caché solo si el usuario lo pide (`/PURGECACHE`).

### 3.3 Cambios en `install.ps1`

Nuevos parámetros, sin romper el uso actual:

```powershell
install.ps1 -AppDir "C:\Program Files\RSS2" `
            [-PayloadDir "D:\rss2-payload"] `
            [-DownloadBase "https://.../releases/1.0.0"] `
            [-Components core,pgsql,webview2,ai-base,translator,tts] `
            [-Offline]
```

- `-PayloadDir`: instala desde una carpeta local (modo offline/air-gapped).
- `-Offline`: prohíbe cualquier descarga; falla claro si falta un artefacto.
- `-Components`: permite "solo núcleo", "sin TTS", etc.
- Compatibilidad: sin parámetros se comporta como hoy (payload ya extraído).

### 3.4 Inno Setup

- `installer.iss` pasa de copiar 4,5 GB a copiar el stub (~60 MB) y delegar.
- Página `wpReady` con checklist de componentes y tamaño total; `TDownloadWizardPage`
  o una página propia con barra de progreso y botón Cancelar.
- `[Files]` solo: `bootstrap.ps1`, `payload-manifest.json`, `installer.ps1` y
  licencias. Todo lo demás lo baja el bootstrap.
- El Setup sigue siendo **sin firma** hasta que haya certificado; documentar
  SmartScreen.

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
- `scripts/prepare_tts_models.sh` con `RSS2_TTS_NATIVE_BUILD=1` y Git Bash.
- `verify-tts.py`: cada motor debe generar un WAV con `HF_HUB_OFFLINE=1`.
- `ai\TTS_INSTALLED` activa el servicio `RSS2TTS` en `install.ps1`.

Riesgos: ruedas nativas en Windows, modelos grandes, tiempo de verificación y
calidad. Por eso el plan lo trata como **componente opcional** (`tts`) y el
instalador debe poder completarse sin él (comportamiento actual del repo).

## 5. Fases

| Fase | Trabajo | Estimación |
|---|---|---|
| F1 | Empaquetar core/pgsql/webview2/ai-base/translator y publicar manifiesto + hashes en CI | 1-2 días |
| F2 | `bootstrap.ps1` (descarga, hash, extracción, caché, reanudación) y parámetros de `install.ps1` | 1-2 días |
| F3 | Integración en Inno (página de componentes/progreso, cancelar, rollback) | 1 día |
| F4 | Empaquetar TTS y verificar los tres motores; marcar `TTS_INSTALLED` | 2-4 días |
| F5 | Pruebas: VM limpia, red lenta, proxy, sin red (`-Offline`), reanudación, upgrade, desinstalación | 2 días |
| F6 | Documentación, README y release | 0,5 día |

## 6. Criterios de aceptación

- Instalación limpia con red: 12-13 servicios `Running` (12 + TTS), `verify.ps1`
  "Todo correcto", ventana `RSS2.exe --smoke-test` = 0.
- Instalación `-Offline` desde carpeta: idéntica, sin accesos a Internet.
- Un artefacto corrupto o un corte de red no deja servicios ni base a medias:
  el Setup devuelve error y el desinstalador limpia.
- Reinstalación/upgrade conserva `pgdata`, `rss2.env` y `SECRET_KEY`.
- Hash incorrecto ⇒ se rechaza el artefacto con mensaje claro.
- Desinstalación elimina servicios y binarios; conserva `ProgramData` (datos).

## 7. Decisiones abiertas

1. ¿TTS dentro del paquete por defecto o componente opcional? (recomendado:
   opcional, marcado como experimental).
2. ¿Hosting de artefactos: GitHub Releases o CDN propio?
3. ¿Firma de código del `.exe` y del manifiesto? (SmartScreen).
4. ¿Caché de artefactos en `ProgramData` o en `%TEMP%`?
5. ¿Instalador online también para la edición Core (diagnóstico)?
