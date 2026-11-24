# Plataforma comercial y orquestación SQL (SDD 12)

**Estado**: F1 entregada · F2 parcial (traducciones, related, coocurrencias) ·
F3–F6 no iniciadas.

Este documento acota la infraestructura que introducen las migraciones
`init-db/72-*` a `init-db/77-*` y el paquete `backend/internal/sqljobs`. Es la
referencia que citan esas migraciones; si el código y este texto discrepan,
manda el SQL.

## 1. Decisión: el trabajo se define en SQL y se programa desde Go

`pg_cron` no viene en la imagen `pgvector/pgvector:pg16` (el `cron.schedule` de
la migración 50 está comentado). En lugar de añadir una extensión, cada trabajo
periódico se implementa como **función SQL idempotente** y el backend la invoca
desde `internal/sqljobs`.

Consecuencias:

- el trabajo se define una sola vez, en SQL, y lo pueden ejecutar el backend de
  Docker o el `server.exe` de Windows sin duplicar lógica;
- el encendido es operativo (feature flag) y no requiere desplegar código;
- varias réplicas del backend no lo ejecutan a la vez (`pg_try_advisory_lock`
  de sesión, clave = FNV-1a del SQL del trabajo);
- en la edición Windows permite retirar procesos que serían servicios extra.

## 2. Esquemas y objetos

| Objeto | Migración | Uso |
|---|---|---|
| `app.feature_flags` | 72 | interruptores por trabajo, **todos OFF al crear** |
| `orchestration.jobs` | 72 | cola transaccional at-least-once con lease, backoff y DLQ lógica |
| `orchestration.enqueue_job/claim_jobs/heartbeat_job/complete_job/fail_job/cancel_job/reap_expired_jobs` | 72 | API de la cola |
| `monitoring.jobs_overview` | 72 | vista operativa (`job_type`, `status`, `jobs`, leases) |
| `app.schema_migrations` + `app.record_migration` | 73 | registro de migraciones aplicadas, con checksum |
| `analytics.refresh_entity_cooccurrences()` | 74 | recalculo de coocurrencias de entidades |
| `analytics.refresh_related_noticias()` | 75, sustituida en 76 | top-k de noticias relacionadas con estado incremental |
| `analytics.enqueue_translation_batch()` / `requeue_incomplete_translations()` | 77 | planificación de traducciones equivalente a `workers/translation_scheduler.py` |

`orchestration.jobs` es aditiva: ningún worker la consume todavía. Se usa para
migrar en F2/F3 los trabajos que hoy son procesos propios.

## 3. Contrato de los trabajos (`internal/sqljobs`)

- El catálogo es `DefaultJobs()`; añadir un trabajo **no** lo activa.
- Cada trabajo declara `Flag`, `SQL` (una sentencia, idempotente), `Args`,
  `Description` e `Interval` (0 = intervalo global).
- `SQL_JOBS_ENABLED=true` arranca el planificador; `SQL_JOBS_INTERVAL_MIN`
  (60) es el intervalo por defecto y `SQL_JOBS_TIMEOUT_MIN` (30) el límite por
  ejecución; `SQL_JOBS_INITIAL_DELAY_SEC` (120) retrasa el primer tick.
- Una base sin la tabla de flags se trata como "todo apagado", no como error.
- Si `TARGET_LANGS` está vacío se envía `NULL` (no `{}`), para que las
  funciones de traducción usen `idiomas_disponibles`; un array vacío haría que
  el scheduler dejase de encolar en silencio.

Trabajos actuales: ruta rápida de traducciones (30 s), catch-up por
`updated_at` (6 h), requeue de traducciones `done` incompletas (5 min),
coocurrencias y related (intervalo global).

## 4. Estado por fase

| Fase | Alcance | Estado |
|---|---|---|
| F1 | esquemas `app`/`orchestration`/`monitoring`, cola con lease, registro de migraciones | entregada |
| F2 | traducciones, related y coocurrencias como trabajos SQL | parcial: las tres funciones y el adaptador Go existen; el instalador Windows las activa y la edición Docker sigue usando los workers salvo que se enciendan las flags |
| F3 | `sql_topics`, `sql_alert_scan` | solo la flag; no hay función ni trabajo |
| F5 | `billing_enabled` (planes, cuotas, Stripe) | solo la flag |
| F6 | `watchlists_enabled` | solo la flag |

`reap_expired_jobs()` está implementada pero **no programada**: sin
consumidores de `orchestration.jobs` no hay leases que recuperar. Cuando F3
empiece a encolar, hay que añadir el trabajo del reaper.

## 5. Criterios de aceptación

- Con todas las flags en OFF, el backend no ejecuta nada y el comportamiento es
  idéntico al de antes de F1.
- Activar `sql_related` con el worker `related` corriendo no debe duplicar
  resultados: ambos escriben en `related_noticias` de forma idempotente, pero
  no deben estar activos a la vez sobre los mismos datos.
- `sql_translation_scheduler` solo se activa si el modelo NLLB está presente;
  el instalador Windows lo comprueba antes de encender la flag.
- Aplicar `init-db/` sobre una base existente nunca debe ejecutarse a ciegas:
  `migrate.ps1` (Windows) y `scripts/migrations.sh` (Docker) rechazan una
  migración ya aplicada con otro checksum.
