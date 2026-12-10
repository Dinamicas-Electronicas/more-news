#!/usr/bin/env bash
# Prueba de humo del paquete .deb sin root.
#
# Extrae el paquete, levanta un PostgreSQL desechable en un directorio
# temporal (con pgvector), aplica el esquema y las semillas que van dentro del
# .deb, arranca el binario `server` y comprueba /health y la SPA embebida.
# No toca /etc, /var/lib ni los servicios del sistema.
#
#   ./rss/tests/smoke-test.sh [ruta/al/more-news.deb]
#
# Variables:
#   PGPORT_BASE  puerto del clúster temporal (por defecto 55439)
#   PGVECTOR_ROOT  raíz donde estén share/extension/vector.control y el .so
#                  (solo hace falta si pgvector no está instalado en el sistema)
#
# SPDX-License-Identifier: MIT
set -euo pipefail

EDITION_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEB="${1:-}"
if [ -z "$DEB" ]; then
    DEB="$(ls -1t "$EDITION_DIR"/dist/more-news_*_*.deb 2>/dev/null | head -n1 || true)"
fi
[ -f "$DEB" ] || { echo "no encuentro el .deb: $DEB" >&2; exit 1; }

WORK="$(mktemp -d /tmp/more-news-smoke.XXXXXX)"
PORT="${PGPORT_BASE:-55439}"
HTTP_PORT="${SMOKE_HTTP_PORT:-18080}"
PGBIN=""
SERVER_PID=""
HTTP_PID=""
ING_PID=""
cleanup() {
    for pid in "$SERVER_PID" "$ING_PID" "$HTTP_PID"; do
        if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
            kill "$pid" 2>/dev/null || true
            wait "$pid" 2>/dev/null || true
        fi
    done
    if [ -n "$PGBIN" ] && [ -d "$WORK/pgdata" ]; then
        "$PGBIN/pg_ctl" -D "$WORK/pgdata" -m immediate stop >/dev/null 2>&1 || true
    fi
    if [ "${SMOKE_KEEP:-0}" = "1" ]; then
        echo "directorio de la prueba conservado: $WORK"
    else
        rm -rf "$WORK"
    fi
}
trap cleanup EXIT INT TERM

fail() { printf '\033[31m[FAIL]\033[0m %s\n' "$*" >&2; exit 1; }
ok() { printf '\033[32m[ok]\033[0m   %s\n' "$*"; }

echo "Paquete: $DEB"
dpkg-deb -I "$DEB" | sed -n '1,12p'
dpkg-deb -x "$DEB" "$WORK/root"
[ -x "$WORK/root/usr/lib/more-news/bin/server" ] || fail "el paquete no trae usr/lib/more-news/bin/server"

# --- Ficha de la tienda e icono -------------------------------------------
[ -f "$WORK/root/usr/share/metainfo/more-news.metainfo.xml" ] \
    || fail "el paquete no trae la ficha AppStream (usr/share/metainfo/more-news.metainfo.xml)"
grep -q '<id>com.dinamicas.more-news.desktop</id>' "$WORK/root/usr/share/metainfo/more-news.metainfo.xml" \
    || fail "la ficha AppStream no declara el id esperado"
grep -q '<launchable type="desktop-id">com.dinamicas.more-news.desktop</launchable>' \
    "$WORK/root/usr/share/metainfo/more-news.metainfo.xml" \
    || fail "la ficha AppStream no apunta al .desktop de la aplicación"
[ -f "$WORK/root/usr/share/icons/hicolor/512x512/apps/more-news.png" ] \
    || fail "falta el icono de 512 px (usr/share/icons/hicolor/512x512/apps/more-news.png)"
[ -f "$WORK/root/usr/share/applications/com.dinamicas.more-news.desktop" ] \
    || fail "falta la entrada del menú (usr/share/applications/com.dinamicas.more-news.desktop)"
[ -f "$WORK/root/usr/lib/systemd/system/more-news-translator@.service" ] \
    || fail "falta la plantilla more-news-translator@.service (workers del traductor)"
ok "ficha de la tienda, icono y unidades"

