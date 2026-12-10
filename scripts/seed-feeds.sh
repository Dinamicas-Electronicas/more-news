#!/usr/bin/env bash
# More News — Agregador multilingüe de noticias RSS
# Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
# SPDX-License-Identifier: MIT

# Siembra la tabla `feeds` desde feeds.csv.
#
# Sin feeds el ingestor no tiene nada que recolectar y la aplicación arranca
# vacía. El CSV del repositorio es la lista curada de fuentes (1.655 filas).
#
# Uso:
#   ./scripts/seed-feeds.sh            # feeds.csv del repositorio
#   ./scripts/seed-feeds.sh otro.csv   # cualquier CSV con las mismas columnas
#
# Es idempotente: las URLs que ya existen se dejan intactas
# (ON CONFLICT (url) DO NOTHING), así que se puede ejecutar en cada despliegue.
#
# Funciona contra PostgreSQL local. La conexión se toma de DATABASE_URL o de
# DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASS. Si existe `/etc/more-news/more-news.env` o
# `.env`, se cargan primero.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

load_env_file() {
    local file="$1"
    [ -r "$file" ] || return 1
    set -a
    # shellcheck disable=SC1090
    . "$file"
    set +a
}

# Orden: entorno del proceso, .env del repo y, por último, la instalación
# nativa de Linux (solo legible por root:morenews).
load_env_file "$ROOT_DIR/.env" || true
load_env_file /etc/more-news/more-news.env || true

CSV="${1:-feeds.csv}"
if [ ! -f "$CSV" ]; then
    echo "ERROR: no se encuentra el CSV de feeds: $CSV" >&2
    exit 1
fi

if ! command -v psql >/dev/null 2>&1; then
    echo "ERROR: falta psql (instala postgresql-client)." >&2
    exit 1
fi

if [ -n "${DATABASE_URL:-}" ]; then
    PSQL=(psql "$DATABASE_URL" -v ON_ERROR_STOP=1)
else
    export PGHOST="${DB_HOST:-127.0.0.1}"
    export PGPORT="${DB_PORT:-5432}"
    export PGDATABASE="${DB_NAME:-morenews}"
    export PGUSER="${DB_USER:-morenews}"
    export PGPASSWORD="${DB_PASS:-${PG_PASS:-morenews}}"
    PSQL=(psql -v ON_ERROR_STOP=1)
fi

psql_run() {
    "${PSQL[@]}" "$@"
}

echo "==> Esperando a que el esquema esté inicializado"
# En el primer arranque PostgreSQL puede estar aceptando conexiones mientras
# se aplica database/schema.sql. Se espera a una tabla de las últimas
# migraciones para no sembrar con un esquema a medias.
for _ in $(seq 1 150); do
    if psql_run -tA -c "SELECT to_regclass('public.feeds') IS NOT NULL AND to_regclass('public.noticias_enrich_log') IS NOT NULL" 2>/dev/null | grep -q '^t$'; then
        break
    fi
    sleep 2
done

echo "==> Sembrando feeds desde $CSV"

psql_run -q -c "
CREATE UNLOGGED TABLE IF NOT EXISTS _seed_feeds (
    id            INTEGER,
    nombre        TEXT,
    descripcion   TEXT,
    url           TEXT,
    categoria_id  INTEGER,
    categoria     TEXT,
    pais_id       INTEGER,
    pais          TEXT,
    idioma        TEXT,
    activo        TEXT,
    fallos        TEXT
);"

psql_run -q -c "TRUNCATE _seed_feeds;"

# \copy es una meta-orden de psql: lee el CSV en el cliente, sin privilegios
# del servidor.
psql_run -q -c "\\copy _seed_feeds FROM '$CSV' WITH (FORMAT csv, HEADER true)"

BEFORE="$(psql_run -tA -c "SELECT count(*) FROM feeds;")"

# categoria_id / pais_id se resuelven por nombre para no depender de que los
# ids del CSV coincidan con el seed de database/.
psql_run -q -c "
INSERT INTO feeds (nombre, descripcion, url, categoria_id, pais_id, idioma, activo, fallos)
SELECT
    NULLIF(btrim(s.nombre), ''),
    NULLIF(btrim(s.descripcion), ''),
    btrim(s.url),
    c.id,
    p.id,
    NULLIF(left(lower(btrim(coalesce(s.idioma, ''))), 2), ''),
    CASE
        WHEN lower(btrim(coalesce(s.activo, 'true'))) IN ('true', 't', '1', 'yes', 'si') THEN TRUE
        ELSE FALSE
    END,
    CASE
        WHEN btrim(coalesce(s.fallos, '')) ~ '^[0-9]+$' THEN btrim(s.fallos)::integer
        ELSE 0
    END
FROM _seed_feeds s
LEFT JOIN categorias c ON c.nombre = btrim(s.categoria)
LEFT JOIN paises p     ON p.nombre = btrim(s.pais)
WHERE coalesce(btrim(s.url), '') <> ''
ON CONFLICT (url) DO NOTHING;"

psql_run -q -c "DROP TABLE IF EXISTS _seed_feeds;"

AFTER="$(psql_run -tA -c "SELECT count(*) FROM feeds;")"

echo "==> Feeds en la base de datos: ${AFTER} (nuevos: $((AFTER - BEFORE)))"

# El INSERT va por SQL directo, así que no pasa por el CRUD y no dispara la
# invalidación de caché del backend. Best-effort: si Redis no está en uso,
# no hay nada que purgar.
if [ -n "${REDIS_URL:-}" ] && command -v redis-cli >/dev/null 2>&1; then
    redis-cli -u "$REDIS_URL" DEL stats stats:v2 >/dev/null 2>&1 || true
    for k in $(redis-cli -u "$REDIS_URL" --scan --pattern "feedlist:*" 2>/dev/null); do
        redis-cli -u "$REDIS_URL" DEL "$k" >/dev/null 2>&1 || true
    done
    echo "==> Caché de stats y listado de feeds invalidada"
fi
