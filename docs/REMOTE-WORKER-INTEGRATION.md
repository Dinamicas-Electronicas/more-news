# Integración de workers remotos

Los workers remotos son procesos Python independientes que se conectan al
backend por WebSocket y compiten por trabajos de traducción con los workers
locales (`FOR UPDATE SKIP LOCKED`).

## Arquitectura

```
┌────────────────────┐        WebSocket         ┌────────────────────┐
│ Remote worker 1    │ ───────────────────────► │ Backend More News       │
│ (host externo)     │  ws://host:8080/ws/worker│ (systemd / WinSW)  │
└────────────────────┘                          └────────────────────┘
┌────────────────────┐                                  ▲
│ Remote worker N    │ ─────────────────────────────────┘
└────────────────────┘
```

El backend no necesita nada especial: expone `/ws/worker` en el puerto del API
(por defecto `127.0.0.1:8080`; para workers externos hay que escuchar en una
interfaz accesible o poner un proxy delante).

## 1. Crear la API key

Desde **Admin → System → Remote workers** o con SQL:

```bash
psql "$DATABASE_URL" -c "
INSERT INTO remote_workers (name, api_key, capabilities)
VALUES ('mi-worker', md5(random()::text), 'cpu')
RETURNING id, name, api_key;
"
```

## 2. Preparar el host del worker

Requisitos:

- Python 3.11+
- CPU con AVX2 (o GPU NVIDIA con CUDA/cuDNN)
- ~4 GB de RAM por worker
- ~5 GB de disco para el modelo NLLB

```bash
cd remote-worker
cp .env.example .env
# edita WORKER_SERVER y WORKER_API_KEY_1
chmod +x start.sh
./start.sh
```

El script crea `.venv`, instala dependencias, descarga el modelo en el primer
arranque y lanza un proceso por clave.

## 3. Verificar

En el host del worker:

```bash
tail -f worker-*.log
ps -ef | grep worker.py
```

En el backend:

```bash
psql "$DATABASE_URL" -c "SELECT name, status, last_seen FROM remote_workers;"
```

## 4. Escalar

- Añade `WORKER_API_KEY_N` en `.env` y sube `WORKER_COUNT`.
- Cada worker es un proceso independiente; se puede parar con
  `kill $(cat worker-N.pid)`.
- Para producción se puede envolver `start.sh` en una unidad systemd propia.

## 5. GPU

```bash
CT2_DEVICE=cuda
CT2_COMPUTE_TYPE=float16
```

Requiere drivers NVIDIA, CUDA y cuDNN compatibles con CTranslate2.

## Problemas frecuentes

| Síntoma | Qué revisar |
|---|---|
| `Connection refused` | `WORKER_SERVER`, firewall y que el backend escuche en una interfaz accesible |
| `Invalid API key` | La clave exacta de `remote_workers` |
| OOM | Bajar `MAX_SEQ_PER_CALL` o `WORKER_COUNT` |
| Modelo no encontrado | `CT2_MODEL_PATH` y permisos de `models/` |
