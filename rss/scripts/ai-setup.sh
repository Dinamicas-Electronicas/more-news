#!/bin/bash
# Instala el pack de IA local (detección de idioma, NER, embeddings y
# traducción NLLB) en un entorno virtual propio.
#
# No se ejecuta al instalar el paquete: descarga varios GB de modelos desde
# Internet. Se lanza con `sudo more-newsctl ai install` (que lo ejecuta como el
# usuario morenews).
#
# Si el sistema no tiene Python 3.11/3.12 (Ubuntu 26.04 trae 3.14, para el que
# spaCy/CTranslate2 aún no publican ruedas), se descarga un Python 3.12
# portátil de python-build-standalone, verificado con su SHA-256.
#
#   ai-setup.sh install   crea el entorno, instala dependencias y modelos
#   ai-setup.sh status    muestra qué hay instalado
#
# SPDX-License-Identifier: MIT
set -euo pipefail

MORENEWS_SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
. "$MORENEWS_SCRIPT_DIR/common.sh"
load_env || morenews_die "falta $MORENEWS_ENV (¿está instalado el paquete more-news?)"

AI="$MORENEWS_STATE/ai"
VENV="$AI/venv"
PY="$VENV/bin/python"
PYROOT="$AI/python"
HF="$AI/hf-cache"
MODELS="$AI/models"

mkdir -p "$MODELS" "$HF" "$MORENEWS_LOG"

# sentence-transformers comprueba rutas relativas (p. ej.
# "sentence-transformers/<modelo>/modules.json") antes de descargar. Si el
# proceso hereda un CWD al que morenews no puede acceder (típico: /home/<otro>
# al lanzar `sudo more-newsctl ai install`), ese stat lanza PermissionError.
# Trabajar siempre desde el directorio del pack, que es suyo.
cd "$AI"

compatible_python() {
    case "$1" in
        3.11|3.12) return 0 ;;
        *) return 1 ;;
    esac
}

pyver() {
    "$1" -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null || true
}

system_python() {
    local c
    for c in python3.12 python3.11; do
        if command -v "$c" >/dev/null 2>&1; then
            command -v "$c"
            return 0
        fi
    done
    command -v python3
}

# Descarga python-build-standalone 3.12 (x86_64) en $PYROOT.
install_portable_python() {
    local sys_py="$1" api meta url name sha
    morenews_log "descargando Python 3.12 portátil (python-build-standalone)"
    api="https://api.github.com/repos/astral-sh/python-build-standalone/releases/latest"

    meta="$("$sys_py" - "$api" <<'PYCODE'
import json
import sys
import urllib.request

header = {"User-Agent": "more-news-installer"}
req = urllib.request.Request(sys.argv[1], headers=header)
with urllib.request.urlopen(req, timeout=60) as resp:
    data = json.load(resp)

tag = data["tag_name"]
candidates = [
    a for a in data["assets"]
    if a["name"].startswith("cpython-3.12")
    and a["name"].endswith(".tar.gz")
    and "x86_64-unknown-linux-gnu-install_only" in a["name"]
]
if not candidates:
    raise SystemExit("sin assets de Python 3.12 para x86_64")
preferred = [a for a in candidates if "install_only_stripped" in a["name"]] or candidates
preferred.sort(key=lambda a: a["name"], reverse=True)
asset = preferred[0]

sha = ""
try:
    url = f"https://github.com/astral-sh/python-build-standalone/releases/download/{tag}/SHA256SUMS"
    with urllib.request.urlopen(urllib.request.Request(url, headers=header), timeout=60) as resp:
        for line in resp.read().decode().splitlines():
            parts = line.split()
            if len(parts) >= 2 and parts[-1].lstrip("*") == asset["name"]:
                sha = parts[0]
                break
except Exception as exc:  # noqa: BLE001 - el checksum es opcional
    print(f"aviso: no se pudo leer SHA256SUMS: {exc}", file=sys.stderr)

print(asset["browser_download_url"])
print(asset["name"])
print(sha)
PYCODE
)"

    url="$(printf '%s\n' "$meta" | sed -n 1p)"
    name="$(printf '%s\n' "$meta" | sed -n 2p)"
    sha="$(printf '%s\n' "$meta" | sed -n 3p)"
    [ -n "$url" ] && [ -n "$name" ] || morenews_die "no se pudo resolver la descarga de Python portátil"

    curl -fL --retry 3 --retry-delay 2 -o "$AI/$name" "$url"
    if [ -n "$sha" ]; then
        printf '%s  %s\n' "$sha" "$AI/$name" | sha256sum -c --status - \
            || morenews_die "el SHA-256 del Python portátil no coincide"
    else
        morenews_log "aviso: sin SHA-256 publicado para $name"
    fi
    rm -rf "$PYROOT"
    tar -C "$AI" -xzf "$AI/$name"
    rm -f "$AI/$name"
    [ -x "$PYROOT/bin/python3" ] || morenews_die "el Python portátil no se extrajo en $PYROOT"
    compatible_python "$(pyver "$PYROOT/bin/python3")" \
        || morenews_die "el Python descargado no es 3.11/3.12 ($("$PYROOT/bin/python3" -V 2>&1))"
}

