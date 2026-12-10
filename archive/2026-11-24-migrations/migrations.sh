#!/usr/bin/env bash
# More News — runner de migraciones sobre la base del compose.
#
#   ./scripts/migrations.sh status     # que falta / que cambio
#   ./scripts/migrations.sh apply      # aplica lo pendiente y lo registra
#   ./scripts/migrations.sh baseline   # marca como aplicado lo que ya existe
#
# Equivalente en Windows nativo: windows\migrate.ps1 (mismo registro
# app.schema_migrations y mismo checksum). init-db/ solo se ejecuta entero en
# la PRIMERA inicializacion de data/pgdata: a partir de ahi, este script es lo
# unico que aplica las migraciones nuevas, y rechaza una migracion ya aplicada
# cuyo fichero haya cambiado.
#
# La base se toca a traves del contenedor `db` (init-db/ esta montado en
# /docker-entrypoint-initdb.d), asi que no hace falta psql en el host.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if [[ -f .env ]]; then
    set -a
    # shellcheck disable=SC1091
    . ./.env
    set +a
fi

DB_USER="${POSTGRES_USER:-morenews}"
DB_NAME="${POSTGRES_DB:-morenews}"
INIT_DIR="$ROOT_DIR/init-db"
LEDGER="$INIT_DIR/73-schema-migrations.sql"
MODE="${1:-status}"

die() { echo "ERROR: $*" >&2; exit 1; }

command -v docker >/dev/null 2>&1 || die "Se necesita docker (o usa windows\\migrate.ps1 en una instalacion nativa)."
[[ -d "$INIT_DIR" ]] || die "No existe $INIT_DIR"

sha256() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | awk '{print $1}'
    elif command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "$1" | awk '{print $1}'
    else
        die "Falta sha256sum o shasum para calcular el checksum"
    fi
}

psql_q() {
    docker compose exec -T db psql -X -q -t -A -v ON_ERROR_STOP=1 \
        -U "$DB_USER" -d "$DB_NAME" -c "$1"
}

psql_file() {
    docker compose exec -T db psql -X -q -v ON_ERROR_STOP=1 \
        -U "$DB_USER" -d "$DB_NAME" -c 'SET client_min_messages TO warning' \
        -f "/docker-entrypoint-initdb.d/$1"
}

applied_checksum() {
    psql_q "SELECT checksum FROM app.schema_migrations WHERE version = '$1'"
}

record() {
    psql_q "SELECT app.record_migration('$1', '$2')" >/dev/null
}

# Orden ordinal (como `sort` en C): 99-* deben aplicarse en el mismo orden que
# en Linux, no segun la cultura del sistema.
mapfile -t FILES < <(find "$INIT_DIR" -maxdepth 1 -name '*.sql' -print | LC_ALL=C sort)

ensure_ledger() {
    if [[ "$(psql_q "SELECT to_regclass('app.schema_migrations') IS NOT NULL")" != "t" ]]; then
        [[ -f "$LEDGER" ]] || die "Falta $LEDGER"
        echo "== Creando app.schema_migrations"
        psql_file "$(basename "$LEDGER")"
    fi
}

case "$MODE" in
    status)
        if [[ "$(psql_q "SELECT to_regclass('app.schema_migrations') IS NOT NULL")" != "t" ]]; then
            echo "app.schema_migrations no existe: la base es anterior a esta migracion."
            echo "Ejecuta: make migrate-baseline"
            exit 0
        fi
        applied=0; pending=0; mismatch=0
        for f in "${FILES[@]}"; do
            v="$(basename "$f" .sql)"
            c="$(sha256 "$f")"
            db_c="$(applied_checksum "$v")"
            if [[ -z "$db_c" ]]; then
                echo "  PENDIENTE  $v"; pending=$((pending + 1))
            elif [[ "$db_c" != "$c" ]]; then
                echo "  MODIFICADA $v"; mismatch=$((mismatch + 1))
            else
                applied=$((applied + 1))
            fi
        done
        echo
        echo "Aplicadas: $applied ; Pendientes: $pending ; Modificadas: $mismatch"
        [[ "$mismatch" -eq 0 ]] || die "Hay $mismatch migraciones modificadas despues de aplicarse."
        ;;

    baseline)
        ensure_ledger
        [[ "$(psql_q "SELECT count(*) FROM app.schema_migrations")" == "0" ]] \
            || die "El registro ya tiene filas; 'baseline' solo se usa una vez."
        echo "== Registrando ${#FILES[@]} migraciones ya presentes (sin aplicarlas)"
        for f in "${FILES[@]}"; do
            record "$(basename "$f" .sql)" "$(sha256 "$f")"
        done
        echo "== Baseline registrado."
        ;;

    apply)
        ensure_ledger
        if [[ "$(psql_q "SELECT count(*) FROM app.schema_migrations")" == "0" ]] \
            && [[ "$(psql_q "SELECT to_regclass('public.noticias') IS NOT NULL")" == "t" ]]; then
            echo "La base YA tiene esquema pero app.schema_migrations esta vacia." >&2
            echo "Ejecuta primero: make migrate-baseline" >&2
            exit 1
        fi
        applied_now=0; skipped=0
        for f in "${FILES[@]}"; do
            v="$(basename "$f" .sql)"
            c="$(sha256 "$f")"
            db_c="$(applied_checksum "$v")"
            if [[ -n "$db_c" && "$db_c" != "$c" ]]; then
                die "$v ya aplicada con otro checksum. No edites migraciones aplicadas: crea la siguiente."
            fi
            if [[ -n "$db_c" ]]; then
                skipped=$((skipped + 1))
                continue
            fi
            echo "== Aplicando $v"
            psql_file "$(basename "$f")"
            record "$v" "$c"
            applied_now=$((applied_now + 1))
        done
        echo
        echo "Aplicadas ahora: $applied_now ; Ya estaban: $skipped"
        ;;

    *)
        die "Modo desconocido: $MODE (usa status, apply o baseline)"
        ;;
esac
