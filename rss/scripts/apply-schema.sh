#!/bin/sh
# Aplica el esquema monolítico More News sobre una base vacía.
# Uso: apply-schema.sh
# Requiere more-news.env cargado (PG_PASS, DB_*) y el rol con privilegios.
# SPDX-License-Identifier: MIT
set -e

MORENEWS_SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
. "$MORENEWS_SCRIPT_DIR/common.sh"
load_env || morenews_die "falta $MORENEWS_ENV"

SCHEMA="$MORENEWS_LIB/database/schema.sql"
SEED="$MORENEWS_LIB/database/seed/core.sql"
[ -f "$SCHEMA" ] || morenews_die "falta $SCHEMA"

morenews_log "aplicando $SCHEMA"
strip_pg_restrict "$SCHEMA" | psql_app -v ON_ERROR_STOP=1 >"$MORENEWS_LOG/schema.log" 2>&1 \
    || morenews_die "schema.sql falló; revisa $MORENEWS_LOG/schema.log"
morenews_log "aplicando las semillas de países, categorías e idiomas"
strip_pg_restrict "$SEED" | psql_app -v ON_ERROR_STOP=1 >"$MORENEWS_LOG/seed.log" 2>&1 \
    || morenews_die "seed/core.sql falló; revisa $MORENEWS_LOG/seed.log"

SHA="$(sha256sum "$SCHEMA" | cut -d' ' -f1)"
psql_app -c "UPDATE app.schema SET sha256='$SHA', applied_at=now()" >/dev/null
morenews_log "esquema aplicado (sha256=$SHA)"
