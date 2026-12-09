# Remote Worker — ejecución por CPU

Guía para ejecutar el worker remoto en CPU.

## Cuándo usar CPU

| Escenario | Recomendación |
|---|---|
| Sin GPU NVIDIA | CPU |
| Pruebas/desarrollo | CPU |
| Raspberry Pi o ARM | CPU |
| Producción de alto volumen | GPU (mucho más rápida) |

## Requisitos

- CPU con AVX2 (Intel/AMD desde ~2013)
- 4 GB de RAM mínimo (8 GB recomendado)
- 5 GB de disco para el modelo
- Python 3.11+

## Instalación

```bash
cd remote-worker
cp .env.example .env
```

`.env` para CPU:

```bash
WORKER_SERVER=ws://tu-servidor:8080/ws/worker
WORKER_API_KEY_1=tu-api-key
WORKER_COUNT=1
CT2_DEVICE=cpu
CT2_COMPUTE_TYPE=int8
CT2_MODEL_PATH=models/nllb-ct2
UNIVERSAL_MODEL=facebook/nllb-200-distilled-600M
```

Arranque:

```bash
chmod +x start.sh
./start.sh
```

## Verificación

```bash
tail -f worker-1.log
```

Debe aparecer algo como:

```
Connected to server
Loading CTranslate2 model from models/nllb-ct2 on cpu
CTranslate2 model loaded successfully
```

## Parar

```bash
kill $(cat worker-*.pid)
```

## Rendimiento orientativo

| Modelo | Traducciones/min | RAM |
|---|---|---|
| `nllb-200-distilled-600M` | ~3-5 | ~2 GB |
| `nllb-200-1.3B` | ~1-2 | ~4 GB |
