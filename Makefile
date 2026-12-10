# More News — Agregador multilingüe de noticias RSS
# Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
# SPDX-License-Identifier: MIT

# More News Workers Makefile

.PHONY: all build clean deps ingestor scraper discovery topics related server test parity headers headers-check sanitize entities-scan entities-scan-apply alerts-prune alerts-prune-apply dedupe-noticias event-clustering tts-models tts-test-db tts-test tts-test-local seed-feeds check-schema windows

# Binary output directory
BIN_DIR := bin

# Main binaries
SERVER := $(BIN_DIR)/server
INGESTOR := $(BIN_DIR)/rss-ingestor
SCRAPER := $(BIN_DIR)/scraper
DISCOVERY := $(BIN_DIR)/discovery
TOPICS := $(BIN_DIR)/topics
RELATED := $(BIN_DIR)/related
EVENT_CLUSTERING := $(BIN_DIR)/event_clustering

all: deps build

deps:
	cd backend && go mod download
	cd backend && go mod tidy

# Build all workers
build: ingestor scraper discovery topics related event-clustering server

# Ingestor
ingestor:
	cd rss-ingestor-go && go build -o ../$(INGESTOR) .

# Server
server:
	cd backend && go build -o $(SERVER) ./cmd/server

# Workers
scraper:
	cd backend && go build -o $(SCRAPER) ./cmd/scraper

discovery:
	cd backend && go build -o $(DISCOVERY) ./cmd/discovery

topics:
	cd backend && go build -o $(TOPICS) ./cmd/topics

related:
	cd backend && go build -o $(RELATED) ./cmd/related

event-clustering:
	cd backend && go build -o $(EVENT_CLUSTERING) ./cmd/event_clustering

# Clean
clean:
	rm -rf $(BIN_DIR)
	cd backend && go clean

# Tests Go (los dos módulos)
test:
	cd backend && go test ./...
	cd rss-ingestor-go && go test ./...

# Tests del frontend. Requiere Node instalado en el host
# (npm install en frontend/ la primera vez).
test-frontend:
	cd frontend && npx vitest run

# Instala las dependencias del frontend en el host.
frontend-deps:
	cd frontend && npm install

# textclean está duplicado a propósito: el ingestor es un módulo Go separado.
# Este target garantiza que no haya deriva.
parity:
	diff -r backend/internal/textclean rss-ingestor-go/textclean
	@echo "textclean: ambas copias idénticas"

# Autoría: cabecera de Dinámicas Electrónicas en todos los ficheros
headers:
	python3 scripts/authorship_headers.py apply

headers-check:
	python3 scripts/authorship_headers.py check

# Backfill de limpieza (HTML y ruido) sobre las noticias ya existentes.
# Necesita Go y acceso directo a PostgreSQL (DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASS).
#   dry-run no escribe nada; `sanitize` aplica + re-traduce lo que cambió;
#   `sanitize-restore` deshace desde noticias.*_raw.
sanitize:
	cd backend && go run ./cmd/sanitize -apply -requeue

sanitize-restore:
	cd backend && go run ./cmd/sanitize -restore -apply -requeue

sanitize-dry-run:
	cd backend && go run ./cmd/sanitize

# Falsos positivos del NER (entidades/temas de TODOS los países y tipos).
# Dry-run informa; -apply siembra entity_blocklist, que filtran la API y que
# ner_worker ya no vuelve a insertar.
entities-scan:
	cd backend && go run ./cmd/entityscan

entities-scan-apply:
	cd backend && go run ./cmd/entityscan -apply

# Podado de alertas heredadas: marca como `descartada` las que no cumplen los
# umbrales racionalizados (spec 04), la blocklist o las reglas FP fuertes.
alerts-prune:
	cd backend && go run ./cmd/entityscan -alertas

alerts-prune-apply:
	cd backend && go run ./cmd/entityscan -alertas -apply

# Elimina noticias duplicadas (mismo articulo con variantes de URL) y
# regenera los contadores por fuente. Es idempotente: se puede repetir.
dedupe-noticias:
	@set -a; [ -f .env ] && . ./.env; [ -r /etc/more-news/more-news.env ] && . /etc/more-news/more-news.env; set +a; \
	psql "$${DATABASE_URL:-postgres://$${DB_USER:-morenews}:$${DB_PASS:-morenews}@$${DB_HOST:-127.0.0.1}:$${DB_PORT:-5432}/$${DB_NAME:-morenews}?sslmode=disable}" \
		-v ON_ERROR_STOP=1 < database/maintenance/dedupe-noticias.sql

