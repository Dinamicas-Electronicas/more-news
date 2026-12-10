#!/bin/sh
# Siembra la lista curada de feeds (feeds.csv) solo si la tabla está vacía.
#
# Es la misma sentencia que usa windows/install.ps1 / more-newsctl en Windows:
# carga el CSV en una tabla temporal y resuelve categoría y país por nombre.
# SPDX-License-Identifier: MIT
set -e

MORENEWS_SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
. "$MORENEWS_SCRIPT_DIR/common.sh"
load_env || morenews_die "falta $MORENEWS_ENV"

CSV="$MORENEWS_LIB/feeds.csv"
[ -f "$CSV" ] || morenews_die "falta $CSV"

COUNT="$(psql_app -tAc 'SELECT count(*) FROM feeds' | tr -d '[:space:]')"
if [ "${COUNT:-0}" != "0" ]; then
    morenews_log "la tabla feeds ya tiene $COUNT filas; no se siembra"
    exit 0
fi

morenews_log "sembrando feeds desde $CSV"
psql_app -v ON_ERROR_STOP=1 -c "CREATE UNLOGGED TABLE IF NOT EXISTS _seed_feeds (
    id INTEGER, nombre TEXT, descripcion TEXT, url TEXT, categoria_id INTEGER,
    categoria TEXT, pais_id INTEGER, pais TEXT, idioma TEXT, activo TEXT, fallos TEXT)" >/dev/null
psql_app -v ON_ERROR_STOP=1 -c 'TRUNCATE _seed_feeds' >/dev/null
psql_app -v ON_ERROR_STOP=1 -c "\copy _seed_feeds FROM '$CSV' WITH (FORMAT csv, HEADER true)" >/dev/null
psql_app -v ON_ERROR_STOP=1 -c "
INSERT INTO feeds (nombre, descripcion, url, categoria_id, pais_id, idioma, activo, fallos)
SELECT NULLIF(btrim(s.nombre), ''), NULLIF(btrim(s.descripcion), ''), btrim(s.url), c.id, p.id,
       NULLIF(left(lower(btrim(coalesce(s.idioma, ''))), 2), ''),
       CASE WHEN lower(btrim(coalesce(s.activo, 'true'))) IN ('true','t','1','yes','si') THEN TRUE ELSE FALSE END,
       CASE WHEN btrim(coalesce(s.fallos, '')) ~ '^[0-9]+$' THEN btrim(s.fallos)::integer ELSE 0 END
FROM _seed_feeds s
LEFT JOIN categorias c ON c.nombre = btrim(s.categoria)
LEFT JOIN paises p ON p.nombre = btrim(s.pais)
WHERE coalesce(btrim(s.url), '') <> ''
ON CONFLICT (url) DO NOTHING" >/dev/null
psql_app -v ON_ERROR_STOP=1 -c 'DROP TABLE IF EXISTS _seed_feeds' >/dev/null
morenews_log "feeds sembrados: $(psql_app -tAc 'SELECT count(*) FROM feeds' | tr -d '[:space:]')"