# --- PostgreSQL desechable -------------------------------------------------
for d in /usr/lib/postgresql/*/bin; do
    [ -x "$d/initdb" ] && PGBIN="$d"
done
[ -n "$PGBIN" ] || fail "no hay PostgreSQL de servidor instalado (apt install postgresql)"
MAJOR="$(basename "$(dirname "$PGBIN")")"

EXTRA=()
if [ ! -f "/usr/share/postgresql/$MAJOR/extension/vector.control" ]; then
    if [ -n "${PGVECTOR_ROOT:-}" ] && [ -f "$PGVECTOR_ROOT/usr/share/postgresql/$MAJOR/extension/vector.control" ]; then
        # extension_control_path apunta al directorio *padre* (share), no a
        # share/extension: PostgreSQL añade "extension/" al buscar el .control.
        # Se conservan las rutas del sistema para no ocultar plpgsql ni las
        # extensiones que sí están instaladas.
        EXTRA+=("-c" "extension_control_path=$PGVECTOR_ROOT/usr/share/postgresql/$MAJOR:/usr/share/postgresql/$MAJOR")
        EXTRA+=("-c" "dynamic_library_path=$PGVECTOR_ROOT/usr/lib/postgresql/$MAJOR/lib:/usr/lib/postgresql/$MAJOR/lib")
    else
        fail "falta pgvector para PostgreSQL $MAJOR (apt install postgresql-$MAJOR-pgvector) o define PGVECTOR_ROOT"
    fi
fi

echo "PostgreSQL $MAJOR en el puerto $PORT (datos en $WORK/pgdata)"
"$PGBIN/initdb" -D "$WORK/pgdata" -U morenews -E UTF8 --locale=C.UTF-8 --auth=trust \
    >"$WORK/initdb.log" 2>&1 || { cat "$WORK/initdb.log"; fail "initdb"; }
"$PGBIN/pg_ctl" -D "$WORK/pgdata" -l "$WORK/postgres.log" -w \
    -o "-p $PORT -k $WORK -c listen_addresses=127.0.0.1 ${EXTRA[*]}" start >/dev/null \
    || { cat "$WORK/postgres.log"; fail "postgres no arranca"; }
"$PGBIN/createdb" -h 127.0.0.1 -p "$PORT" -U morenews morenews
ok "clúster temporal arrancado"

# --- Configuración y esquema del paquete -----------------------------------
mkdir -p "$WORK/etc" "$WORK/state/logs" "$WORK/state/wiki_images" "$WORK/state/tts_audio"
cat >"$WORK/etc/more-news.env" <<EOF
SERVER_HOST=127.0.0.1
SERVER_PORT=$HTTP_PORT
DB_HOST=127.0.0.1
DB_PORT=$PORT
DB_NAME=morenews
DB_USER=morenews
DB_PASS=smoke
PG_PASS=smoke
DATABASE_URL=postgres://morenews@127.0.0.1:$PORT/morenews?sslmode=disable
SECRET_KEY=prueba-de-humo
REDIS_URL=
MORENEWS_DATA_DIR=$WORK/state
WIKI_IMAGES_PATH=$WORK/state/wiki_images
TTS_AUDIO_PATH=$WORK/state/tts_audio
TARGET_LANGS=es
LOG_LEVEL=warn
EOF

export MORENEWS_ETC="$WORK/etc"
export MORENEWS_LIB="$WORK/root/usr/lib/more-news"
export MORENEWS_STATE="$WORK/state"

sh "$MORENEWS_LIB/scripts/apply-schema.sh"
ok "schema.sql + seed/core.sql aplicados"
sh "$MORENEWS_LIB/scripts/seed-feeds.sh"
FEEDS="$(PGPASSWORD=smoke psql -h 127.0.0.1 -p "$PORT" -U morenews -d morenews -tAc 'SELECT count(*) FROM feeds')"
[ "$FEEDS" -gt 1000 ] || fail "solo $FEEDS feeds sembrados"

# --- Servidor --------------------------------------------------------------
echo "arrancando el server del paquete en 127.0.0.1:$HTTP_PORT"
MORENEWS_ENV_FILE="$WORK/etc/more-news.env" "$MORENEWS_LIB/bin/server" >"$WORK/server.log" 2>&1 &
SERVER_PID=$!

for _ in $(seq 1 60); do
    if curl -fsS --max-time 2 "http://127.0.0.1:$HTTP_PORT/health" >/dev/null 2>&1; then
        break
    fi
    kill -0 "$SERVER_PID" 2>/dev/null || { tail -40 "$WORK/server.log"; fail "el server terminó"; }
    sleep 1
done
curl -fsS --max-time 3 "http://127.0.0.1:$HTTP_PORT/health" >/dev/null || { tail -40 "$WORK/server.log"; fail "/health"; }
ok "/health responde"

curl -fsS --max-time 5 "http://127.0.0.1:$HTTP_PORT/" | grep -qi 'id="root"' \
    || { tail -40 "$WORK/server.log"; fail "la SPA no se sirve desde el binario"; }
ok "SPA embebida servida por server"

curl -fsS --max-time 5 "http://127.0.0.1:$HTTP_PORT/api/stats" >/dev/null \
    || fail "/api/stats no responde"
ok "/api/stats responde"

# --- Ingesta de un feed local ----------------------------------------------
mkdir -p "$WORK/www"
cat >"$WORK/www/feed.xml" <<'XML'
<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0"><channel>
<title>Prueba More News</title><link>http://127.0.0.1/</link>
<description>feed local de la prueba de humo</description>
<item>
  <title>Noticia de prueba del paquete .deb</title>
  <link>http://127.0.0.1/noticia-1</link>
  <description>Contenido de prueba de la ingesta.</description>
  <pubDate>Wed, 09 Dec 2026 10:00:00 GMT</pubDate>
</item>
</channel></rss>
XML
FEED_PORT="$(python3 - "$((HTTP_PORT + 1))" <<'PY'
import socket
import sys

start = int(sys.argv[1])
for port in range(start, start + 40):
    sock = socket.socket()
    try:
        sock.bind(("127.0.0.1", port))
    except OSError:
        continue
    finally:
        sock.close()
    print(port)
    break
PY
)"
[ -n "$FEED_PORT" ] || fail "no hay puerto libre para el feed local (a partir de $((HTTP_PORT + 1)))"
( cd "$WORK/www" && exec python3 -m http.server "$FEED_PORT" --bind 127.0.0.1 ) \
    >"$WORK/http.log" 2>&1 &
HTTP_PID=$!
for _ in $(seq 1 20); do
    curl -fsS --max-time 2 "http://127.0.0.1:$FEED_PORT/feed.xml" >/dev/null 2>&1 && break
    sleep 0.5
done
curl -fsS --max-time 3 "http://127.0.0.1:$FEED_PORT/feed.xml" >/dev/null 2>&1 \
    || { tail -10 "$WORK/http.log"; fail "el servidor del feed local no responde en 127.0.0.1:$FEED_PORT"; }
PGPASSWORD=smoke psql -h 127.0.0.1 -p "$PORT" -U morenews -d morenews -q \
    -c "DELETE FROM feeds" \
    -c "INSERT INTO feeds (nombre, url, activo) VALUES ('Prueba local', 'http://127.0.0.1:$FEED_PORT/feed.xml', true)" \
    >/dev/null

( set -a; . "$WORK/etc/more-news.env"; set +a; exec "$MORENEWS_LIB/bin/rss-ingestor" ) \
    >"$WORK/ingestor.log" 2>&1 &
ING_PID=$!
NEWS=0
for _ in $(seq 1 60); do
    NEWS="$(PGPASSWORD=smoke psql -h 127.0.0.1 -p "$PORT" -U morenews -d morenews -tAc 'SELECT count(*) FROM noticias' | tr -d '[:space:]')"
    [ "${NEWS:-0}" -ge 1 ] && break
    kill -0 "$ING_PID" 2>/dev/null || break
    sleep 1
done
if [ "${NEWS:-0}" -lt 1 ]; then
    tail -30 "$WORK/ingestor.log"
    fail "el ingestor no insertó la noticia del feed local"
fi
ok "el ingestor insertó la noticia del feed local ($NEWS noticia/s)"
kill "$ING_PID" 2>/dev/null || true
kill "$HTTP_PID" 2>/dev/null || true
ING_PID=""
HTTP_PID=""

for t in app.schema feeds noticias traducciones users; do
    PGPASSWORD=smoke psql -h 127.0.0.1 -p "$PORT" -U morenews -d morenews -tAc "SELECT 1 FROM $t LIMIT 1" >/dev/null 2>&1 \
        || fail "falta la tabla $t"
done
ok "tablas del esquema presentes (app.schema, feeds, noticias, traducciones, users)"

VER="$(PGPASSWORD=smoke psql -h 127.0.0.1 -p "$PORT" -U morenews -d morenews -tAc 'SELECT version FROM app.schema')"
EXT="$(PGPASSWORD=smoke psql -h 127.0.0.1 -p "$PORT" -U morenews -d morenews -tAc "SELECT extversion FROM pg_extension WHERE extname='vector'")"
ok "esquema $VER, pgvector $EXT, $FEEDS feeds"
echo
echo "Prueba de humo correcta."