# Importa feeds.csv en la tabla feeds (idempotente).
seed-feeds:
	./scripts/seed-feeds.sh

# Comprueba que la base viva coincide con database/schema.sql.
# El esquema es un unico archivo; no hay migraciones incrementales.
check-schema:
	@set -a; [ -f .env ] && . ./.env; [ -r /etc/more-news/more-news.env ] && . /etc/more-news/more-news.env; set +a; \
	DB_HOST=$${DB_HOST:-127.0.0.1} DB_PORT=$${DB_PORT:-5432} \
	DB_PASS=$${DB_PASS:-$${POSTGRES_PASSWORD:-morenews}} \
	python3 scripts/check-schema-drift.py

# Run workers locally (requires DB and services)
run-scraper:
	DB_HOST=localhost DB_PORT=5432 DB_NAME=morenews DB_USER=morenews DB_PASS=morenews $(SCRAPER)

run-discovery:
	DB_HOST=localhost DB_PORT=5432 DB_NAME=morenews DB_USER=morenews DB_PASS=morenews $(DISCOVERY)

run-topics:
	DB_HOST=localhost DB_PORT=5432 DB_NAME=morenews DB_USER=morenews DB_PASS=morenews $(TOPICS)

run-related:
	DB_HOST=localhost DB_PORT=5432 DB_NAME=morenews DB_USER=morenews DB_PASS=morenews RELATED_SLEEP=10 $(RELATED)

run-event-clustering:
	DB_HOST=localhost DB_PORT=5432 DB_NAME=morenews DB_USER=morenews DB_PASS=morenews CLUSTERING_SLEEP=900 CLUSTERING_BATCH=500 $(EVENT_CLUSTERING)

# ---------------------------------------------------------------------------
# Subsistema de sintesis de voz (TTS)
# ---------------------------------------------------------------------------
# Intérprete para las pruebas de Python. Debe tener las dependencias de
# workers/requirements-tts.txt (numpy, soundfile, flask, psycopg2-binary,
# redis, pytest). Por defecto, el del entorno actual.
PYTHON ?= python3

# Prepara los pesos (Chatterbox V3 + OpenVoice V2 + voz espanola de MeloTTS)
# en los volumenes ./models/chatterbox y ./models/openvoice. No se ejecuta al
# arrancar el servicio.
tts-models:
	./scripts/prepare_tts_models.sh

# Base de datos de pruebas del subsistema TTS (morenews_tts_test).
tts-test-db:
	./scripts/setup_tts_test_db.sh

# Pruebas del subsistema TTS. Las unitarias no necesitan modelo ni pesos.
# Las de integracion necesitan TEST_DATABASE_URL (ver `make tts-test-db`).
#
# Requiere un entorno con workers/requirements-tts.txt instalado:
#   python3 -m venv .venv-tts && . .venv-tts/bin/activate
#   pip install -r workers/requirements-tts.txt
tts-test: tts-test-local

tts-test-local:
	$(PYTHON) -m pytest workers/tests -v

# ---------------------------------------------------------------------------
# Esquema monolítico
# ---------------------------------------------------------------------------
# database/schema.sql es la única fuente de verdad y se aplica solo sobre una
# base vacía. No hay migraciones incrementales ni app.schema_migrations.
# Para desarrollo, recrea el volumen de PostgreSQL y vuelve a desplegar.

# ---------------------------------------------------------------------------
# Edicion Windows nativa (ver windows/README.md)
# ---------------------------------------------------------------------------
# Compila los binarios de Windows con la SPA embebida en bin/windows. No
# necesita MSVC ni Inno Setup: esos solo hacen falta para windows\build.ps1
# (instalador, PostgreSQL y pgvector). Requiere frontend/dist ya compilado.
windows:
	@test -f frontend/dist/index.html || (echo "Falta frontend/dist: cd frontend && npm run build" >&2; exit 1)
	rm -rf backend/internal/webui/dist
	cp -r frontend/dist backend/internal/webui/dist
	mkdir -p $(BIN_DIR)/windows
	cd backend && for cmd in server scraper discovery topics related event_clustering wiki_worker sanitize entityscan; do \
		GOOS=windows GOARCH=amd64 go build -tags webui -trimpath -ldflags "-s -w" \
			-o ../$(BIN_DIR)/windows/$$cmd.exe ./cmd/$$cmd || exit 1; \
	done
	cd rss-ingestor-go && GOOS=windows GOARCH=amd64 go build -trimpath -ldflags "-s -w" \
		-o ../$(BIN_DIR)/windows/rss-ingestor.exe .
	@echo "binarios en $(BIN_DIR)/windows (sin instalador: usa windows\\build.ps1)"

