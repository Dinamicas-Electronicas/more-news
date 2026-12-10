# More News — Agent Instructions

## Arquitectura

- **Backend Go** (`backend/`): API + workers Go (scraper, discovery, topics,
  wiki, related, sanitize, entityscan, event-clustering, more-newsctl).
- **Ingestor Go** (`rss-ingestor-go/`): módulo aparte para la ingesta RSS.
- **Workers Python** (`workers/`, `translator/`): ner, langdetect,
  translation-scheduler, embeddings, TTS y traductor NLLB.
- **Frontend** (`frontend/`): React + Vite + TypeScript + Tailwind.
- **PostgreSQL 16 + pgvector**: almacén principal.
- **Caché**: en memoria por defecto; Redis opcional con `REDIS_URL`.
- **Linux nativo**: unidades systemd `more-news-*` y `more-newsctl` (`rss/systemd/`).
- **Windows nativo**: servicios WinSW y PostgreSQL portable (`windows/`).
- **Sin orquestadores ni servicios externos obligatorios.** La SPA va embebida
  en el binario del servidor con `-tags webui`.

### Linux nativo (`.deb`, systemd)

- Paquete: `rss/build-deb.sh`; guía `docs/LINUX.md` y `rss/README.md`.
- `more-news-server.service` sirve API + SPA en `127.0.0.1:8080` (o 8081-8099).
- `more-news-postgres.service` mantiene un clúster privado en `127.0.0.1:55432`.
- `more-newsctl` gestiona servicios, base de datos, IA, workers y diagnóstico.
- `SECRET_KEY` y `TTS_API_KEY` viven en `/etc/more-news/more-news.env` (root:morenews, 0640).
- Los workers Go usan `WORKER_HEALTH_PORT` (18081-18085) para no chocar con el
  API en el mismo host.

### Windows nativo

- `windows/build.ps1` compila los binarios con la SPA embebida.
- `windows/install.ps1` registra servicios WinSW y PostgreSQL portable.
- `windows/build-msi.ps1` + `installer-msi.wxs` generan el MSI (sin custom
  actions): el servicio `MoreNewsBootstrap` ejecuta `more-newsctl install --in-place`.
- Guía: `docs/WINDOWS.md`; aceptación: `windows/VM-TEST.md`.

## Comandos de desarrollo

### Go (backend + rss-ingestor-go)

```bash
make all         # deps + build
make deps
make build       # binarios en bin/
make clean
make test        # go test ./... en ambos módulos
make parity      # diff textclean backend <-> ingestor
```

### Workers Go en local

```bash
make run-scraper     DB_HOST=localhost DB_PORT=5432 DB_NAME=morenews DB_USER=morenews DB_PASS=morenews
make run-discovery   DB_HOST=localhost DB_PORT=5432 DB_NAME=morenews DB_USER=morenews DB_PASS=morenews
make run-topics      DB_HOST=localhost DB_PORT=5432 DB_NAME=morenews DB_USER=morenews DB_PASS=morenews
make run-related     DB_HOST=localhost DB_PORT=5432 DB_NAME=morenews DB_USER=morenews DB_PASS=morenews RELATED_SLEEP=10
# wiki: bin/wiki_worker (sin target en Makefile)
```

### Operaciones sobre datos (requieren Go + PostgreSQL)

```bash
make sanitize-dry-run
make sanitize
make sanitize-restore
make entities-scan
make entities-scan-apply
make alerts-prune
make alerts-prune-apply
make dedupe-noticias
```

### Frontend

```bash
cd frontend
npm install
npm test
npm run build
```

### i18n ES/EN

- `frontend/src/i18n/I18nContext.tsx`: `useI18n()` → `t`, `locale`,
  `dateLocale`, `formatNumber`, `formatDate`.
- El español es el idioma fuente: texto en español dentro de `t()` y traducción
  inglesa en `frontend/src/i18n/messages/*.ts`.
- Fuera de React (hooks con `alert()`) se usa `translate()`.
- Selector en `components/ui/LanguageSwitcher.tsx`; preferencia en
  `localStorage` (`morenews_lang`).
- No hardcodees textos ni `'es-ES'`; usa el locale del hook.

### Windows

```powershell
.\preparar-entorno.ps1
.\preparar-entorno.ps1 -Instalar
.\windows\tests\service-xml.tests.ps1
.\windows\build.ps1 -CoreOnly -WithAI:$false
make windows
```

### Linux

```bash
ARCH=amd64 ./rss/build-deb.sh
sudo apt install ./dist/more-news_<version>_amd64.deb
more-newsctl status
more-newsctl verify
./rss/tests/smoke-test.sh
```

## Quirks críticos

- **textclean duplicado**: `backend/internal/textclean/` y
  `rss-ingestor-go/textclean/` deben ser idénticos. Ejecuta `make parity` antes
  de commitear.
- **Sin migraciones incrementales**: `database/schema.sql` es la única fuente de
  verdad y se aplica solo sobre una base vacía. `make check-schema` compara la
  base viva con el archivo.
- **`noticias.id` es la URL normalizada**: `generateID` quita esquema, `www.`,
  barra final y parámetros de tracking. Evita duplicados entre variantes de URL.
- **`noticias` no tiene `feed_id` histórico, pero sí la columna**: el enlace
  antiguo es `fuente_nombre`; varios feeds comparten nombre con distinto país.
  No asumas que `noticias.pais_id` coincide con el feed actual.
