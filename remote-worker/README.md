# Remote Workers — guía de despliegue nativo

Los workers remotos son procesos Python independientes que se conectan al
backend por WebSocket (`/ws/worker`) y compiten por trabajos de traducción con
los workers locales usando `FOR UPDATE SKIP LOCKED`.

## Requisitos

- Python 3.11+
- CPU con AVX2
- ~4 GB de RAM por worker
- ~5 GB de disco para el modelo NLLB (se descarga en el primer arranque)
- Acceso de red al backend (puerto del API, normalmente 8080)

## 1. Crear la API key

En el servidor principal, con `psql`:

```bash
psql "$DATABASE_URL" -c "
INSERT INTO remote_workers (name, api_key, capabilities)
VALUES ('mi-worker', md5(random()::text), 'cpu')
RETURNING id, name, api_key;
"
```

También puedes generarla desde **Admin → System → Remote workers**.

## 2. Configurar

```bash
cd remote-worker
cp .env.example .env
# edita WORKER_SERVER y WORKER_API_KEY_1...
```

## 3. Arrancar

```bash
chmod +x start.sh
./start.sh
```

El script crea `.venv`, instala las dependencias, descarga el modelo y arranca
un proceso por cada `WORKER_API_KEY_N`.

## Verificación

```bash
tail -f worker-*.log
ps -ef | grep worker.py
```

En el backend:

```bash
psql "$DATABASE_URL" -c "SELECT * FROM remote_workers;"
```

## Parar

```bash
kill $(cat worker-*.pid)
```

## Variables

| Variable | Default | Descripción |
|---|---|---|
| `WORKER_SERVER` | `ws://localhost:8080/ws/worker` | URL WebSocket del backend |
| `WORKER_COUNT` | `1` | Procesos a arrancar |
| `WORKER_API_KEY_N` | — | API key del worker N |
| `CT2_DEVICE` | `cpu` | `cpu` o `cuda` |
| `CT2_COMPUTE_TYPE` | `int8` | `int8` en CPU, `float16` en GPU |
| `CT2_MODEL_PATH` | `models/nllb-ct2` | Modelo CTranslate2 local |
| `MAX_SEQ_PER_CALL` | `8` | Secuencias por llamada (KV cache) |

## Arquitectura

```
Remote Worker 1 ─┐
Remote Worker 2 ─┼── WebSocket ──► Backend More News (procesos systemd/SCM)
Remote Worker N ─┘
```

## Problemas frecuentes

- **Connection refused**: comprueba `WORKER_SERVER` y el firewall del puerto.
- **Invalid API key**: copia la clave exacta de `remote_workers`.
- **Sin memoria**: baja `MAX_SEQ_PER_CALL` o reduce `WORKER_COUNT`.
