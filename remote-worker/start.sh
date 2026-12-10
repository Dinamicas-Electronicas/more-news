#!/usr/bin/env bash
# More News — Agregador multilingüe de noticias RSS
# Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
# SPDX-License-Identifier: MIT

# Arranca los workers remotos de traducción como procesos independientes.
set -euo pipefail
cd "$(dirname "$0")"

if [ ! -d .venv ]; then
    python3 -m venv .venv
fi
# shellcheck disable=SC1091
. .venv/bin/activate
python -m pip install --upgrade pip
python -m pip install torch==2.1.0 --index-url https://download.pytorch.org/whl/cpu
python -m pip install -r requirements.txt

if [ ! -f .env ]; then
    cp .env.example .env
    echo "Edita .env y vuelve a ejecutar ./start.sh"
    exit 1
fi
set -a
# shellcheck disable=SC1091
. ./.env
set +a

COUNT="${WORKER_COUNT:-1}"
for i in $(seq 1 "$COUNT"); do
    var="WORKER_API_KEY_$i"
    key="${!var:-}"
    if [ -z "$key" ]; then
        echo "Falta $var en .env"
        exit 1
    fi
    WORKER_NAME="${WORKER_NAME_PREFIX:-remote-worker}-$i" \
    WORKER_API_KEY="$key" \
    WORKER_SERVER="$WORKER_SERVER" \
        nohup python worker.py >> "worker-$i.log" 2>&1 &
    echo $! > "worker-$i.pid"
    echo "worker-$i iniciado (pid $(cat "worker-$i.pid"))"
done

echo "Logs: tail -f worker-*.log"
echo "Parar: kill \$(cat worker-*.pid)"
