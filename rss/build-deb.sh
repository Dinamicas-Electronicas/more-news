#!/usr/bin/env bash
# Construye el paquete .deb de la edición Linux nativa de RSS2.
#
# No modifica el árbol original: copia las fuentes a rss/build/, compila allí
# el frontend y los binarios Go (con la SPA embebida) y ensambla el paquete en
# rss/dist/. Los únicos requisitos del equipo de build son bash, tar, curl,
# dpkg-deb y python3; Go y Node se descargan en rss/.toolchain/ si faltan.
#
#   ./rss/build-deb.sh                 # paquete completo (SPA + API + workers)
#   ./rss/build-deb.sh --clean         # borra rss/build y rss/dist antes
#   ./rss/build-deb.sh --no-frontend   # reutiliza rss/build/frontend/dist
#   ./rss/build-deb.sh --version 1.2.3
#
# Salida: rss/dist/rss2_<versión>_amd64.deb + SHA256SUMS
#
# SPDX-License-Identifier: MIT
set -euo pipefail
umask 022

EDITION_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE_DIR="$(cd "$EDITION_DIR/.." && pwd)"
BUILD_DIR="$EDITION_DIR/build"
STAGE="$BUILD_DIR/pkg"
CACHE="$EDITION_DIR/.toolchain"
OUT_DIR="$EDITION_DIR/dist"
VERSION="$(tr -d '[:space:]' <"$EDITION_DIR/version")"
ARCH="${ARCH:-amd64}"
GO_VERSION="${GO_VERSION:-1.27.5}"
NODE_VERSION="${NODE_VERSION:-22.22.1}"
NO_FRONTEND=0
CLEAN=0

log() { printf '\033[1;34m==>\033[0m %s\n' "$*" >&2; }
die() { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

usage() {
    sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --version) VERSION="$2"; shift 2 ;;
        --out) OUT_DIR="$2"; shift 2 ;;
        --no-frontend) NO_FRONTEND=1; shift ;;
        --clean) CLEAN=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "opción desconocida: $1" ;;
    esac
done

command -v dpkg-deb >/dev/null || die "falta dpkg-deb (paquete dpkg-dev)"
command -v python3 >/dev/null || die "falta python3"
command -v tar >/dev/null || die "falta tar"
command -v curl >/dev/null || die "falta curl"

if [ "$CLEAN" = "1" ]; then
    log "limpiando $BUILD_DIR y $OUT_DIR"
    rm -rf "$BUILD_DIR" "$OUT_DIR"
fi
mkdir -p "$BUILD_DIR" "$OUT_DIR" "$CACHE"

# --- Herramientas de compilación -------------------------------------------
download_go() {
    local tgz="$CACHE/go.tar.gz" want
    log "descargando Go $GO_VERSION en $CACHE"
    curl -fsSL -o "$tgz" "https://go.dev/dl/go${GO_VERSION}.linux-amd64.tar.gz"
    want="$(curl -fsSL 'https://go.dev/dl/?mode=json' | python3 -c '
import json,sys
ver="go'$GO_VERSION'"
for rel in json.load(sys.stdin):
    if rel.get("version")==ver:
        for f in rel.get("files",[]):
            if f.get("filename")==ver+".linux-amd64.tar.gz":
                print(f["sha256"]); raise SystemExit
raise SystemExit("sin checksum para "+ver)
')" || die "no se pudo obtener el SHA-256 de Go $GO_VERSION"
    printf '%s  %s\n' "$want" "$tgz" | sha256sum -c --status - || die "checksum de Go no válido"
    rm -rf "$CACHE/go"
    tar -C "$CACHE" -xzf "$tgz"
    rm -f "$tgz"
}

resolve_go() {
    if [ -n "${GO:-}" ]; then printf '%s\n' "$GO"; return; fi
    if [ -x "$CACHE/go/bin/go" ]; then printf '%s\n' "$CACHE/go/bin/go"; return; fi
    if command -v go >/dev/null 2>&1; then command -v go; return; fi
    download_go
    printf '%s\n' "$CACHE/go/bin/go"
}