# Devuelve un intérprete 3.11/3.12 utilizable, descargando uno portátil si el
# del sistema es más nuevo.
ensure_base_python() {
    local c ver
    if [ -x "$PYROOT/bin/python3" ] && compatible_python "$(pyver "$PYROOT/bin/python3")"; then
        printf '%s\n' "$PYROOT/bin/python3"
        return 0
    fi
    c="$(system_python)" || morenews_die "falta python3"
    ver="$(pyver "$c")"
    if compatible_python "$ver"; then
        printf '%s\n' "$c"
        return 0
    fi
    morenews_log "el Python del sistema es $ver; spaCy/CTranslate2 necesitan 3.11-3.12"
    install_portable_python "$c"
    printf '%s\n' "$PYROOT/bin/python3"
}

install_pack() {
    local base
    base="$(ensure_base_python)"
    "$base" -c 'import venv' >/dev/null 2>&1 \
        || morenews_die "el intérprete $base no incluye el módulo venv"

    if [ -x "$PY" ] && ! compatible_python "$(pyver "$PY")"; then
        morenews_log "recreando el entorno virtual: $(pyver "$PY") no sirve para estas ruedas"
        rm -rf "$VENV"
    fi
    if [ ! -x "$PY" ]; then
        morenews_log "creando el entorno virtual con $("$base" -V 2>&1)"
        "$base" -m venv "$VENV"
    fi
    # Los scripts de consola (ct2-transformers-converter, spacy) viven en el
    # venv: sin esto prepare_model no los encuentra.
    export PATH="$VENV/bin:$PATH"

    morenews_log "actualizando pip"
    "$PY" -m pip install --quiet --upgrade pip wheel setuptools

    # torch desde el índice de CPU: el wheel de PyPI arrastra ~2-3 GB de
    # librerías CUDA que estos workers no usan.
    if ! "$PY" -c 'import torch' >/dev/null 2>&1; then
        morenews_log "instalando torch (CPU)"
        "$PY" -m pip install --index-url https://download.pytorch.org/whl/cpu "torch==2.15.0"
    fi

    morenews_log "instalando dependencias de los workers"
    HF_HOME="$HF" "$PY" -m pip install -r "$MORENEWS_LIB/ai/requirements-linux.txt"

    morenews_log "descargando modelos de spaCy (es/en)"
    HF_HOME="$HF" "$PY" -m spacy download es_core_news_lg
    HF_HOME="$HF" "$PY" -m spacy download en_core_web_lg

    if [ ! -f "$MODELS/embeddings/config.json" ]; then
        morenews_log "descargando el modelo de embeddings"
        HF_HOME="$HF" EMB_MODELS="$MODELS" "$PY" - <<'PYCODE'
import os
from sentence_transformers import SentenceTransformer

dest = os.path.join(os.environ["EMB_MODELS"], "embeddings")
model = SentenceTransformer("sentence-transformers/paraphrase-multilingual-MiniLM-L12-v2")
model.save(dest)
print("embeddings ->", dest)
PYCODE
    fi

    export CT2_MODEL_PATH="$MODELS/nllb-ct2"
    export CT2_COMPUTE_TYPE=int8
    export UNIVERSAL_MODEL=facebook/nllb-200-distilled-600M
    export HF_HOME="$HF"
    if [ ! -f "$CT2_MODEL_PATH/model.bin" ]; then
        morenews_log "convirtiendo NLLB a CTranslate2 (puede tardar varios minutos y ~2,4 GB)"
        (cd "$MORENEWS_LIB/ai/translator" && PYTHONPATH="$MORENEWS_LIB/ai/translator" "$PY" -m workers.prepare_model)
    fi

    if [ ! -f "$MODELS/nllb-tokenizer/tokenizer_config.json" ]; then
        morenews_log "guardando el tokenizer de NLLB"
        HF_HOME="$HF" TOKENIZER_DIR="$MODELS/nllb-tokenizer" "$PY" - <<'PYCODE'
import os
from transformers import AutoTokenizer

tok = AutoTokenizer.from_pretrained("facebook/nllb-200-distilled-600M")
tok.save_pretrained(os.environ["TOKENIZER_DIR"])
print("tokenizer ->", os.environ["TOKENIZER_DIR"])
PYCODE
    fi

    install -m 0644 "$MORENEWS_LIB/entity_config.json" "$AI/entity_config.json" 2>/dev/null || true
    morenews_log "pack de IA listo"
    status_pack
}

