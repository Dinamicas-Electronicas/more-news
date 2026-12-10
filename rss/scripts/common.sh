# More News — utilidades comunes de la edición Linux nativa.
# Se carga con `. /usr/lib/more-news/scripts/common.sh` desde postinst y more-newsctl.
# SPDX-License-Identifier: MIT
# shellcheck shell=sh

MORENEWS_ETC="${MORENEWS_ETC:-/etc/more-news}"
MORENEWS_LIB="${MORENEWS_LIB:-/usr/lib/more-news}"
MORENEWS_STATE="${MORENEWS_STATE:-/var/lib/more-news}"
MORENEWS_ENV="$MORENEWS_ETC/more-news.env"
MORENEWS_LOG="$MORENEWS_STATE/logs"
MORENEWS_PGDATA="${MORENEWS_PGDATA:-$MORENEWS_STATE/pgdata}"

# Unidades systemd de la aplicación (el orden importa poco: systemd resuelve
# las dependencias declaradas en cada unidad).
MORENEWS_APP_UNITS="more-news-server more-news-ingestor more-news-scraper more-news-discovery more-news-topics more-news-wiki more-news-event-clustering"
MORENEWS_AI_UNITS="more-news-langdetect more-news-ner more-news-embeddings more-news-translator"

morenews_have_systemd() {
    [ -d /run/systemd/system ]
}

morenews_log() {
    mkdir -p "$MORENEWS_LOG" 2>/dev/null || true
    printf '%s %s\n' "$(date -Is 2>/dev/null || date)" "$*" >>"$MORENEWS_LOG/install.log" 2>/dev/null || true
    # A stderr: así las funciones que devuelven una ruta por stdout mediante
    # $(...) no se contaminan con los mensajes de progreso.
    printf '  %s\n' "$*" >&2
}

morenews_die() {
    morenews_log "ERROR: $*" >&2 || printf 'ERROR: %s\n' "$*" >&2
    exit 1
}

load_env() {
    [ -f "$MORENEWS_ENV" ] || return 1
    # shellcheck disable=SC1090
    set -a
    . "$MORENEWS_ENV"
    set +a
    MORENEWS_PGDATA="${MORENEWS_PGDATA:-$MORENEWS_STATE/pgdata}"
}

# pg_bin_dir imprime la carpeta bin de la versión más reciente de PostgreSQL
# instalada por la distribución (Ubuntu 24.04 → 16, 26.04 → 18).
pg_bin_dir() {
    _best=""
    for _d in /usr/lib/postgresql/*/bin; do
        [ -x "$_d/postgres" ] || continue
        if [ -z "$_best" ] || [ "$(printf '%s\n%s\n' "$_best" "$_d" | sort -V | tail -n1)" = "$_d" ]; then
            _best="$_d"
        fi
    done
    [ -n "$_best" ] || return 1
    printf '%s\n' "$_best"
}

psql_app() {
    PGPASSWORD="${PG_PASS:-}" psql -X -q \
        -h 127.0.0.1 -p "${DB_PORT:-55432}" \
        -U "${DB_USER:-morenews}" -d "${DB_NAME:-morenews}" "$@"
}

psql_admin() {
    PGPASSWORD="${PG_PASS:-}" psql -X -q \
        -h 127.0.0.1 -p "${DB_PORT:-55432}" \
        -U "${DB_USER:-morenews}" -d postgres "$@"
}

wait_for_postgres() {
    _tries="${1:-60}"
    _bin="$(pg_bin_dir || true)"
    while [ "$_tries" -gt 0 ]; do
        if [ -n "$_bin" ] && "$_bin/pg_isready" -q -h 127.0.0.1 -p "${DB_PORT:-55432}" >/dev/null 2>&1; then
            return 0
        fi
        _tries=$((_tries - 1))
        sleep 1
    done
    return 1
}

wait_for_http() {
    _tries="${1:-60}"
    _url="${2:-http://127.0.0.1:${SERVER_PORT:-8080}/health}"
    while [ "$_tries" -gt 0 ]; do
        if curl -fsS --max-time 2 "$_url" >/dev/null 2>&1; then
            return 0
        fi
        _tries=$((_tries - 1))
        sleep 1
    done
    return 1
}

# strip_pg_restrict elimina las meta-órdenes \restrict/\unrestrict que emite
# pg_dump 16.4+ y que psql antiguos no entienden.
strip_pg_restrict() {
    sed -E '/^\\(un)?restrict /d' "$1"
}

# --- GPU / NVIDIA ----------------------------------------------------------
#
# CTranslate2 no enlaza CUDA en el binario: dlopen()ea libcublas y libcudnn en
# tiempo de ejecución. La forma portátil de tenerlas (sin instalar el toolkit
# de CUDA entero) es los wheels `nvidia-*-cu12` dentro del venv del pack de IA,
# y poner sus carpetas en LD_LIBRARY_PATH. Esta función imprime esa lista
# (separada por ":") o nada si no están instaladas.

nvidia_lib_path() {
    _site="${MORENEWS_STATE:-/var/lib/more-news}/ai/venv/lib/python3.12/site-packages/nvidia"
    [ -d "$_site" ] || return 0
    _paths=""
    for _d in "$_site"/*/lib; do
        [ -d "$_d" ] || continue
        if [ -z "$_paths" ]; then _paths="$_d"; else _paths="$_paths:$_d"; fi
    done
    [ -n "$_paths" ] && printf '%s\n' "$_paths"
}

# gpu_info imprime "nombre|vram_mb|compute_cap|driver" del primer GPU NVIDIA.
# nvidia-smi solo separa por comas y el nombre puede llevarlas, así que el
# nombre va al final de la consulta y se reconstruye con los campos restantes.
gpu_info() {
    command -v nvidia-smi >/dev/null 2>&1 || return 1
    _gpu_line="$(nvidia-smi --query-gpu=memory.total,compute_cap,driver_version,name \
        --format=csv,noheader,nounits 2>/dev/null | head -n1)"
    [ -n "$_gpu_line" ] || return 1
    printf '%s\n' "$_gpu_line" | awk -F', *' '{
        name = $4
        for (i = 5; i <= NF; i++) name = name ", " $i
        print name "|" $1 "|" $2 "|" $3
    }'
}