download_node() {
    local pkg="node-v${NODE_VERSION}-linux-x64" tgz="$CACHE/node.tar.xz" sums
    log "descargando Node ${NODE_VERSION} en $CACHE"
    curl -fsSL -o "$tgz" "https://nodejs.org/dist/v${NODE_VERSION}/${pkg}.tar.xz"
    sums="$(curl -fsSL "https://nodejs.org/dist/v${NODE_VERSION}/SHASUMS256.txt")" \
        || die "no se pudo descargar SHASUMS256.txt de Node"
    printf '%s\n' "$sums" | grep " ${pkg}.tar.xz\$" | sed "s|${pkg}.tar.xz|$tgz|" | sha256sum -c --status - \
        || die "checksum de Node no válido"
    rm -rf "$CACHE/node"
    tar -C "$CACHE" -xJf "$tgz"
    mv "$CACHE/$pkg" "$CACHE/node"
    rm -f "$tgz"
}

resolve_node_dir() {
    if [ -x "$CACHE/node/bin/node" ]; then printf '%s\n' "$CACHE/node/bin"; return; fi
    if command -v node >/dev/null 2>&1 && command -v npm >/dev/null 2>&1; then
        dirname "$(command -v node)"; return
    fi
    download_node
    printf '%s\n' "$CACHE/node/bin"
}

GO_BIN="$(resolve_go)"
GO="$GO_BIN"
log "Go: $("$GO" version)"

# --- Frontend --------------------------------------------------------------
build_frontend() {
    local dest="$BUILD_DIR/frontend"
    if [ -f "$dest/dist/index.html" ]; then
        log "frontend ya compilado en $dest/dist (se reutiliza)"
        return
    fi
    if [ "$NO_FRONTEND" = "1" ]; then
        die "no hay frontend compilado y se pasó --no-frontend (quita la opción o borra $BUILD_DIR)"
    fi
    local nodebin
    nodebin="$(resolve_node_dir)"
    export PATH="$nodebin:$PATH"
    log "Node: $(node --version), npm: $(npm --version)"
    rm -rf "$dest"
    mkdir -p "$dest"
    log "copiando frontend/ a $dest"
    tar -C "$SOURCE_DIR/frontend" -cf - \
        --exclude=./node_modules --exclude=./dist --exclude=./coverage . | tar -C "$dest" -xf -
    log "npm ci + npm run build"
    (
        cd "$dest"
        export npm_config_cache="$BUILD_DIR/.npm-cache"
        export npm_config_fund=false npm_config_audit=false
        npm ci --no-audit --no-fund --prefer-offline
        npm run build
    )
    [ -f "$dest/dist/index.html" ] || die "el build del frontend no generó dist/index.html"
}

# --- Fuentes y parches de la edición Linux ---------------------------------
patch_system_hw() {
    # Engancha los datos de RAM/disco de Linux en getHardware() sin mantener
    # una copia completa de system.go. Se verifica que el punto de anclaje
    # exista una sola vez: si upstream cambia, el build falla en vez de
    # producir un panel con ceros.
    python3 - "$BUILD_DIR/src/backend/internal/handlers/system.go" <<'PY'
import io
import sys

path = sys.argv[1]
src = io.open(path, encoding="utf-8").read()
old = "\th := systemHardware{CPUCores: runtime.NumCPU()}\n"
new = old + "\tfillHostHardware(&h)\n"
if src.count(old) != 1:
    raise SystemExit("system.go: punto de anclaje de fillHostHardware no encontrado (o repetido)")
io.open(path, "w", encoding="utf-8").write(src.replace(old, new))
PY
}

stage_sources() {
    log "copiando backend/ y rss-ingestor-go/ a $BUILD_DIR/src"
    rm -rf "$BUILD_DIR/src"
    mkdir -p "$BUILD_DIR/src"
    tar -C "$SOURCE_DIR" -cf - \
        --exclude=backend/internal/webui/dist \
        backend rss-ingestor-go | tar -C "$BUILD_DIR/src" -xf -

    log "incrustando la SPA en backend/internal/webui/dist"
    mkdir -p "$BUILD_DIR/src/backend/internal/webui/dist"
    cp -a "$BUILD_DIR/frontend/dist/." "$BUILD_DIR/src/backend/internal/webui/dist/"

    log "aplicando el overlay de la edición Linux"
    cp -a "$EDITION_DIR/overlay/." "$BUILD_DIR/src/"
    patch_system_hw
}