- **Fechas de feed**: el ingestor aplica `sanitizeDate` (rechaza años < 1971 y
  fechas > 2 h en el futuro) y normaliza a UTC. Sin eso, `dc:date` se guardaba
  con offset local.
- **Enlaces relativos**: el ingestor resuelve `/tour` y `//sitio.com/a` contra
  la URL del feed.
- **Scraper**: `noticias_enrich_log` limita reintentos
  (`SCRAPER_ENRICH_MAX_ATTEMPTS=3`, cooldown 168 h) y ordena por `created_at`.
- **Deadlocks**: cualquier worker que actualice `noticias` debe bloquear filas
  en orden `id ASC`.
- **Caché de stats/feeds**: `GetStats` cachea 5 min y `GetFeeds` 1 h. No se
  cachea un corpus vacío ni un recuento de fuentes a 0. `scripts/seed-feeds.sh`
  invalida `stats`, `stats:v2` y `feedlist:*` (best-effort, solo si hay Redis).
- **`SECRET_KEY` es obligatoria**: `config.Load()` entra en pánico sin ella.
- **CORS**: el origen por defecto son los servidores de desarrollo, no `*`.
- **Bulk delete de feeds** exige `confirmar: true`; sin ello responde 428 con el
  impacto.
- **`feed_stats` tras un borrado masivo**: el trigger no se dispara con
  `TRUNCATE`; reconstruir con
  `TRUNCATE feed_stats; INSERT ... FROM noticias GROUP BY fuente_nombre`.
- **Traducciones**: "traducida" significa texto ya disponible en español, no
  solo tener fila en `traducciones`. El JOIN debe seguir siendo `LEFT`.
- **Búsqueda semántica**: `traduccion_embeddings` incluye noticias originales en
  español (`traduccion_id IS NULL`); `SemanticSearch` une ambas fuentes.
- **Alertas**: el baseline es pooled (`SUM(mentions)/SUM(noticias)`), no la media
  de ratios. Las listas de noticias se filtran por la hora del pico (`periodo`).
- **`entity_stats`**: lo refresca el backend cada
  `ENTITY_STATS_REFRESH_INTERVAL_MIN` (60), no pg_cron.
- **TTS**: el esquema vive duplicado en `database/schema.sql` y
  `workers/tts/schema.py`; `make tts-test`/`tts-test-local` verifican paridad.

## Reset del corpus

1. Parar servicios: `sudo more-newsctl stop`.
2. Backup verificado: `sudo more-newsctl db backup`.
3. `TRUNCATE` noticias y estado derivado (`traducciones`, `tags`,
   `traduccion_embeddings`, `entity_*`, `event_clusters`, `eventos`,
   `noticia_clusters`, `related_noticias`, `news_topics`, `favoritos`, `tts_*`,
   `translation_stats`) `RESTART IDENTITY CASCADE`. Conservar `feeds`,
   `fuentes_url`, `paises`, `categorias`, `idiomas_disponibles`, `users`,
   `user_*`, `config`.
4. Reconstruir `feed_stats`.
5. Arrancar `sudo more-newsctl start` y comprobar `more-newsctl status`.
6. Re-sembrar feeds si hace falta: `./scripts/seed-feeds.sh`.

## Fuentes de verdad

1. **Esquema**: `database/schema.sql`.
2. **Servicios**: `rss/systemd/*.service` (Linux) y `windows/service-xml.ps1`
   (Windows).
3. **Contratos HTTP**: `backend/cmd/server/main.go`, `backend/internal/models/`
   y `frontend/src/services/api.ts`.
4. **Specs**: `specs/` (documentación acordada; puede quedar histórica).

## Convenciones de BD

- **Nunca borres `data/pgdata`** en producción; en Linux es
  `/var/lib/more-news/pgdata`.
- **Rota contraseñas** con `ALTER USER` y actualiza `more-news.env`.
- **TTS**: el DDL de `tts_*` debe estar sincronizado entre
  `database/schema.sql` y `workers/tts/schema.py`
  (`workers/tests/test_tts_schema_parity.py`).

## Estructura

| Directorio | Lenguaje | Rol |
|---|---|---|
| `backend/` | Go | API + workers Go + `more-newsctl` |
| `rss-ingestor-go/` | Go | ingesta RSS |
| `workers/` | Python | ner, langdetect, scheduler, embeddings, TTS |
| `translator/` | Python | traductor NLLB/CTranslate2 |
| `frontend/` | TypeScript/React | SPA |
| `database/` | SQL | esquema monolítico, semillas y mantenimiento |
| `rss/` | Bash/Python | empaquetado Linux `.deb` + systemd |
| `windows/` | PowerShell/C++/Python | instalador y servicios Windows |
| `remote-worker/` | Python | workers remotos por WebSocket |
| `specs/` | Markdown | arquitectura y especificaciones |

## Testing

- **Go**: `make test`.
- **Frontend**: `npm test` (vitest).
- **TTS**: `make tts-test` (pytest en `workers/tests`); integración con
  `TEST_DATABASE_URL` (`make tts-test-db` crea `morenews_tts_test`).
- **Integración**: `rss/tests/smoke-test.sh` (Linux) y `windows/VM-TEST.md`.

## Remote workers

Procesos Python independientes que conectan por WebSocket a
`backend:8080/ws/worker` con una API key de `remote_workers`. Ver
`remote-worker/README.md`.

---

© 2026 Dinámicas Electrónicas · <dinamicas.electronicas@gmail.com> · Licencia MIT
