#!/usr/bin/env bash
# More News — Agregador multilingüe de noticias RSS
# Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
# SPDX-License-Identifier: MIT

# =============================================================================
# Crea la base de datos de pruebas del subsistema TTS.
#
#   make tts-test-db
#
# La base es independiente de la de produccion: `morenews_tts_test`. Contiene las
# tablas minimas (noticias, traducciones, users) para que las claves foraneas
# del subsistema TTS se puedan probar, y el esquema TTS completo.
#
# Las pruebas de integracion necesitan la URL de conexion:
#
#   export TEST_DATABASE_URL="postgres://morenews:<password>@127.0.0.1:5432/morenews_tts_test"
#   make tts-test
# =============================================================================

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT_DIR}"

DB_NAME="${TTS_TEST_DB:-morenews_tts_test}"

log()  { printf '\033[1;34m[TTS]\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[TTS]\033[0m %s\n' "$*" >&2; exit 1; }

# Credenciales: entorno del proceso, .env del repo o instalacion nativa Linux.
for f in "$ROOT_DIR/.env" /etc/more-news/more-news.env; do
    if [[ -r "$f" ]]; then
        set -a
        # shellcheck disable=SC1090
        source "$f"
        set +a
    fi
done

command -v psql >/dev/null 2>&1 || die "Se necesita psql (postgresql-client)."

if [[ -n "${DATABASE_URL:-}" ]]; then
    PSQL=(psql "$DATABASE_URL" -v ON_ERROR_STOP=1)
    ADMIN_PSQL=(psql "${DATABASE_URL%/*}/postgres" -v ON_ERROR_STOP=1)
else
    export PGHOST="${DB_HOST:-127.0.0.1}"
    export PGPORT="${DB_PORT:-5432}"
    export PGUSER="${DB_USER:-morenews}"
    export PGPASSWORD="${DB_PASS:-${PG_PASS:-morenews}}"
    PSQL=(psql -d "$DB_NAME" -v ON_ERROR_STOP=1)
    ADMIN_PSQL=(psql -d postgres -v ON_ERROR_STOP=1)
fi

# -----------------------------------------------------------------------------
# Base de datos
# -----------------------------------------------------------------------------
if "${ADMIN_PSQL[@]}" -tAc "SELECT 1 FROM pg_database WHERE datname='${DB_NAME}'" | grep -q 1; then
    log "La base ${DB_NAME} ya existe."
else
    log "Creando la base ${DB_NAME}..."
    "${ADMIN_PSQL[@]}" -c "CREATE DATABASE ${DB_NAME}" >/dev/null
fi

# -----------------------------------------------------------------------------
# Tablas minimas (referenciadas por el esquema TTS)
# -----------------------------------------------------------------------------
log "Creando las tablas minimas en ${DB_NAME}..."
"${PSQL[@]}" <<'SQL'
CREATE TABLE IF NOT EXISTS users (
    id    SERIAL PRIMARY KEY,
    email VARCHAR(255)
);
CREATE TABLE IF NOT EXISTS noticias (
    id  VARCHAR(32) PRIMARY KEY,
    url TEXT
);
CREATE TABLE IF NOT EXISTS traducciones (
    id             SERIAL PRIMARY KEY,
    noticia_id     VARCHAR(32) REFERENCES noticias(id) ON DELETE CASCADE,
    lang_from      CHAR(5),
    lang_to        CHAR(5),
    titulo_trad    TEXT,
    resumen_trad   TEXT,
    contenido_trad TEXT,
    status         VARCHAR(16) DEFAULT 'done'
);
SQL

# -----------------------------------------------------------------------------
# Esquema TTS (fuente unica en workers/tts/schema.py)
# -----------------------------------------------------------------------------
log "Aplicando el esquema TTS..."
python3 - <<'PY' | "${PSQL[@]}" >/dev/null
import sys
sys.path.insert(0, "workers/tts")
from schema import DDL_STATEMENTS
print(";\n".join(stmt.strip() for stmt in DDL_STATEMENTS) + ";")
PY

log "Listo. Para ejecutar las pruebas de integracion:"
printf '  export TEST_DATABASE_URL="postgres://%s:<password>@%s:%s/%s"\n' \
    "${PGUSER:-${DB_USER:-morenews}}" "${PGHOST:-127.0.0.1}" "${PGPORT:-5432}" "${DB_NAME}"
printf '  make tts-test-local\n'
