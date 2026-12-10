#!/usr/bin/env bash
# Construye un repositorio APT firmado a partir de los .deb de rss/dist/.
#
# Es lo que hace que la App Center deje de marcar el paquete como
# «potencialmente inseguro»: un .deb instalado a mano (dpkg/apt install ./x.deb)
# no tiene procedencia, y la tienda lo señala. Si el paquete llega desde un
# repositorio con InRelease firmado por una clave que el sistema confía, la
# procedencia es verificable y el aviso desaparece.
#
#   ./rss/build-apt-repo.sh                    # firma con la clave GPG por defecto
#   ./rss/build-apt-repo.sh --key ABCD1234     # clave concreta
#   ./rss/build-apt-repo.sh --unsigned         # sin firma (la tienda seguirá avisando)
#   ./rss/build-apt-repo.sh --url https://more-news.example.com/apt
#
# Salida en rss/dist/apt/: pool/, dists/stable/{Release,InRelease,Release.gpg},
# more-news-archive-keyring.gpg y more-news.list (lo que se publica y lo que se añade en
# el equipo cliente).
#
# SPDX-License-Identifier: MIT
set -euo pipefail

EDITION_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DIST_DIR="$EDITION_DIR/dist"
OUT_DIR="$DIST_DIR/apt"
SUITE="stable"
COMPONENT="main"
ARCH="${ARCH:-amd64}"
ORIGIN="More News"
LABEL="More News"
DESCRIPTION="Repositorio APT de More News (edicion nativa Linux)"
KEY=""
SIGN=1
URL=""
KEYRING_NAME="more-news-archive-keyring.gpg"

log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

while [ "$#" -gt 0 ]; do
    case "$1" in
        --out) OUT_DIR="$2"; shift 2 ;;
        --dist) DIST_DIR="$2"; shift 2 ;;
        --suite) SUITE="$2"; shift 2 ;;
        --key) KEY="$2"; shift 2 ;;
        --url) URL="$2"; shift 2 ;;
        --unsigned) SIGN=0; shift ;;
        -h|--help) sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die "opción desconocida: $1" ;;
    esac
done

command -v python3 >/dev/null || die "falta python3"
command -v dpkg-deb >/dev/null || die "falta dpkg-deb (dpkg-dev)"

shopt -s nullglob
DEBS=("$DIST_DIR"/more-news_*_"$ARCH".deb)
shopt -u nullglob
[ "${#DEBS[@]}" -gt 0 ] || die "no hay .deb en $DIST_DIR (ejecuta antes ./rss/build-deb.sh)"

if [ "$SIGN" = "1" ]; then
    command -v gpg >/dev/null || die "falta gpg (o usa --unsigned)"
    export GPG_TTY="${GPG_TTY:-$(tty 2>/dev/null || echo /dev/null)}"
    if [ -n "$KEY" ]; then
        gpg --list-secret-keys "$KEY" >/dev/null 2>&1 \
            || die "la clave GPG '$KEY' no existe en el llavero"
    elif ! gpg --list-secret-keys >/dev/null 2>&1 || [ -z "$(gpg --list-secret-keys --with-colons 2>/dev/null | awk -F: '/^sec/ {print $5; exit}')" ]; then
        die "no hay ninguna clave GPG secreta; crea una con 'gpg --full-generate-key' o usa --unsigned"
    fi
fi

log "ensamblando el repositorio en $OUT_DIR"
python3 - "$DIST_DIR" "$OUT_DIR" "$SUITE" "$COMPONENT" "$ARCH" "$ORIGIN" "$LABEL" "$DESCRIPTION" <<'PY'
import gzip
import hashlib
import io
import os
import shutil
import subprocess
import sys

dist_dir, out_dir, suite, component, arch, origin, label, desc = sys.argv[1:9]

debs = sorted(
    os.path.join(dist_dir, f)
    for f in os.listdir(dist_dir)
    if f.startswith("more-news_") and f.endswith("_%s.deb" % arch)
)

def deb_field(path, field):
    out = subprocess.check_output(["dpkg-deb", "-f", path, field]).decode().strip()
    return out

