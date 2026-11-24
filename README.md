# 🌐 RSS2 — Agregador Multilingüe de Noticias RSS

> **Tu ventana al mundo**: noticias de miles de fuentes internacionales,
> traducidas automáticamente al español.

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](./LICENSE)
[![Go](https://img.shields.io/badge/Go-1.27+-00ADD8.svg)](https://golang.org/)
[![React](https://img.shields.io/badge/React-18-61DAFB.svg)](https://reactjs.org/)
[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-16%20%2B%20pgvector-336791.svg)](https://www.postgresql.org/)
[![Docker](https://img.shields.io/badge/Docker-Compose-2496ED.svg)](https://docs.docker.com/compose/)
[![Tests](https://github.com/Dinamicas-Electronicas/rss2/actions/workflows/ci.yml/badge.svg)](https://github.com/Dinamicas-Electronicas/rss2/actions/workflows/ci.yml)

**Desarrollado por [Dinámicas Electrónicas](mailto:dinamicas.electronicas@gmail.com)** ·
[Repositorio](https://github.com/Dinamicas-Electronicas/rss2) ·
[Licencia MIT](./LICENSE)

---

## 📑 Índice

- [Qué es RSS2](#-qué-es-rss2)
- [Inicio rápido](#-inicio-rápido)
- [Instalación en Windows](#-instalación-en-windows-edición-nativa)
- [Instalación por componentes](#instalación-por-componentes)
- [Arquitectura](#️-arquitectura)
- [Pipeline de datos](#-pipeline-de-datos)
- [Endpoints principales](#-endpoints-principales)
- [Noticiario por voz (TTS)](#️-noticiario-por-voz-tts)
- [Comandos de desarrollo](#️-comandos-de-desarrollo)
- [Estructura del proyecto](#-estructura-del-proyecto)
- [Configuración](#-configuración)
- [Solución de problemas](#-solución-de-problemas)
- [Autoría](#-autoría)
- [Licencia](#-licencia)

---

## 🎯 Qué es RSS2

RSS2 es un **agregador de noticias RSS inteligente** que:

- 🌐 **Recolecta** noticias de miles de fuentes RSS/Atom de todo el mundo
- 🌍 **Detecta** automáticamente el idioma de cada noticia
- 🇪🇸 **Traduce** al español usando NLLB (No Language Left Behind) de Meta
- 👤 **Extrae** personas, organizaciones y temas mencionados (NER)
- 🔗 **Relaciona** noticias similares usando embeddings semánticos
- 📚 **Enriquece** con información de Wikipedia
- 📊 **Muestra** tendencias y alertas de actividad inusual
- ❤️ **Permite** guardar favoritos y crear listas personalizadas
- 🎙️ **Narra** un informativo en voz: busca, elige, revisa el guion y genera el audio

Todo en un **único puerto**: `:8888`

---

## 🚀 Inicio Rápido

### Requisitos

- Docker Engine 24+ con Docker Compose v2 (`docker compose`)
- 4 vCPU y 8 GB de RAM libres (16 GB si vas a usar el noticiario por voz)
- ~30 GB de disco para las imágenes (torch, spaCy, modelos) + la base de datos
- Salida a internet en el primer arranque (modelos NLLB, spaCy y embeddings)

### Un solo comando

```bash
git clone https://github.com/Dinamicas-Electronicas/rss2.git
cd rss2
./deploy.sh
```

`deploy.sh` deja el sistema funcionando sin pasos manuales:

| Paso | Qué hace |
|------|----------|
| 1 | Crea `.env` con contraseñas aleatorias si no existe (permisos `600`) |
| 2 | Crea `data/`, `models/` y `hf_cache/` |
| 3 | Construye las imágenes en orden (backend primero: 7 workers Go lo reutilizan) |
| 4 | Levanta la BD e importa `feeds.csv` antes de arrancar el ingestor |
| 5 | Levanta el resto del stack y espera a que la API responda |

La primera ejecución tarda **20–40 minutos**: compila torch/spaCy y, al
arrancar el traductor, descarga y convierte NLLB a CTranslate2 (~2,4 GB) en
`models/nllb-ct2`. Las siguientes usan la caché y tardan minutos.

Cuando termina:

🌐 **Frontend**: http://localhost:8888  
📡 **API REST**: http://localhost:8888/api  
🩺 **Salud**: http://localhost:8888/api/stats

> El **primer usuario que se registre queda como administrador**. El ingestor
> empieza a traer noticias en su primer ciclo (unos minutos después del
> arranque); hasta entonces la portada está vacía.

Opciones: `./deploy.sh --with-tts`, `--no-seed`, `--no-build`, `--help`.

### Despliegue manual (equivalente)

```bash
# 1. Crear y revisar la configuración
cp .env.example .env
# Rellena POSTGRES_PASSWORD, REDIS_PASSWORD, SECRET_KEY y GRAFANA_PASSWORD
# (o ejecuta ./scripts/bootstrap-env.sh para generarlas al azar).

# 2. Construir en dos pasos (backend primero)
docker compose build --pull backend
docker compose build --pull frontend ingestor translator translation-scheduler ner embeddings

# 3. Levantar
docker compose up -d

# 4. Cargar las fuentes RSS
./scripts/seed-feeds.sh

# 5. Comprobar que todo está sano
make verify
```

`make verify` revisa contenedores, endpoints (`/api/stats`, `/api/news`,
`/api/feeds`…) y que haya feeds y noticias en la base. Es de solo lectura y
sale con código ≠ 0 si algo falla.

`docker compose build --pull && docker compose up -d` también funciona en un clon limpio: todas las
imágenes que comparten varios servicios tienen etiqueta fija (`rss2-backend`,
`rss2-pyworkers`, `rss2-translator`), así que Compose no intenta descargarlas
de Docker Hub.

> Usa siempre `--pull` al reconstruir: sin él Docker reutiliza la etiqueta local
> de `python:3.11-slim-bookworm`, `node:24-alpine`, `golang:1.27-alpine`, etc.,
> y el redespliegue no aplica los parches de seguridad de la imagen base.

---

## 🪟 Instalación en Windows (edición nativa)

RSS2 se empaqueta como instalador para Windows 11 x64: sin Docker, sin Redis
y sin nginx. El Setup instala PostgreSQL 16 portable con pgvector, registra
cada componente como servicio de Windows (WinSW), embebe la SPA dentro de
`server.exe` y, en la variante de escritorio, abre la aplicación en una ventana
propia con WebView2 privado.

Hay dos formatos de entrega:

| Formato | Qué es | Tamaño |
|---|---|---|
| **Offline** | un único `.exe` con todo dentro | 2,6 GB (escritorio + IA) |
| **Online** | Setup + componentes descargados con manifiesto y SHA-256 | Setup 2 MB + 4,6 GB |

El Setup online muestra la **página de descarga nativa**: cada archivo, su
tamaño, lo descargado, la velocidad y el porcentaje, verificando el SHA-256.
Antes de instalar resume los componentes y el total; después muestra el avance
de PostgreSQL, migraciones, feeds y servicios. El inventario completo de los
31.587 ficheros instalados queda en `components\payload-files.csv`.

| Variante | Contenido |
|---|---|
| **Core** | API + SPA + PostgreSQL + workers Go (~65 MB) |
| **Core + IA** | añade langdetect, NER, embeddings y traductor NLLB |
| **Escritorio** | añade `RSS2.exe` + WebView2 privado |
| **Escritorio + TTS** | añade el noticiario por voz (experimental, aún no empaquetado) |

La variante de escritorio con IA está instalada y verificada: 12 servicios
`Running`, `verify.ps1` → “Todo correcto”, `RSS2.exe --smoke-test` = 0,
74 migraciones y búsqueda semántica 200. El **Setup online** se probó con un
servidor HTTP local (2 MB + 4,6 GB de componentes) y dio el mismo resultado.

El panel **System** (`/admin/workers`) muestra las traducciones pendientes y su
ritmo, CPU/RAM/disco, el estado de los 12 servicios con botones para parar,
iniciar o reiniciar (excepto PostgreSQL y el API, protegidos), la configuración
de workers CPU/GPU y la detección de GPU. Si hay una NVIDIA compatible, permite
descargar el pack CUDA/cuDNN y cambiar el traductor a GPU; sin GPU sigue en CPU.

### Instalar

1. Ejecuta `RSS2-Setup-<versión>.exe` (offline) o `RSS2-Setup-Online-<versión>.exe`
   y acepta el UAC. Los instaladores van **sin firma**: SmartScreen puede pedir
   confirmación.
2. En el online, marca los componentes (IA y traductor vienen activados) y
   acepta: descarga los ZIP, verifica su SHA-256 y los extrae con el manifiesto.
3. El Setup crea `%ProgramData%\RSS2`, inicializa la base en el puerto **55432**,
   aplica las migraciones, siembra `feeds.csv` y registra/arranca los servicios.
   Si el API no responde en `/health`, aborta con código 9 y deja la ruta de
   `install.log`.
4. Abre **RSS2** desde el menú Inicio o el acceso directo. El primer usuario
   que se registre será administrador.
5. Diagnóstico: `powershell -File "C:\Program Files\RSS2\verify.ps1" -AppDir "C:\Program Files\RSS2"`.
6. Desinstalar elimina servicios y binarios y conserva `%ProgramData%\RSS2`.
   **Cada release se instala de cero**: no hay migración de datos entre
   versiones; borra esa carpeta antes de instalar la siguiente.

### Construir

```powershell
.\preparar-entorno.ps1        # comprueba Go, Node, MSVC e Inno Setup (6 o 7)
.\preparar-entorno.ps1 -Instalar

.\windows\build.ps1 -CoreOnly -WithAI:$false                    # núcleo sin IA
.\windows\build.ps1 -CoreOnly                                   # núcleo + IA
.\windows\build.ps1 -WebViewCab $cab -WebViewSha256 $sha256     # escritorio + IA
.\windows\build.ps1 -WebViewDir $runtimeDir                     # ídem con runtime instalado
.\windows\build.ps1 -WebViewDir $runtimeDir -WithTTS            # + voz
```

El instalador **online** se genera a partir de un payload ya construido:

```powershell
.\windows\build-online.ps1 -Version 1.0.0 -BaseUrl https://mi-cdn/rss2/1.0.0
# deja dist\windows\components\*.zip + payload-manifest.json y
# dist\windows\RSS2-Setup-Online-1.0.0.exe (2 MB)
```

- Qué instala, servicios, puertos, cuentas y límites:
  [`docs/WINDOWS.md`](docs/WINDOWS.md)
- Contrato de aceptación: [`specs/11-windows-desktop/spec.md`](specs/11-windows-desktop/spec.md)
- Checklist en VM limpia: [`windows/VM-TEST.md`](windows/VM-TEST.md)

### Instalación por componentes

El Setup online descarga cada componente (`core`, `pgsql`, `webview2`,
`ai-base`, `translator` y, cuando esté, `tts`) con manifiesto y verificación
SHA-256. `bootstrap.ps1` admite `-Offline -LocalDir` para equipos sin red.
Detalles, tamaños, hashes, fases y criterios:
[`docs/INSTALACION-COMPLETA.md`](docs/INSTALACION-COMPLETA.md).

Solo los binarios, sin MSVC ni Inno Setup: `make windows` (deja `bin/windows/*.exe`
con la SPA dentro). Las migraciones de la base nativa se aplican con
`migrate.ps1`; en la edición Docker, con `make migrate` / `make migrate-status`.

---

## 🏗️ Arquitectura

```
                         INTERNET
                            │
                            ▼
┌─────────────────────────────────────────────────────────────────┐
│                        RSS2 SYSTEM                               │
│                                                                  │
│  ┌──────────────┐      ┌──────────────────────────────────┐    │
│  │   INGESTOR   │────▶│           POSTGRES DB             │    │
│  │     (Go)      │      │    + pgvector (búsqueda vectorial) │    │
│  │  Cada 8 min   │      │                                   │    │
│  └──────────────┘      └──────────────────────────────────┘    │
│                                  │                               │
│                                  ▼                               │
│  ┌──────────────────────────────────────────────────────────┐   │
│  │                    WORKERS (en paralelo)                 │   │
│  │                                                           │   │
│  │  ┌────────────┐  ┌────────────┐  ┌────────────────┐     │   │
│  │  │ langdetect │  │translator │  │  embeddings     │     │   │
│  │  │ Detecta    │  │  NLLB-200 │  │  sentence-     │     │   │
│  │  │  idioma    │  │  CPU/GPU  │  │  transformers │     │   │
│  │  └────────────┘  └────────────┘  └────────────────┘     │   │
│  │                                                           │   │
│  │  ┌────────────┐  ┌────────────┐  ┌────────────────┐     │   │
│  │  │    NER     │  │    wiki    │  │   related      │     │   │
│  │  │   spaCy    │  │  Wikipedia │  │   coseno SQL   │     │   │
│  │  │   NER      │  │  resumen   │  │                │     │   │
│  │  └────────────┘  └────────────┘  └────────────────┘     │   │
│  │                                                           │   │
│  │  ┌────────────┐  ┌────────────┐  ┌────────────────┐     │   │
│  │  │  topics    │  │  scraper   │  │  discovery     │     │   │
│  │  │ categoría  │  │enriquece   │  │ nuevos feeds   │     │   │
│  │  │   país     │  │ resumenes  │  │               │     │   │
│  │  └────────────┘  └────────────┘  └────────────────┘     │   │
│  └──────────────────────────────────────────────────────────┘   │
│                                  │                               │
│                                  ▼                               │
│  ┌──────────────────────────────────────────────────────────┐   │
│  │              API Go (Puerto interno :8080)                │   │
│  └──────────────────────────────────────────────────────────┘   │
│                                  │                               │
│                                  ▼                               │
│  ┌──────────────────┐      ┌──────────────────────────────┐    │
│  │   FRONTEND       │◀────│   NGINX GATEWAY (:8888)      │    │
│  │   (React SPA)    │      │   Un único puerto público    │    │
│  └──────────────────┘      └──────────────────────────────┘    │
│                                                                  │
└─────────────────────────────────────────────────────────────────┘
```

### Componentes Principales

#### 🔙 Backend (Go)

- **API REST** (`backend/cmd/server/`) — Puerto interno :8080
- **Workers Go** compilados como binarios separados:
  - `/scraper` — Enrichment de resúmenes cortos
  - `/discovery` — Descubrimiento de nuevos feeds RSS
  - `/topics` — Categorización y detección de país
  - `/wiki` — Resúmenes e imágenes de Wikipedia
  - `/related` — Cálculo de noticias relacionadas

#### 🎨 Frontend (React)

- **SPA** con Vite + TypeScript + Tailwind CSS
- **Páginas**:
  - Portada con carrusel y tendencias
  - Búsqueda con filtros avanzados
  - Entidades populares (red de personas/orgs)
  - Radar de trends
  - Cobertura global (mapa mundial)
  - Evolución temporal de entidades
  - Alertas de actividad inusual
  - Perfil de usuario con favoritos y listas

#### 🐍 Workers Python

| Worker | Tecnología | Función |
|--------|-----------|---------|
| `langdetect` | langdetect | Detecta idioma de noticias |
| `translation-scheduler` | psycopg | Encola traducciones pendientes |
| `translator` | CTranslate2 + NLLB-200 | Traduce al español |
| `ner` | spaCy (`es_core_news_lg`) | Extrae entidades nombradas |
| `embeddings` | sentence-transformers | Genera embeddings multilingües |
| `event-clustering` | pgvector | Agrupa noticias por historia (tendencias) |
| `tts` | Chatterbox V3 + MeloTTS + OpenVoice V2 | Narra noticias aprobadas (ver [spec 10](specs/10-tts/spec.md)) |

#### 🗄️ Datos

- **PostgreSQL 16** + **pgvector** — Base de datos principal
- **Redis** — Caché y rate limiting
- **nginx** — Gateway API (un solo puerto :8888)

---

## 📊 Pipeline de Datos

```
feeds RSS
    │
    ▼
┌─────────────────┐
│    INGESTOR     │  Cada 8 min: descarga feeds, inserta noticias
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│   LANGDETECT    │  Detecta idioma (¿en? ¿ja? ¿ru? ¿pt?...)
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│ TRANSLATION     │  Crea jobs pendientes en tabla traducciones
│  SCHEDULER     │
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│  TRANSLATOR     │  NLLB-200: traduce contenido → español
│   (CPU/GPU)     │
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│      NER        │  spaCy: extrae personas, orgs, temas
│    (spaCy)      │
└────────┬────────┘
         │
         ├──────────────────┐
         ▼                  ▼
┌─────────────────┐  ┌─────────────────┐
│   EMBEDDINGS    │  │      WIKI       │
│ sentence-trans.  │  │   Wikipedia     │
└────────┬────────┘  └────────┬────────┘
         │                   │
         ▼                   │
┌─────────────────┐         │
│    RELATED      │         │
│  coseno SQL     │         │
└────────┬────────┘         │
         │                   │
         ▼                   ▼
┌─────────────────────────────────────────┐
│              news_topics                 │
│         categorías + país                 │
└─────────────────────────────────────────┘
```

---

## 🔌 Endpoints Principales

### Noticias

| Método | Ruta | Descripción |
|--------|------|-------------|
| GET | `/api/news` | Lista de noticias con paginación |
| GET | `/api/news/:id` | Detalle de una noticia |
| GET | `/api/feeds` | Lista de feeds |

### Entidades

| Método | Ruta | Descripción |
|--------|------|-------------|
| GET | `/api/entities` | Entidades populares |
| GET | `/api/entities/news?valor=&tipo=` | Noticias de una entidad |
| GET | `/api/entities/graph?tipo=` | Grafo de co-ocurrencias |

### Búsqueda

| Método | Ruta | Descripción |
|--------|------|-------------|
| GET | `/api/search?q=` | Búsqueda con filtros (`translated_only`, semántica, dedup) |
| GET | `/api/entities` | Entidades populares (NER + estadísticas) |

### Estadísticas

| Método | Ruta | Descripción |
|--------|------|-------------|
| GET | `/api/stats` | Estadísticas globales |
| GET | `/api/countries` | Países disponibles |
| GET | `/api/categories` | Categorías disponibles |

### Usuario

| Método | Ruta | Descripción |
|--------|------|-------------|
| POST | `/api/auth/register` | Registro |
| POST | `/api/auth/login` | Login |
| GET | `/api/favorites` | Favoritos |
| GET | `/api/lists` | Listas del usuario |

### Alertas

| Método | Ruta | Descripción |
|--------|------|-------------|
| GET | `/api/alerts` | Lista de alertas |
| POST | `/api/alerts/:id/read` | Marcar leída |
| POST | `/api/alerts/read-all` | Marcar todas leídas |

### Narración / Noticiario (TTS)

Todas requieren autenticación. Las de voces propias y la aprobación final del
audio exigen rol de administrador.

| Método | Ruta | Descripción |
|--------|------|-------------|
| GET | `/api/tts/status` | Estado del motor de voz |
| GET | `/api/tts/voices` | Voces disponibles (base, clones y hablantes registrados) |
| GET | `/api/tts/speakers` | Hablantes del modelo base (256 en el español) |
| POST | `/api/tts/speakers` | Registrar un hablante del modelo como voz |
| POST | `/api/tts/voices` | Registrar una muestra de voz propia (multipart, admin) |
| DELETE | `/api/tts/voices/:id` | Eliminar una voz y su muestra (admin) |
| GET | `/api/tts/voices/:id/quality` | Informe de calidad de la muestra (admin) |
| GET | `/api/tts/trends` | Historias consolidadas y temas en tendencia |
| GET | `/api/tts/scripts` | Listar guiones (filtros: `status`, `noticia_id`) |
| POST | `/api/tts/scripts` | Crear un guion en borrador |
| POST | `/api/tts/scripts/prepare` | Preparar (o reutilizar) los guiones de varias noticias para revisarlos |
| GET | `/api/tts/scripts/:id` | Detalle del guion |
| PUT | `/api/tts/scripts/:id` | Guardar el texto revisado por el editor |
| POST | `/api/tts/scripts/:id/status` | Aprobar (`approved`) o rechazar (`rejected`) un guion |
| GET | `/api/tts/jobs` | Tareas de locución |
| POST | `/api/tts/jobs` | Encolar una locución (idempotente) |
| GET | `/api/tts/jobs/:id` | Estado de la tarea |
| POST | `/api/tts/jobs/:id/cancel` | Cancelar una tarea en cola |
| GET | `/api/tts/audios` | Audios generados |
| GET | `/api/tts/audios/:id` | Metadatos del audio |
| GET | `/api/tts/audios/:id/file` | Descargar el WAV |
| POST | `/api/tts/audios/:id/status` | Aprobar o rechazar el audio (admin) |
| GET | `/api/tts/bulletins` | Noticiarios |
| POST | `/api/tts/bulletins` | Crear un noticiario a partir de noticias o guiones |
| GET | `/api/tts/bulletins/:id` | Noticiario con sus items y el manifiesto de offsets |
| GET | `/api/tts/bulletins/:id/file` | Audio del noticiario |
| POST | `/api/tts/bulletins/:id/approve` | Aprobar el contenido y encolar las narraciones |
| POST | `/api/tts/bulletins/:id/status` | Aprobar o rechazar el audio final (admin) |

---

## 🎙️ Noticiario por voz (TTS)

Subsistema opcional que convierte noticias en un **informativo hablado**:
buscas las noticias, eliges las que van, corriges el texto y generas el audio.

Todo pasa por la web: **http://localhost:8888/noticiario** (icono de micrófono
en el menú lateral).

### Qué hace

| Paso | Qué ocurre |
|------|-----------|
| 1. **Buscar** | Por palabra clave o por tendencia, con filtros pensados para el informativo. |
| 2. **Elegir** | Las noticias del informativo, ordenadas (el orden es el de locución). |
| 3. **Revisión** | El texto completo de cada noticia, editable, con caracteres y duración estimada. |
| 4. **Procesar** | Se guarda lo corregido, se crea el noticiario y se encola la locución. |
| 5. **Descargar** | El WAV montado, pendiente de aprobación editorial. |

### Dos puertas de control editorial

1. **Aprobar y generar las narraciones** — el editor aprueba el *contenido*.
2. **Aprobar** (administrador) — se aprueba el *audio* montado.

Nada se publica ni se distribuye automáticamente: el audio nace en
`pending_review` y el servicio no tiene ningún endpoint de publicación.

### Búsquedas para hilar el informativo

| Filtro | Efecto |
|--------|--------|
| Ventana temporal | `6h`, `24h`, `7d`, `30m` o una fecha ISO (`2026-10-20`). Por defecto **7 días**. |
| Orden | `reciente` (por defecto) o `relevancia` (`ts_rank` sobre el vector de búsqueda). |
| Texto mínimo | Filtra las noticias demasiado cortas para locutar. |
| Una por tema | `dedup=cluster`: se queda con la noticia principal de cada historia, no con las cinco fuentes que la cuentan. |
| Tema | Filtra por los temas detectados (`news_topics`). |
| Semántica | Búsqueda por significado (embeddings + pgvector). |

En **Por tendencia** se listan las historias con más cobertura periodística
(cada cluster es una historia, con su noticia representativa ya traducida, el
número de medios y su importancia: `breaking`, `major`, `normal`, `minor`) y
los temas en tendencia.

> Las historias dependen del worker `event-clustering`, que agrupa por
> similitud de embeddings. Si la tabla `event_clusters` está vacía, el
> endpoint devuelve solo los temas.

### Voces y velocidad

- **Voz**: la voz por defecto de **Chatterbox** (motor por defecto, 23
  idiomas), la base en español (`es-base`), cualquiera de los **256
  hablantes** del modelo, las voces con embedding precalculado (`ov-es`,
  `ov-en-us`, …) o un clone tuyo registrado con una muestra de audio.
- **Velocidad**: 0,7x–1,5x desde la interfaz (0,5x–2,0x por API). El mismo
  texto a 1,0x tarda 60 s y a 1,3x 48 s.
- La velocidad forma parte de la clave de idempotencia: la misma noticia
  locutada más rápido es una narración distinta.

```bash
# Ver los hablantes del modelo y registrar uno como voz
curl -s http://localhost:8888/api/tts/speakers -H "Authorization: Bearer $TOKEN"
curl -s -X POST http://localhost:8888/api/tts/speakers \
  -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -d '{"speaker_id": 42, "engine": "melotts"}'
```

> Las voces del modelo no han pasado un control de calidad editorial: son
> hablantes de un corpus amplio y algunas pueden tener ruido de fondo.
> Pruébalas antes de usarlas en producción.

### Clonar tu propia voz

1. Graba entre 3 y 60 s de voz limpia, en mono y a 22,05 kHz o más.
2. Activa `TTS_ALLOW_VOICE_UPLOAD=1` en `.env` y reinicia el servicio.
3. Sube la muestra (administrador):

```bash
curl -X POST http://localhost:8888/api/tts/voices \
  -H "Authorization: Bearer $TOKEN" \
  -F "sample=@mi-voz.wav" -F "slug=mi-voz" -F "display_name=Mi voz"
```

4. Comprueba la calidad y úsala en el noticiario:

```bash
curl http://localhost:8888/api/tts/voices/2/quality -H "Authorization: Bearer $TOKEN"
```

Las muestras viven en `./data/tts_voices`, un volumen que **no publica
ningún servidor web**, y borrarlas es siempre una operación explícita.

> OpenVoice **aproxima** el timbre: no reproduce con exactitud el acento, la
> prosodia ni la expresividad de la persona. Cualquier valoración de calidad
> debe apoyarse en comparaciones auditivas controladas, no en la descripción
> del modelo.

### Requisitos y tiempos

- CPU (por defecto): 3 CPU y 4 GB para el contenedor `tts`.
- Velocidad de locución: ~1,5x el tiempo real en esta máquina (2,7 millones
  de noticias, ~1,5x). Un noticiario de 5 noticias de 2 minutos son ~10
  minutos de generación. La cola es asíncrona: el audio se monta solo cuando
  llega la última pieza.
- El audio se guarda en `./data/tts_audio`; en la base solo queda la ruta y
  los metadatos (nunca blobs).

---

## 🛠️ Comandos de Desarrollo

### Go (Backend)

```bash
make all          # Deps + build completo
make deps         # go mod download + tidy
make build        # Compilar binarios → bin/
make clean        # Limpiar bin/
make test         # Tests en backend/ y rss-ingestor-go/
make parity       # Verificar que textclean es idéntico en ambos módulos
```

### Workers Go (local)

```bash
make run-scraper     DB_HOST=localhost DB_PORT=5432 DB_NAME=rss DB_USER=rss DB_PASS=rss
make run-discovery   DB_HOST=localhost DB_PORT=5432 DB_NAME=rss DB_USER=rss DB_PASS=rss
make run-topics      DB_HOST=localhost DB_PORT=5432 DB_NAME=rss DB_USER=rss DB_PASS=rss
make run-related     DB_HOST=localhost DB_PORT=5432 DB_NAME=rss DB_USER=rss DB_PASS=rss RELATED_SLEEP=10
```

### Frontend

```bash
cd frontend
npm install        # Instalar dependencias
npm test           # Tests con vitest
npm run build      # Build producción
npm run dev        # Desarrollo
```

### Docker

```bash
# Primera vez: construir en dos pasos (backend primero)
docker compose build --pull backend
docker compose build --pull frontend ingestor translator translation-scheduler ner embeddings

# O simplemente:
./deploy.sh

# Iniciar todo (sin reconstruir)
docker compose up -d

# Ver logs
docker compose logs -f backend

# Reiniciar un servicio
docker compose restart backend
```

### Narración (TTS)

```bash
make tts-models     # Descarga los pesos (Chatterbox V3 + OpenVoice V2 + MeloTTS ES)
make tts-test-db    # Crea la base de pruebas (rss_tts_test)
make tts-test       # Tests del subsistema (no necesitan modelo ni pesos)
make tts-test PYTHON=/ruta/a/python   # Si tu python3 no tiene las dependencias
```

Los tests de integración necesitan `TEST_DATABASE_URL`:

```bash
export TEST_DATABASE_URL="postgres://rss:<password>@<host>:5432/rss_tts_test"
make tts-test
```

---

## 📁 Estructura del Proyecto

```
rss2/
├── backend/                  # API Go + workers compilados
│   ├── cmd/
│   │   ├── server/          # API REST (main.go)
│   │   ├── scraper/         # Worker: enrichment
│   │   ├── discovery/        # Worker: nuevos feeds
│   │   ├── topics/          # Worker: categorización
│   │   ├── wiki/            # Worker: Wikipedia
│   │   ├── related/         # Worker: noticias relacionadas
│   │   └── event_clustering/# Worker: agrupación por historia (tendencias)
│   ├── internal/
│   │   ├── handlers/        # Handlers HTTP
│   │   ├── models/          # Modelos de datos
│   │   ├── cache/           # Redis cache
│   │   └── db/              # Conexión PostgreSQL
│   └── Dockerfile
│
├── frontend/                 # SPA React
│   ├── src/
│   │   ├── pages/           # Páginas (Home, Search, Noticiario, etc.)
│   │   ├── components/      # Componentes reutilizables
│   │   ├── services/         # Llamadas API
│   │   └── hooks/           # React hooks
│   └── Dockerfile
│
├── workers/                  # Workers Python
│   ├── ner/                 # Named Entity Recognition
│   ├── langdetect/           # Detección de idioma
│   ├── translation-scheduler/# Scheduler de traducciones
│   ├── embeddings/           # Embeddings semánticos
│   ├── tts/                  # Servicio de voz (motor, guiones, noticiario)
│   ├── tts_worker.py         # Punto de entrada del servicio de voz
│   └── tests/                # Tests del subsistema TTS
│
├── translator/               # Worker de traducción NLLB
│
├── scripts/                  # Utilidades de operación
│   ├── bootstrap-env.sh      # Crea .env con credenciales aleatorias
│   ├── seed-feeds.sh         # Importa feeds.csv (idempotente)
│   ├── prepare_tts_models.sh # Descarga los pesos del motor de voz
│   └── setup_tts_test_db.sh  # Base de datos de pruebas del TTS
│
├── init-db/                  # Scripts SQL de inicialización (orden alfabético)
│   ├── 00-complete-schema.sql # Schema base + extensión pgvector
│   ├── 01.schema.sql          # Tablas mínimas idempotentes
│   ├── 02-…-04-*.sql          # Continentes, categorías y países
│   ├── 05-…-70-*.sql          # Migraciones incrementales
│   └── 99_stable_keys.sql     # Claves ISO/estables
│
├── migrations/               # Migraciones para bases ya existentes
│
├── specs/                    # Especificaciones
│   ├── 00-architecture/      # Arquitectura del sistema
│   ├── 01-system-overview/  # Visión general
│   ├── 05-api-backend/     # Contratos API
│   ├── 10-tts/              # Narración por voz (TTS)
│   ├── constitution.md       # Reglas obligatorias
│   └── plan.md              # Roadmap
│
├── deploy.sh                 # Despliegue en un paso
├── feeds.csv                 # Fuentes RSS iniciales (1.655)
├── nginx.conf                # Configuración nginx
├── docker-compose.yml        # Orquestación Docker
├── Dockerfile.tts            # Imagen del servicio de voz (Python + torch CPU)
├── Makefile                  # Comandos de desarrollo
├── .env.example              # Variables de entorno ejemplo
└── README.md                # Este archivo
```

Los datos de ejecución viven en `data/` (Postgres, Redis, audios, imágenes),
los modelos en `models/` y la caché de HuggingFace en `hf_cache/`. Los tres
están en `.gitignore` y se crean solos en el primer despliegue.

---

## 🔧 Configuración

### Variables de Entorno

| Variable | Descripción | Requerido |
|---------|-------------|-----------|
| `POSTGRES_PASSWORD` | Contraseña PostgreSQL | ✅ |
| `REDIS_PASSWORD` | Contraseña Redis (sin ella Redis no arranca) | ✅ |
| `SECRET_KEY` | Clave para JWT (el backend no arranca sin ella) | ✅ |
| `GRAFANA_PASSWORD` | Admin de Grafana (perfil `monitoring`) | No |
| `RSS2_PORT` | Puerto público de nginx (default: `8888`) | No |
| `BACKEND_PORT` | Puerto del API para remote workers (default: `8080`) | No |
| `DB_HOST` | Host PostgreSQL (default: db) | No |
| `DB_PORT` | Puerto PostgreSQL (default: 5432) | No |
| `REDIS_URL` | URL Redis (default: redis://:pwd@redis:6379) | No |
| `TTS_API_KEY` | Clave compartida backend ↔ servicio de voz | No |
| `TTS_ENGINES` | Motores de voz activos (default: `chatterbox,melotts,openvoice`) | No |
| `TTS_ENGINE` | Motor por defecto (default: `chatterbox`) | No |

### Narración de noticias (TTS)

El subsistema de síntesis de voz es **opcional** y no se activa por defecto.
Permite buscar noticias, elegir las de un informativo y generar un noticiario
audio con la voz en español.

```bash
# 1. Preparar los pesos (fuera del arranque del servicio; ~5 GB)
make tts-models

# 2. Arrancar el servicio (perfil opcional; interno, no publica puertos)
docker compose --profile tts up -d --build tts

# 3. Esquema en bases ya existentes
docker compose exec -T db psql -U rss -d rss < migrations/add_tts.sql
```

O directamente `./deploy.sh --with-tts` (construye el resto del stack y el
servicio de voz en la misma pasada).

El perfil `tts` no se levanta con `docker compose up -d`: la imagen instala
torch y tres motores y es la más pesada del proyecto. Si no está activo, los
endpoints `/api/tts/*` responden `503` y el resto de la aplicación funciona
igual.

En una base nueva, `init-db/57-add-tts.sql` se aplica solo.

#### Variables del servicio `tts`

| Variable | Default | Descripción |
|----------|---------|-------------|
| `TTS_API_KEY` | vacío | Clave compartida con el backend (`X-API-Key`). **Defínela en producción.** |
| `TTS_PORT` | `7000` | Puerto de la API interna (no publicado). |
| `TTS_ENGINES` | `chatterbox,melotts,openvoice` | Motores activos: `chatterbox`, `melotts`, `openvoice`. |
| `TTS_ENGINE` | `chatterbox` | Motor por defecto. |
| `TTS_MELO_LANGUAGE` | `ES` | Idioma del modelo base (MeloTTS). |
| `TTS_MELO_SPEAKER_ID` | `0` | Hablante del modelo (español = 0). |
| `TTS_CHATTERBOX_T3_MODEL` | `v3` | Peso del transformador multilingüe (`v3`, `v2`). |
| `TTS_CHATTERBOX_LANGUAGE` | `es` | Idioma por defecto de Chatterbox. |
| `TTS_CHATTERBOX_EXAGGERATION` | `0.5` | Expresividad de Chatterbox. |
| `TTS_CHATTERBOX_CFG_WEIGHT` | `0.5` | Fuerza del clasificador de Chatterbox. |
| `TTS_DEVICE` | `cpu` | `cpu` o `cuda`. |
| `TTS_TORCH_THREADS` | `2` | Hilos de torch. No cambiar sin medir. |
| `TTS_MAX_SCRIPT_CHARS` | `8000` | Límite de longitud de un guion. |
| `TTS_MAX_ATTEMPTS` | `2` | Reintentos por tarea. |
| `TTS_SLEEP_IDLE` | `5` | Espera entre polls de la cola (s). |
| `TTS_JOB_TIMEOUT_SECONDS` | `3600` | Antigüedad a partir de la cual una tarea en marcha se reencola. |
| `TTS_ALLOW_VOICE_UPLOAD` | `0` | `1` habilita el registro de muestras propias. |
| `TTS_BUILTIN_VOICES` | `es-base` | Voces del motor sin audio de referencia. |

#### Variables del backend `backend`

| Variable | Default | Descripción |
|----------|---------|-------------|
| `TTS_URL` | `http://tts:7000` | Dirección del servicio de voz. |
| `TTS_ENGINE` | `chatterbox` | Motor por defecto de los trabajos que no piden otro. |
| `TTS_API_KEY` | vacío | Debe coincidir con la del servicio. |
| `TTS_AUDIO_PATH` | `/app/data/tts_audio` | Volumen (solo lectura) con los audios generados. |
| `TTS_MAX_SCRIPT_CHARS` | `8000` | Límite de longitud de un guion. |

Detalle completo: [`docs/TTS.md`](docs/TTS.md) · [`specs/10-tts/`](specs/10-tts/spec.md)

### Perfiles Docker Compose

```bash
# Perfil por defecto (CPU): ingesta, traducción, NER, embeddings, API y web
docker compose up -d

# Con el noticiario por voz (antes: make tts-models)
docker compose --profile tts up -d --build tts

# Con GPU (traductor NVIDIA)
docker compose --profile gpu up -d

# Con monitoreo (Prometheus + Grafana)
docker compose --profile monitoring up -d

# Grafana accesible en http://localhost:3001 (solo loopback)
docker compose -f docker-compose.yml -f docker-compose.local.yml \
  --profile monitoring up -d
```

---

## 🐛 Solución de Problemas

### El primer despliegue tarda mucho (es normal)

`docker compose build` compila torch, spaCy y sentence-transformers, y
`translator-models` descarga y convierte NLLB (~2,4 GB). En una máquina de 4
núcleos son 20–40 minutos. Puedes seguirlo con:

```bash
docker compose logs -f translator-models
./deploy.sh --no-build       # si ya has construido y solo quieres levantar
```

### "pull access denied … rss2-backend" al arrancar

Compose estaba intentando descargar de Docker Hub una imagen que debía
construirse (los workers Go reutilizan la del backend). Ya no ocurre: las
imágenes compartidas tienen etiqueta fija y se construyen antes del `up`.
Si lo ves, estás usando un `docker-compose.yml` antiguo.

### La portada está vacía

El ingestor solo puede traer noticias si hay feeds. Comprueba:

```bash
docker compose exec -T db psql -U rss -d rss -c "SELECT count(*) FROM feeds;"
./scripts/seed-feeds.sh        # si el resultado es 0
docker compose logs -f ingestor
```

El primer ciclo tarda unos minutos y el corpus crece poco a poco: no esperes
miles de noticias en el primer minuto.

### El traductor no arranca o se reinicia

Comprueba que el modelo se convirtió y que el volumen es escribible:

```bash
docker compose logs translator-models
docker compose exec translator ls -la /models/nllb-ct2
```

La conversión necesita salida a internet en el primer arranque. Si falla, el
servicio `translator-models` termina con código ≠ 0 y los traductores no
arrancan (falla de forma explícita, no en silencio).

### El backend no inicia ("unhealthy")

El servidor tarda unos minutos en iniciar porque crea índices y refresca
estadísticas de entidades. Espera al menos 5 minutos después de
`docker compose up` y mira `docker compose logs backend`.

### "No space left on device"

Aumenta `shm_size` en `docker-compose.yml`:

```yaml
db:
  shm_size: '512m'  # Antes: 256m
```

### Stats no aparecen

Limpia el caché de nginx:

```bash
docker compose restart nginx
```

### `translations_pending` no baja

El scheduler encola traducciones para los 12 idiomas de `idiomas_disponibles`,
pero los traductores locales solo procesan `TARGET_LANGS` (por defecto `es`).
El resto queda pendiente para los remote workers. Es el cuello de botella
documentado en la arquitectura, no un fallo del despliegue.

### La búsqueda devuelve 0 resultados

El corpus tiene muy pocas noticias **recientes** (unas 451 en 24 h frente a
237 k en 7 días) y algunas fechas están corruptas. Si buscas con la ventana
de 24 h y el filtro de texto mínimo, es normal que no salga nada: amplía la
ventana a 7 días o quita el filtro.

Además, la caché de Redis guarda los resultados de búsqueda: si cambias los
filtros, la clave cambia también (los filtros forman parte de la clave).

### 502 al abrir la web

nginx resuelve el backend al arrancar. Si recreas el contenedor `backend`,
reinicia también nginx:

```bash
docker compose restart nginx
```

### El servicio de voz no arranca

```bash
docker compose logs tts --tail 50
```

Causas habituales:

- **Faltan los pesos**: ejecuta `make tts-models` (el servicio no descarga
  nada al arrancar, por diseño).
- **Falta el esquema**: `docker compose exec -T db psql -U rss -d rss < migrations/add_tts.sql`.
- **La tarea falla con `engine_not_prepared`**: faltan los pesos de Chatterbox
  o los checkpoints de OpenVoice.
- **La tarea falla con `script_not_approved`**: el guion no está aprobado.

### El noticiario tarda mucho

En CPU la locución va a ~1,5x el tiempo real: un noticiario de 5 noticias de
2 minutos son ~10 minutos de generación. Es normal y es asíncrono: la página
sondea el estado y monta el audio cuando llega la última pieza.

### Queries lentas

Verifica queries lentas en PostgreSQL:

```bash
docker exec rss2_db psql -U rss -d rss -c \
  "SELECT pid, now() - query_start AS duration, query FROM pg_stat_activity WHERE state = 'active' AND now() - query_start > '5 seconds';"
```

---

## 👤 Autoría

**RSS2** es un proyecto de **[Dinámicas Electrónicas](mailto:dinamicas.electronicas@gmail.com)**.

| | |
|---|---|
| **Titular** | Dinámicas Electrónicas |
| **Contacto** | [dinamicas.electronicas@gmail.com](mailto:dinamicas.electronicas@gmail.com) |
| **GitHub** | [@Dinamicas-Electronicas](https://github.com/Dinamicas-Electronicas) |
| **Repositorio** | [github.com/Dinamicas-Electronicas/rss2](https://github.com/Dinamicas-Electronicas/rss2) |

Todos los archivos del repositorio llevan la cabecera de autoría:

```go
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT
```

Al añadir archivos nuevos:

```bash
make headers        # Añade la cabecera a los archivos que no la tengan
make headers-check  # Falla si algún archivo no lleva la cabecera
```

Las licencias de las dependencias y de los pesos de los modelos están en
[NOTICE](./NOTICE).

---

## 📜 Licencia

Código bajo **MIT** — © 2026 **Dinámicas Electrónicas**.
Ver [LICENSE](./LICENSE) para el texto completo.

> ⚠️ La licencia MIT cubre solo el código propio. Los pesos de **NLLB-200**
> son **CC-BY-NC 4.0** (uso no comercial); el resto de dependencias mantienen
> sus licencias. Detalle en [NOTICE](./NOTICE).

---

## 🤝 Contribuir

1. Lee [specs/constitution.md](./specs/constitution.md) — reglas obligatorias
2. Crea spec antes de código — ver [specs/00-architecture/05-spec-driven-development.md](./specs/00-architecture/05-spec-driven-development.md)
3. Haz tests antes de commit
4. Asegura `make parity` pasa (textclean debe ser idéntico en backend/ y rss-ingestor-go/)

---

## 📚 Documentación Adicional

- [DEPLOY.md](./DEPLOY.md) — Guía de despliegue detallada
- [diagrama.md](./diagrama.md) — Diagramas de arquitectura
- [explication.md](./explication.md) — Explicación técnica profunda
- [docs/TTS.md](./docs/TTS.md) — Guía de operación de la narración por voz
- [specs/10-tts/](./specs/10-tts/spec.md) — Especificación del subsistema TTS
- [specs/](./specs/) — Especificaciones completas del sistema
- [docs/](./docs/) — Documentación adicional

---

<p align="center">
  <strong>RSS2</strong> — Tu ventana al mundo · Hecho con ❤️ y Go<br />
  © 2026 <a href="mailto:dinamicas.electronicas@gmail.com">Dinámicas Electrónicas</a> · Licencia MIT
</p>

---

© 2026 Dinámicas Electrónicas · <dinamicas.electronicas@gmail.com> · Licencia MIT
