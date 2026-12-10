#!/bin/sh
# Prepara el clúster PostgreSQL privado y el esquema de More News.
#
# Idempotente: en una instalación nueva hace initdb, crea rol y base, aplica
# schema.sql + semillas, siembra feeds y activa las feature flags. En una
# actualización conserva los datos y solo verifica/actualiza lo que falte.
#
# Lo llaman postinst y `more-newsctl db apply|reset`.
# SPDX-License-Identifier: MIT
set -e

MORENEWS_SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
. "$MORENEWS_SCRIPT_DIR/common.sh"
load_env || morenews_die "falta $MORENEWS_ENV"

BIN="$(pg_bin_dir)" || morenews_die "no se encontró PostgreSQL del sistema (apt install postgresql)"

[ -n "${PG_PASS:-}" ] || morenews_die "PG_PASS vacío en $MORENEWS_ENV"
[ -n "${DB_PORT:-}" ] || DB_PORT=55432
export DB_PORT

if [ ! -f "$MORENEWS_PGDATA/PG_VERSION" ]; then
    morenews_log "inicializando PostgreSQL en $MORENEWS_PGDATA"
    install -d -m 0700 -o morenews -g morenews "$MORENEWS_PGDATA"
    PWFILE="$(mktemp /tmp/more-news-pw.XXXXXX)"
    printf '%s\n' "$PG_PASS" >"$PWFILE"
    chown morenews:morenews "$PWFILE"
    chmod 0600 "$PWFILE"
    trap 'rm -f "$PWFILE"' EXIT INT TERM

    if ! runuser -u morenews -- "$BIN/initdb" -D "$MORENEWS_PGDATA" -U "${DB_USER:-morenews}" \
        -E UTF8 --locale=C.UTF-8 \
        --auth-local=scram-sha-256 --auth-host=scram-sha-256 \
        --pwfile="$PWFILE" >>"$MORENEWS_LOG/initdb.log" 2>&1; then
        morenews_log "initdb con locale C.UTF-8 falló; reintentando con locale C"
        rm -rf "$MORENEWS_PGDATA"
        install -d -m 0700 -o morenews -g morenews "$MORENEWS_PGDATA"
        runuser -u morenews -- "$BIN/initdb" -D "$MORENEWS_PGDATA" -U "${DB_USER:-morenews}" \
            -E UTF8 --locale=C \
            --auth-local=scram-sha-256 --auth-host=scram-sha-256 \
            --pwfile="$PWFILE" >>"$MORENEWS_LOG/initdb.log" 2>&1 \
            || morenews_die "initdb falló; revisa $MORENEWS_LOG/initdb.log"
    fi
    rm -f "$PWFILE"
    trap - EXIT INT TERM
fi

if morenews_have_systemd; then
    systemctl start more-news-postgres.service >/dev/null 2>&1 || true
fi
wait_for_postgres 90 || morenews_die "PostgreSQL no acepta conexiones en 127.0.0.1:$DB_PORT (journalctl -u more-news-postgres)"

# La contraseña del rol debe coincidir siempre con more-news.env: si alguien editó
# el fichero, esta sentencia la vuelve a alinear.
psql_admin -v ON_ERROR_STOP=1 -c "ALTER ROLE \"${DB_USER:-morenews}\" WITH PASSWORD '$PG_PASS'" >/dev/null

if [ "$(psql_admin -tAc "SELECT 1 FROM pg_database WHERE datname = '${DB_NAME:-morenews}'" | tr -d '[:space:]')" != "1" ]; then
    morenews_log "creando la base ${DB_NAME:-morenews}"
    psql_admin -v ON_ERROR_STOP=1 -c "CREATE DATABASE \"${DB_NAME:-morenews}\" OWNER \"${DB_USER:-morenews}\"" >/dev/null
fi

if [ "$(psql_app -tAc "SELECT to_regclass('app.schema') IS NOT NULL" | tr -d '[:space:]')" != "t" ]; then
    "$MORENEWS_LIB/scripts/apply-schema.sh"
    "$MORENEWS_LIB/scripts/seed-feeds.sh"
else
    psql_app -v ON_ERROR_STOP=1 -c "CREATE EXTENSION IF NOT EXISTS vector WITH SCHEMA public" >/dev/null 2>&1 || true
    DBVER="$(psql_app -tAc 'SELECT version FROM app.schema' | tr -d '[:space:]')"
    FILEVER="$(sed -n 's/^version=//p' "$MORENEWS_LIB/database/schema.version" 2>/dev/null | tr -d '[:space:]')"
    if [ -n "$FILEVER" ] && [ "$DBVER" != "$FILEVER" ]; then
        morenews_log "AVISO: la base usa el esquema $DBVER y el paquete trae $FILEVER."
        morenews_log "       Se conservan los datos. Para recrear la base: more-newsctl db reset --yes"
    else
        morenews_log "esquema monolítico existente ($DBVER); se conserva"
    fi
    if [ "$(psql_app -tAc 'SELECT count(*) FROM feeds' | tr -d '[:space:]')" = "0" ]; then
        "$MORENEWS_LIB/scripts/seed-feeds.sh"
    fi
fi

# Feature flags de los trabajos SQL. El scheduler de traducciones solo se
# enciende si el pack de IA con el modelo NLLB está instalado; related y
# cooccurrences son SQL puro y funcionan sin IA.
FLAGS="'sql_related', 'sql_cooccurrences'"
AI_READY=0
if [ -d "$MORENEWS_STATE/ai/models/nllb-ct2" ] && [ -x "$MORENEWS_STATE/ai/venv/bin/python" ]; then
    FLAGS="$FLAGS, 'sql_translation_scheduler'"
    AI_READY=1
fi
psql_app -q -c "UPDATE app.feature_flags SET enabled = true WHERE key IN ($FLAGS)" >/dev/null
if [ "$AI_READY" = "0" ]; then
    psql_app -q -c "UPDATE app.feature_flags SET enabled = false WHERE key = 'sql_translation_scheduler'" >/dev/null
fi

morenews_log "base de datos lista: $(psql_app -tAc 'SELECT version FROM app.schema' | tr -d '[:space:]'), $(psql_app -tAc 'SELECT count(*) FROM feeds' | tr -d '[:space:]') feeds"
