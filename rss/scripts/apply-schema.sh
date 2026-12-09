#!/bin/sh
# Aplica el esquema monolítico RSS2 sobre una base vacía.
# Uso: apply-schema.sh
# Requiere rss2.env cargado (PG_PASS, DB_*) y el rol con privilegios.
# SPDX-License-Identifier: MIT
set -e

RSS2_SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
. "$RSS2_SCRIPT_DIR/common.sh"
load_env || rss2_die "falta $RSS2_ENV"

SCHEMA="$RSS2_LIB/database/schema.sql"
SEED="$RSS2_LIB/database/seed/core.sql"
[ -f "$SCHEMA" ] || rss2_die "falta $SCHEMA"

rss2_log "aplicando $SCHEMA"
strip_pg_restrict "$SCHEMA" | psql_app -v ON_ERROR_STOP=1 >"$RSS2_LOG/schema.log" 2>&1 \
    || rss2_die "schema.sql falló; revisa $RSS2_LOG/schema.log"
rss2_log "aplicando las semillas de países, categorías e idiomas"
strip_pg_restrict "$SEED" | psql_app -v ON_ERROR_STOP=1 >"$RSS2_LOG/seed.log" 2>&1 \
    || rss2_die "seed/core.sql falló; revisa $RSS2_LOG/seed.log"

SHA="$(sha256sum "$SCHEMA" | cut -d' ' -f1)"
psql_app -c "UPDATE app.schema SET sha256='$SHA', applied_at=now()" >/dev/null
rss2_log "esquema aplicado (sha256=$SHA)"
