#!/bin/sh
# Prepara el clúster PostgreSQL privado y el esquema de RSS2.
#
# Idempotente: en una instalación nueva hace initdb, crea rol y base, aplica
# schema.sql + semillas, siembra feeds y activa las feature flags. En una
# actualización conserva los datos y solo verifica/actualiza lo que falte.
#
# Lo llaman postinst y `rss2ctl db apply|reset`.
# SPDX-License-Identifier: MIT
set -e

RSS2_SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
. "$RSS2_SCRIPT_DIR/common.sh"
load_env || rss2_die "falta $RSS2_ENV"

BIN="$(pg_bin_dir)" || rss2_die "no se encontró PostgreSQL del sistema (apt install postgresql)"

[ -n "${PG_PASS:-}" ] || rss2_die "PG_PASS vacío en $RSS2_ENV"
[ -n "${DB_PORT:-}" ] || DB_PORT=55432
export DB_PORT

if [ ! -f "$RSS2_PGDATA/PG_VERSION" ]; then
    rss2_log "inicializando PostgreSQL en $RSS2_PGDATA"
    install -d -m 0700 -o rss2 -g rss2 "$RSS2_PGDATA"
    PWFILE="$(mktemp /tmp/rss2-pw.XXXXXX)"
    printf '%s\n' "$PG_PASS" >"$PWFILE"
    chown rss2:rss2 "$PWFILE"
    chmod 0600 "$PWFILE"
    trap 'rm -f "$PWFILE"' EXIT INT TERM

    if ! runuser -u rss2 -- "$BIN/initdb" -D "$RSS2_PGDATA" -U "${DB_USER:-rss}" \
        -E UTF8 --locale=C.UTF-8 \
        --auth-local=scram-sha-256 --auth-host=scram-sha-256 \
        --pwfile="$PWFILE" >>"$RSS2_LOG/initdb.log" 2>&1; then
        rss2_log "initdb con locale C.UTF-8 falló; reintentando con locale C"
        rm -rf "$RSS2_PGDATA"
        install -d -m 0700 -o rss2 -g rss2 "$RSS2_PGDATA"
        runuser -u rss2 -- "$BIN/initdb" -D "$RSS2_PGDATA" -U "${DB_USER:-rss}" \
            -E UTF8 --locale=C \
            --auth-local=scram-sha-256 --auth-host=scram-sha-256 \
            --pwfile="$PWFILE" >>"$RSS2_LOG/initdb.log" 2>&1 \
            || rss2_die "initdb falló; revisa $RSS2_LOG/initdb.log"
    fi
    rm -f "$PWFILE"
    trap - EXIT INT TERM
fi

if rss2_have_systemd; then
    systemctl start rss2-postgres.service >/dev/null 2>&1 || true
fi
wait_for_postgres 90 || rss2_die "PostgreSQL no acepta conexiones en 127.0.0.1:$DB_PORT (journalctl -u rss2-postgres)"

# La contraseña del rol debe coincidir siempre con rss2.env: si alguien editó
# el fichero, esta sentencia la vuelve a alinear.
psql_admin -v ON_ERROR_STOP=1 -c "ALTER ROLE \"${DB_USER:-rss}\" WITH PASSWORD '$PG_PASS'" >/dev/null

if [ "$(psql_admin -tAc "SELECT 1 FROM pg_database WHERE datname = '${DB_NAME:-rss}'" | tr -d '[:space:]')" != "1" ]; then
    rss2_log "creando la base ${DB_NAME:-rss}"
    psql_admin -v ON_ERROR_STOP=1 -c "CREATE DATABASE \"${DB_NAME:-rss}\" OWNER \"${DB_USER:-rss}\"" >/dev/null
fi

if [ "$(psql_app -tAc "SELECT to_regclass('app.schema') IS NOT NULL" | tr -d '[:space:]')" != "t" ]; then
    "$RSS2_LIB/scripts/apply-schema.sh"
    "$RSS2_LIB/scripts/seed-feeds.sh"
else
    psql_app -v ON_ERROR_STOP=1 -c "CREATE EXTENSION IF NOT EXISTS vector WITH SCHEMA public" >/dev/null 2>&1 || true
    DBVER="$(psql_app -tAc 'SELECT version FROM app.schema' | tr -d '[:space:]')"
    FILEVER="$(sed -n 's/^version=//p' "$RSS2_LIB/database/schema.version" 2>/dev/null | tr -d '[:space:]')"
    if [ -n "$FILEVER" ] && [ "$DBVER" != "$FILEVER" ]; then
        rss2_log "AVISO: la base usa el esquema $DBVER y el paquete trae $FILEVER."
        rss2_log "       Se conservan los datos. Para recrear la base: rss2ctl db reset --yes"
    else
        rss2_log "esquema monolítico existente ($DBVER); se conserva"
    fi
    if [ "$(psql_app -tAc 'SELECT count(*) FROM feeds' | tr -d '[:space:]')" = "0" ]; then
        "$RSS2_LIB/scripts/seed-feeds.sh"
    fi
fi

# Feature flags de los trabajos SQL. El scheduler de traducciones solo se
# enciende si el pack de IA con el modelo NLLB está instalado; related y
# cooccurrences son SQL puro y funcionan sin IA.
FLAGS="'sql_related', 'sql_cooccurrences'"
AI_READY=0
if [ -d "$RSS2_STATE/ai/models/nllb-ct2" ] && [ -x "$RSS2_STATE/ai/venv/bin/python" ]; then
    FLAGS="$FLAGS, 'sql_translation_scheduler'"
    AI_READY=1
fi
psql_app -q -c "UPDATE app.feature_flags SET enabled = true WHERE key IN ($FLAGS)" >/dev/null
if [ "$AI_READY" = "0" ]; then
    psql_app -q -c "UPDATE app.feature_flags SET enabled = false WHERE key = 'sql_translation_scheduler'" >/dev/null
fi

rss2_log "base de datos lista: $(psql_app -tAc 'SELECT version FROM app.schema' | tr -d '[:space:]'), $(psql_app -tAc 'SELECT count(*) FROM feeds' | tr -d '[:space:]') feeds"