# nvidia_check comprueba que CTranslate2 puede ejecutar en la GPU e imprime el
# mejor compute_type soportado (stdout). Todo lo demás va a stderr para que el
# llamador pueda capturar solo el tipo.
nvidia_check() {
    [ -x "$PY" ] || morenews_die "el pack de IA no está instalado (sudo more-newsctl ai install)"
    [ -f "$MODELS/nllb-ct2/model.bin" ] || morenews_die "falta el modelo NLLB (sudo more-newsctl ai install)"
    local libs
    libs="$(nvidia_lib_path)"
    [ -n "$libs" ] || morenews_die "faltan las librerías CUDA en el venv (nvidia-cublas-cu12, nvidia-cudnn-cu12)"
    LD_LIBRARY_PATH="$libs${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
    CT2_MODEL_PATH="$MODELS/nllb-ct2" \
    CT2_TOKENIZER_PATH="$MODELS/nllb-tokenizer" \
    "$PY" - <<'PYCODE'
import os
import sys

import ctranslate2
from transformers import AutoTokenizer

PREF = ["int8_float16", "int8_bfloat16", "float16", "bfloat16", "int8", "float32"]

try:
    supported = ctranslate2.get_supported_compute_types("cuda")
except Exception as exc:  # noqa: BLE001
    sys.exit(f"CTranslate2 no puede usar CUDA: {exc}")
if not supported:
    sys.exit("CTranslate2 no ve ningún dispositivo CUDA")

compute_type = next((c for c in PREF if c in supported), None)
if not compute_type:
    sys.exit(f"la GPU no admite ningún tipo de cálculo de CTranslate2 (soporta: {sorted(supported)})")

print(f"tipos soportados por la GPU: {sorted(supported)}", file=sys.stderr)
print(f"probando device=cuda compute_type={compute_type}", file=sys.stderr)

tokenizer = AutoTokenizer.from_pretrained(os.environ["CT2_TOKENIZER_PATH"])
tokenizer.src_lang = "eng_Latn"
translator = ctranslate2.Translator(
    os.environ["CT2_MODEL_PATH"], device="cuda", compute_type=compute_type,
    inter_threads=1, intra_threads=1,
)
tokens = [tokenizer.convert_ids_to_tokens(
    tokenizer.encode("The government announced a new energy plan."))]
try:
    out = translator.translate_batch(tokens, target_prefix=[["spa_Latn"]], max_decoding_length=32)
except Exception as exc:  # noqa: BLE001
    sys.exit(
        "la traducción de prueba en la GPU ha fallado: "
        f"{exc}\n  (si dice 'no kernel image is available', la GPU es demasiado "
        "antigua para CTranslate2; el traductor debe quedarse en CPU)"
    )
sample = tokenizer.decode(tokenizer.convert_tokens_to_ids(out[0].hypotheses[0][1:]))
print(f"traducción de prueba: {sample}", file=sys.stderr)
print(compute_type)
PYCODE
}

status_pack() {
    if [ -x "$PY" ]; then
        ok_line "venv: $VENV ($(pyver "$PY"))"
    else
        warn_line "venv no instalado"
    fi
    [ -x "$PYROOT/bin/python3" ] && info_line "Python portátil: $PYROOT ($(pyver "$PYROOT/bin/python3"))"
    [ -f "$MODELS/embeddings/config.json" ] && ok_line "embeddings: $MODELS/embeddings" || warn_line "faltan embeddings"
    [ -f "$MODELS/nllb-ct2/model.bin" ] && ok_line "NLLB: $MODELS/nllb-ct2" || warn_line "falta NLLB"
    if [ -x "$PY" ] && "$PY" -c 'import spacy; spacy.load("es_core_news_lg")' >/dev/null 2>&1; then
        ok_line "spaCy es_core_news_lg"
    else
        warn_line "spaCy es_core_news_lg no disponible"
    fi
    if [ -n "$(nvidia_lib_path)" ]; then
        info_line "librerías CUDA (pip): $(nvidia_lib_path | tr ':' ' ')"
    fi
}

ok_line() { printf '  [ok]    %s\n' "$*"; }
warn_line() { printf '  [aviso] %s\n' "$*"; }
info_line() { printf '  [info]  %s\n' "$*"; }

case "${1:-status}" in
    install) install_pack ;;
    nvidia-check) nvidia_check ;;
    status) status_pack ;;
    *)
        printf 'Uso: ai-setup.sh install|status\n' >&2
        exit 2
        ;;
esac