packages = []
for deb in debs:
    name = deb_field(deb, "Package")
    version = deb_field(deb, "Version")
    dep = deb_field(deb, "Depends")
    inst = deb_field(deb, "Installed-Size")
    summary = deb_field(deb, "Description").splitlines()[0]
    dest_rel = "pool/%s/%s/%s" % (component, name[0], os.path.basename(deb))
    dest = os.path.join(out_dir, dest_rel)
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    shutil.copy2(deb, dest)
    data = open(dest, "rb").read()
    packages.append(
        "Package: %s\nVersion: %s\nArchitecture: %s\nMaintainer: %s\n"
        "Installed-Size: %s\nDepends: %s\nFilename: %s\nSize: %d\n"
        "SHA256: %s\nDescription: %s\n"
        % (
            name,
            version,
            arch,
            deb_field(deb, "Maintainer"),
            inst,
            dep,
            dest_rel,
            len(data),
            hashlib.sha256(data).hexdigest(),
            summary,
        )
    )

dists = os.path.join(out_dir, "dists", suite)
bindir = os.path.join(dists, component, "binary-%s" % arch)
os.makedirs(bindir, exist_ok=True)
packages_text = "\n".join(packages) + "\n"
packages_path = os.path.join(bindir, "Packages")
open(packages_path, "w").write(packages_text)
with gzip.GzipFile(filename="", mode="wb", fileobj=open(packages_path + ".gz", "wb"), mtime=0) as fh:
    fh.write(packages_text.encode())

def sums(path):
    data = open(path, "rb").read()
    return (
        hashlib.md5(data).hexdigest(),
        hashlib.sha1(data).hexdigest(),
        hashlib.sha256(data).hexdigest(),
        len(data),
    )

entries = []
for base in (packages_path, packages_path + ".gz"):
    md5, sha1, sha256, size = sums(base)
    entries.append((os.path.relpath(base, dists), md5, sha1, sha256, size))

release = [
    "Origin: %s" % origin,
    "Label: %s" % label,
    "Suite: %s" % suite,
    "Codename: %s" % suite,
    "Date: %s" % subprocess.check_output(
        ["date", "-u", "-R"]).decode().strip(),
    "Architectures: %s" % arch,
    "Components: %s" % component,
    "Description: %s" % desc,
    "MD5Sum:",
]
release += [" %s %16d %s" % (md5, size, rel) for rel, md5, _, _, size in entries]
release.append("SHA1:")
release += [" %s %16d %s" % (sha1, size, rel) for rel, _, sha1, _, size in entries]
release.append("SHA256:")
release += [" %s %16d %s" % (sha256, size, rel) for rel, _, _, sha256, size in entries]
open(os.path.join(dists, "Release"), "w").write("\n".join(release) + "\n")
PY

if [ "$SIGN" = "1" ]; then
    log "firmando Release (InRelease + Release.gpg)"
    KEYARG=()
    [ -n "$KEY" ] && KEYARG=(--local-user "$KEY")
    gpg --batch --yes "${KEYARG[@]}" --digest-algo SHA256 \
        --clearsign -o "$OUT_DIR/dists/$SUITE/InRelease" "$OUT_DIR/dists/$SUITE/Release"
    gpg --batch --yes "${KEYARG[@]}" --digest-algo SHA256 \
        --armor --detach-sign -o "$OUT_DIR/dists/$SUITE/Release.gpg" "$OUT_DIR/dists/$SUITE/Release"
    log "exportando la clave pública"
    gpg --batch --yes "${KEYARG[@]}" --armor --export ${KEY:+"$KEY"} >"$OUT_DIR/$KEYRING_NAME"
else
    log "repositorio sin firmar (--unsigned)"
fi

PUBLIC_URL="${URL:-https://TU-DOMINIO/more-news/apt}"
cat >"$OUT_DIR/more-news.list" <<EOF
# Añade este repositorio en el equipo cliente:
#
#   sudo install -d -m 0755 /etc/apt/keyrings
#   sudo install -m 0644 $KEYRING_NAME /etc/apt/keyrings/more-news-archive-keyring.gpg
#   echo "deb [signed-by=/etc/apt/keyrings/more-news-archive-keyring.gpg] $PUBLIC_URL $SUITE $COMPONENT" \\
#     | sudo tee /etc/apt/sources.list.d/more-news.list
#   sudo apt update && sudo apt install more-news
deb [signed-by=/etc/apt/keyrings/more-news-archive-keyring.gpg] $PUBLIC_URL $SUITE $COMPONENT
EOF

log "repositorio listo en $OUT_DIR"
find "$OUT_DIR" -maxdepth 6 -type f | sed "s|^$OUT_DIR/|  |" | sort | head -20
log "publica $OUT_DIR en $PUBLIC_URL y sigue las instrucciones de $OUT_DIR/more-news.list"