build_go() {
    local out="$BUILD_DIR/bin"
    rm -rf "$out"
    mkdir -p "$out"
    log "compilando binarios Go (linux/$ARCH, SPA embebida)"
    (
        cd "$BUILD_DIR/src/backend"
        export CGO_ENABLED=0 GOOS=linux GOARCH="$ARCH"
        export GOFLAGS="-trimpath -buildvcs=false"
        for cmd in server scraper discovery topics wiki_worker event_clustering sanitize entityscan; do
            "$GO" build -tags webui -ldflags "-s -w" -o "$out/$cmd" "./cmd/$cmd"
        done
    )
    (
        cd "$BUILD_DIR/src/rss-ingestor-go"
        export CGO_ENABLED=0 GOOS=linux GOARCH="$ARCH"
        "$GO" build -trimpath -buildvcs=false -ldflags "-s -w" -o "$out/rss-ingestor" .
    )
}

# --- Ficha de la aplicación (App Center / GNOME Software) -------------------
make_metainfo() {
    local src="$EDITION_DIR/debian/rss2.metainfo.xml.in"
    local dst="$STAGE/usr/share/metainfo/rss2.metainfo.xml"
    [ -f "$src" ] || die "falta $src"
    install -d "$STAGE/usr/share/metainfo" "$STAGE/usr/share/doc/rss2/screenshots"
    # @VERSION@/@DATE@ los rellena el build: la ficha enseña la versión real del
    # paquete en la tienda.
    sed -e "s|@VERSION@|$VERSION|g" \
        -e "s|@DATE@|$(date -u +%Y-%m-%d)|g" "$src" >"$dst"
    chmod 0644 "$dst"
    cp "$EDITION_DIR"/screenshots/*.png "$STAGE/usr/share/doc/rss2/screenshots/" 2>/dev/null || true
    # Validación de la ficha si el equipo de build tiene appstreamcli
    # (paquete appstream). No aborta: versiones antiguas del validador son más
    # estrictas con etiquetas nuevas (developer, releases…).
    if command -v appstreamcli >/dev/null 2>&1; then
        if appstreamcli validate --no-net "$dst" >/dev/null 2>&1; then
            log "ficha AppStream válida"
        else
            log "aviso: appstreamcli marca problemas en la ficha:"
            appstreamcli validate --no-net "$dst" || true
        fi
    fi
}

# --- Iconos ----------------------------------------------------------------
make_icons() {
    local logo="$SOURCE_DIR/windows/assets/rss2-logo.png"
    local dest="$STAGE/usr/share/icons/hicolor"
    [ -f "$logo" ] || { log "aviso: no hay logo en windows/assets; se omite el icono"; return; }
    local tool=""
    command -v magick >/dev/null 2>&1 && tool="magick"
    [ -z "$tool" ] && command -v convert >/dev/null 2>&1 && tool="convert"
    local pil=0
    if [ -z "$tool" ] && python3 -c 'import PIL' >/dev/null 2>&1; then
        pil=1
        python3 - "$logo" "$dest" <<'PY'
import os
import sys
from PIL import Image

logo, dest = sys.argv[1], sys.argv[2]
img = Image.open(logo)
for size in (16, 32, 48, 64, 128, 256, 512):
    out = os.path.join(dest, "%dx%d" % (size, size), "apps")
    os.makedirs(out, exist_ok=True)
    img.resize((size, size), Image.LANCZOS).save(os.path.join(out, "rss2.png"))
PY
    fi
    local size
    for size in 16 32 48 64 128 256 512; do
        install -d "$dest/${size}x${size}/apps"
        if [ -n "$tool" ]; then
            "$tool" "$logo" -resize "${size}x${size}" "$dest/${size}x${size}/apps/rss2.png"
        elif [ "$pil" = "0" ]; then
            cp "$logo" "$dest/${size}x${size}/apps/rss2.png"
        fi
    done
    if [ -z "$tool" ] && [ "$pil" = "0" ]; then
        log "aviso: sin ImageMagick ni Pillow; los iconos son el logo a tamaño original"
    fi
    install -d "$STAGE/usr/share/pixmaps"
    cp "$dest/256x256/apps/rss2.png" "$STAGE/usr/share/pixmaps/rss2.png"
}

# --- Ensamblado ------------------------------------------------------------
assemble() {
    log "ensamblando el paquete en $STAGE"
    rm -rf "$STAGE"
    install -d "$STAGE/DEBIAN" \
        "$STAGE/usr/bin" \
        "$STAGE/usr/lib/rss2/bin" \
        "$STAGE/usr/lib/rss2/scripts" \
        "$STAGE/usr/lib/rss2/database/seed" \
        "$STAGE/usr/lib/rss2/ai" \
        "$STAGE/usr/share/applications" \
        "$STAGE/usr/share/doc/rss2" \
        "$STAGE/usr/lib/systemd/system" \
        "$STAGE/etc/polkit-1/rules.d"

    # Binarios (el nombre instalado coincide con el de la unidad systemd).
    install -m 0755 "$BUILD_DIR/bin/server"            "$STAGE/usr/lib/rss2/bin/server"
    install -m 0755 "$BUILD_DIR/bin/rss-ingestor"      "$STAGE/usr/lib/rss2/bin/rss-ingestor"
    install -m 0755 "$BUILD_DIR/bin/scraper"           "$STAGE/usr/lib/rss2/bin/scraper"
    install -m 0755 "$BUILD_DIR/bin/discovery"         "$STAGE/usr/lib/rss2/bin/discovery"
    install -m 0755 "$BUILD_DIR/bin/topics"            "$STAGE/usr/lib/rss2/bin/topics"
    install -m 0755 "$BUILD_DIR/bin/wiki_worker"       "$STAGE/usr/lib/rss2/bin/wiki"
    install -m 0755 "$BUILD_DIR/bin/event_clustering"  "$STAGE/usr/lib/rss2/bin/event-clustering"
    install -m 0755 "$BUILD_DIR/bin/sanitize"          "$STAGE/usr/lib/rss2/bin/sanitize"
    install -m 0755 "$BUILD_DIR/bin/entityscan"        "$STAGE/usr/lib/rss2/bin/entityscan"

    # Base de datos y semillas.
    install -m 0644 "$SOURCE_DIR/database/schema.sql"            "$STAGE/usr/lib/rss2/database/schema.sql"
    install -m 0644 "$SOURCE_DIR/database/seed/core.sql"         "$STAGE/usr/lib/rss2/database/seed/core.sql"
    install -m 0644 "$SOURCE_DIR/database/schema.version"        "$STAGE/usr/lib/rss2/database/schema.version"
    install -m 0644 "$SOURCE_DIR/feeds.csv"                      "$STAGE/usr/lib/rss2/feeds.csv"
    install -m 0644 "$SOURCE_DIR/entity_config.json"             "$STAGE/usr/lib/rss2/entity_config.json"

    # Pack de IA (código y requirements; los modelos se bajan aparte).
    cp -a "$SOURCE_DIR/workers" "$STAGE/usr/lib/rss2/ai/workers"
    rm -rf "$STAGE/usr/lib/rss2/ai/workers/tests" "$STAGE/usr/lib/rss2/ai/workers/tts"
    find "$STAGE/usr/lib/rss2/ai" -name '__pycache__' -type d -prune -exec rm -rf {} +
    mkdir -p "$STAGE/usr/lib/rss2/ai/translator"
    cp -a "$SOURCE_DIR/translator/workers" "$STAGE/usr/lib/rss2/ai/translator/workers"
    find "$STAGE/usr/lib/rss2/ai/translator" -name '__pycache__' -type d -prune -exec rm -rf {} +
    install -m 0644 "$EDITION_DIR/ai/requirements-linux.txt" "$STAGE/usr/lib/rss2/ai/requirements-linux.txt"

    # Scripts de instalación y control.
    for s in common.sh apply-schema.sh seed-feeds.sh install-db.sh ai-setup.sh postgres-start; do
        install -m 0755 "$EDITION_DIR/scripts/$s" "$STAGE/usr/lib/rss2/scripts/$s"
    done
    install -m 0755 "$EDITION_DIR/scripts/rss2ctl" "$STAGE/usr/bin/rss2ctl"

    # Escritorio.
    install -m 0755 "$EDITION_DIR/desktop/rss2-desktop" "$STAGE/usr/bin/rss2-desktop"
    install -m 0644 "$EDITION_DIR/desktop/rss2.desktop" "$STAGE/usr/share/applications/rss2.desktop"

    # systemd + polkit.
    install -m 0644 "$EDITION_DIR"/systemd/*.service "$STAGE/usr/lib/systemd/system/"
    install -m 0644 "$EDITION_DIR/polkit/49-rss2.rules" "$STAGE/etc/polkit-1/rules.d/49-rss2.rules"

    # Documentación y licencia.
    install -m 0644 "$SOURCE_DIR/README.md" "$STAGE/usr/share/doc/rss2/README.md"
    install -m 0644 "$SOURCE_DIR/docs/LINUX.md" "$STAGE/usr/share/doc/rss2/LINUX.md"
    install -m 0644 "$SOURCE_DIR/docs/QUE-ES-RSS2.md" "$STAGE/usr/share/doc/rss2/QUE-ES-RSS2.md"
    install -m 0644 "$EDITION_DIR/README.md" "$STAGE/usr/share/doc/rss2/BUILD-LINUX.md"
    install -m 0644 "$SOURCE_DIR/LICENSE" "$STAGE/usr/share/doc/rss2/copyright"

    make_icons
    make_metainfo

    # Normaliza permisos: dpkg espera ficheros 0644/0755 y directorios 0755.
    find "$STAGE" -type d -exec chmod 0755 {} +
    find "$STAGE" -type f -exec chmod a+r,go-w {} +

    # Mantenedor: los scripts del paquete deben ser válidos antes de empaquetar.
    local f
    for f in "$EDITION_DIR"/scripts/*.sh "$EDITION_DIR/scripts/postgres-start" "$EDITION_DIR/scripts/rss2ctl"; do
        sh -n "$f" || die "error de sintaxis sh en $f"
    done
    bash -n "$EDITION_DIR/scripts/rss2ctl"
    bash -n "$EDITION_DIR/scripts/ai-setup.sh"
    bash -n "$EDITION_DIR/build-deb.sh"
    for f in "$EDITION_DIR/debian/postinst" "$EDITION_DIR/debian/prerm" "$EDITION_DIR/debian/postrm"; do
        sh -n "$f" || die "error de sintaxis sh en $f"
    done

    install -m 0755 "$EDITION_DIR/debian/postinst" "$STAGE/DEBIAN/postinst"
    install -m 0755 "$EDITION_DIR/debian/prerm"    "$STAGE/DEBIAN/prerm"
    install -m 0755 "$EDITION_DIR/debian/postrm"   "$STAGE/DEBIAN/postrm"

    local size
    size="$(du -sk --exclude=DEBIAN "$STAGE" | cut -f1)"
    sed -e "s/@VERSION@/$VERSION/g" -e "s/@ARCH@/$ARCH/g" -e "s/@INSTALLED_SIZE@/$size/g" \
        "$EDITION_DIR/debian/control.in" >"$STAGE/DEBIAN/control"
    chmod 0644 "$STAGE/DEBIAN/control"

    ( cd "$STAGE" && find . -path ./DEBIAN -prune -o -type f -print | sed 's|^\./||' | sort \
        | xargs -r md5sum ) >"$STAGE/DEBIAN/md5sums"
    chmod 0644 "$STAGE/DEBIAN/md5sums"
}

# --- Paquete ---------------------------------------------------------------
build_deb() {
    local deb="$OUT_DIR/rss2_${VERSION}_${ARCH}.deb"
    log "generando $deb"
    dpkg-deb --root-owner-group --build "$STAGE" "$deb" >/dev/null
    ( cd "$OUT_DIR" && sha256sum "$(basename "$deb")" > SHA256SUMS )
    log "contenido:"
    dpkg-deb -I "$deb" | sed 's/^/    /'
    printf '\n'
    log "tamaño: $(du -h "$deb" | cut -f1)  sha256: $(cut -d' ' -f1 "$OUT_DIR/SHA256SUMS")"
    log "instalar con: sudo apt install ./$(basename "$deb")"
}

build_frontend
stage_sources
build_go
assemble
build_deb
