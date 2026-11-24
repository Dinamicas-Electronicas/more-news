-- RSS2 — Agregador multilingüe de noticias RSS
-- Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
-- SPDX-License-Identifier: MIT
--
-- F1 de la SDD `specs/12-commercial-platform/`: esquemas fundacionales y cola
-- transaccional genérica.
--
-- Idempotente a propósito: este mismo fichero se aplica (a) en una base nueva
-- desde init-db/ y (b) en una base existente con `make migrate-sql
-- FILE=init-db/72-orchestration-jobs.sql`. No se duplica la DDL en migrations/.
--
-- La cola no sustituye todavía a ningún worker: es infraestructura aditiva y
-- las feature flags nacen en OFF. La migración de cada worker es F2 y se hace
-- uno a uno, con comparación de resultados.

BEGIN;

-- ---------------------------------------------------------------------------
-- app: flags de despliegue
-- ---------------------------------------------------------------------------
CREATE SCHEMA IF NOT EXISTS app;

CREATE TABLE IF NOT EXISTS app.feature_flags (
    key         text PRIMARY KEY,
    enabled     boolean NOT NULL DEFAULT false,
    description text NOT NULL DEFAULT '',
    updated_at  timestamptz NOT NULL DEFAULT now()
);

-- Todas nacen apagadas: activar una flag es un cambio operativo explícito.
INSERT INTO app.feature_flags (key, enabled, description) VALUES
    ('sql_translation_scheduler', false, 'Scheduler de traducciones calculado en SQL (sustituye workers/translation_scheduler.py)'),
    ('sql_related',               false, 'Cálculo de related_noticias en SQL (sustituye backend/cmd/related)'),
    ('sql_cooccurrences',         false, 'Recálculo de entity_cooccurrences en SQL (sustituye backend/cmd/cooccurrences)'),
    ('sql_topics',                false, 'Clasificación de topics en SQL (sustituye backend/cmd/topics)'),
    ('sql_alert_scan',            false, 'Scoring de alertas en SQL (sustituye la CTE embebida en Go)'),
    ('billing_enabled',           false, 'Planes, cuotas y Stripe (F5)'),
    ('watchlists_enabled',        false, 'Vigilancia personalizada (F6)')
ON CONFLICT (key) DO NOTHING;

-- ---------------------------------------------------------------------------
-- orchestration: cola de trabajos con lease
-- ---------------------------------------------------------------------------
CREATE SCHEMA IF NOT EXISTS orchestration;

CREATE TABLE IF NOT EXISTS orchestration.jobs (
    id              bigserial PRIMARY KEY,
    job_type        text NOT NULL,
    idempotency_key text NOT NULL,
    payload         jsonb NOT NULL DEFAULT '{}'::jsonb,
    status          text NOT NULL DEFAULT 'pending'
                    CHECK (status IN ('pending','running','retry','done','dead','cancelled')),
    priority        integer NOT NULL DEFAULT 0,
    attempts        integer NOT NULL DEFAULT 0,
    max_attempts    integer NOT NULL DEFAULT 4 CHECK (max_attempts >= 1),
    run_after       timestamptz NOT NULL DEFAULT now(),
    lease_until     timestamptz,
    lease_token     uuid,
    locked_by       text,
    result          jsonb,
    last_error_code text,
    last_error      jsonb,
    created_at      timestamptz NOT NULL DEFAULT now(),
    updated_at      timestamptz NOT NULL DEFAULT now(),
    finished_at     timestamptz,
    UNIQUE (job_type, idempotency_key),
    -- Un trabajo 'running' siempre tiene lease; el resto no.
    CONSTRAINT jobs_lease_consistency CHECK (
        (status = 'running' AND lease_token IS NOT NULL AND lease_until IS NOT NULL)
        OR (status <> 'running' AND lease_token IS NULL AND lease_until IS NULL)
    )
);

-- Cola lista para consumir: el índice parcial evita escanear 'done'/'dead'.
CREATE INDEX IF NOT EXISTS jobs_ready_idx
    ON orchestration.jobs (job_type, priority DESC, run_after, id)
    WHERE status IN ('pending', 'retry');

-- Reaper: solo mira leases vivos.
CREATE INDEX IF NOT EXISTS jobs_expired_lease_idx
    ON orchestration.jobs (lease_until, id)
    WHERE status = 'running';

CREATE INDEX IF NOT EXISTS jobs_type_status_idx
    ON orchestration.jobs (job_type, status);

CREATE OR REPLACE FUNCTION orchestration.touch_updated_at()
RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    NEW.updated_at := now();
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS jobs_touch_updated_at ON orchestration.jobs;
CREATE TRIGGER jobs_touch_updated_at
    BEFORE UPDATE ON orchestration.jobs
    FOR EACH ROW EXECUTE FUNCTION orchestration.touch_updated_at();

-- ---------------------------------------------------------------------------
-- API de la cola
-- ---------------------------------------------------------------------------

-- Encola un trabajo. Idempotente por (job_type, idempotency_key): repetir la
-- llamada devuelve el id existente y no resucita un trabajo terminado.
CREATE OR REPLACE FUNCTION orchestration.enqueue_job(
    p_job_type        text,
    p_idempotency_key text,
    p_payload         jsonb DEFAULT '{}'::jsonb,
    p_priority        integer DEFAULT 0,
    p_run_after       timestamptz DEFAULT now(),
    p_max_attempts    integer DEFAULT 4
) RETURNS bigint
LANGUAGE plpgsql AS $$
DECLARE
    v_id bigint;
BEGIN
    INSERT INTO orchestration.jobs
        (job_type, idempotency_key, payload, priority, run_after, max_attempts)
    VALUES
        (p_job_type, p_idempotency_key, COALESCE(p_payload, '{}'::jsonb),
         p_priority, COALESCE(p_run_after, now()), GREATEST(COALESCE(p_max_attempts, 4), 1))
    ON CONFLICT (job_type, idempotency_key) DO NOTHING
    RETURNING id INTO v_id;

    IF v_id IS NULL THEN
        SELECT id INTO v_id
        FROM orchestration.jobs
        WHERE job_type = p_job_type AND idempotency_key = p_idempotency_key;
    END IF;

    RETURN v_id;
END;
$$;

-- Reclama hasta p_limit trabajos del tipo dado. Dos consumidores concurrentes
-- nunca reciben la misma fila (FOR UPDATE SKIP LOCKED).
CREATE OR REPLACE FUNCTION orchestration.claim_jobs(
    p_job_type      text,
    p_limit         integer DEFAULT 1,
    p_lease_seconds integer DEFAULT 300,
    p_worker        text DEFAULT NULL
) RETURNS TABLE (
    id           bigint,
    job_type     text,
    payload      jsonb,
    lease_token  uuid,
    attempts     integer,
    max_attempts integer
)
LANGUAGE plpgsql AS $$
BEGIN
    RETURN QUERY
    WITH picked AS (
        SELECT j.id
        FROM orchestration.jobs AS j
        WHERE j.job_type = p_job_type
          AND j.status IN ('pending', 'retry')
          AND j.run_after <= now()
          AND j.attempts < j.max_attempts
        ORDER BY j.priority DESC, j.run_after ASC, j.id ASC
        LIMIT GREATEST(COALESCE(p_limit, 1), 0)
        FOR UPDATE SKIP LOCKED
    )
    UPDATE orchestration.jobs AS j
    SET status      = 'running',
        attempts    = j.attempts + 1,
        lease_token = gen_random_uuid(),
        lease_until = now() + make_interval(secs => GREATEST(COALESCE(p_lease_seconds, 300), 1)),
        locked_by   = COALESCE(p_worker, 'unknown')
    FROM picked
    WHERE j.id = picked.id
    RETURNING j.id, j.job_type, j.payload, j.lease_token, j.attempts, j.max_attempts;
END;
$$;

-- Extiende el lease. Solo el dueño actual (lease_token) puede hacerlo.
CREATE OR REPLACE FUNCTION orchestration.heartbeat_job(
    p_id            bigint,
    p_token         uuid,
    p_lease_seconds integer DEFAULT 300
) RETURNS boolean
LANGUAGE plpgsql AS $$
DECLARE
    v_rows integer;
BEGIN
    UPDATE orchestration.jobs
    SET lease_until = now() + make_interval(secs => GREATEST(COALESCE(p_lease_seconds, 300), 1))
    WHERE id = p_id
      AND lease_token = p_token
      AND status = 'running';

    GET DIAGNOSTICS v_rows = ROW_COUNT;
    RETURN v_rows = 1;
END;
$$;

-- Cierra con éxito. Devuelve false si el lease ya no es del llamante (trabajo
-- recuperado por el reaper u otro worker): el consumidor debe tratarlo como
-- "no confirmado", no como éxito.
CREATE OR REPLACE FUNCTION orchestration.complete_job(
    p_id     bigint,
    p_token  uuid,
    p_result jsonb DEFAULT NULL
) RETURNS boolean
LANGUAGE plpgsql AS $$
DECLARE
    v_rows integer;
BEGIN
    UPDATE orchestration.jobs
    SET status      = 'done',
        result      = p_result,
        lease_token = NULL,
        lease_until = NULL,
        finished_at = now()
    WHERE id = p_id
      AND lease_token = p_token
      AND status = 'running';

    GET DIAGNOSTICS v_rows = ROW_COUNT;
    RETURN v_rows = 1;
END;
$$;

-- Cierra con error. Reintenta con backoff exponencial + jitter si el error es
-- reintentable y quedan intentos; si no, lo marca 'dead' (DLQ lógica).
CREATE OR REPLACE FUNCTION orchestration.fail_job(
    p_id         bigint,
    p_token      uuid,
    p_error_code text,
    p_retryable  boolean DEFAULT true,
    p_error      jsonb DEFAULT NULL
) RETURNS text
LANGUAGE plpgsql AS $$
DECLARE
    v_job      orchestration.jobs%ROWTYPE;
    v_backoff  integer;
BEGIN
    SELECT * INTO v_job
    FROM orchestration.jobs
    WHERE id = p_id
    FOR UPDATE;

    IF NOT FOUND OR v_job.status <> 'running' OR v_job.lease_token IS DISTINCT FROM p_token THEN
        RETURN 'stale';
    END IF;

    IF NOT COALESCE(p_retryable, true) OR v_job.attempts >= v_job.max_attempts THEN
        UPDATE orchestration.jobs
        SET status          = 'dead',
            last_error_code = p_error_code,
            last_error      = p_error,
            lease_token     = NULL,
            lease_until     = NULL,
            finished_at     = now()
        WHERE id = p_id;
        RETURN 'dead';
    END IF;

    -- 5s, 10s, 20s, 40s… con techo de 5 min y hasta 5s de jitter.
    -- El exponente se limita a 6 para que el cast a integer no desborde.
    v_backoff := LEAST(300, 5 * (2 ^ LEAST(GREATEST(v_job.attempts - 1, 0), 6))::integer);

    UPDATE orchestration.jobs
    SET status          = 'retry',
        last_error_code = p_error_code,
        last_error      = p_error,
        run_after       = now() + make_interval(secs => v_backoff) + (random() * 5) * interval '1 second',
        lease_token     = NULL,
        lease_until     = NULL
    WHERE id = p_id;

    RETURN 'retry';
END;
$$;

CREATE OR REPLACE FUNCTION orchestration.cancel_job(p_id bigint)
RETURNS boolean
LANGUAGE plpgsql AS $$
DECLARE
    v_rows integer;
BEGIN
    UPDATE orchestration.jobs
    SET status      = 'cancelled',
        lease_token = NULL,
        lease_until = NULL,
        finished_at = now()
    WHERE id = p_id
      AND status IN ('pending', 'retry');

    GET DIAGNOSTICS v_rows = ROW_COUNT;
    RETURN v_rows = 1;
END;
$$;

-- Reaper: recupera leases vencidos. Los agotados van a 'dead'; el resto a
-- 'retry' con backoff. Devuelve cuántos recuperó y cuántos enterró.
CREATE OR REPLACE FUNCTION orchestration.reap_expired_jobs(
    p_limit integer DEFAULT 100
) RETURNS TABLE (recovered integer, dead integer)
LANGUAGE plpgsql AS $$
BEGIN
    RETURN QUERY
    WITH expired AS (
        SELECT j.id, j.attempts, j.max_attempts
        FROM orchestration.jobs AS j
        WHERE j.status = 'running'
          AND j.lease_until < now()
        ORDER BY j.lease_until ASC
        LIMIT GREATEST(COALESCE(p_limit, 100), 1)
        FOR UPDATE SKIP LOCKED
    ), updated AS (
        UPDATE orchestration.jobs AS j
        SET status          = CASE WHEN e.attempts >= e.max_attempts THEN 'dead' ELSE 'retry' END,
            run_after       = CASE
                                  WHEN e.attempts >= e.max_attempts THEN j.run_after
                                  ELSE now() + make_interval(
                                      secs => LEAST(300, 5 * (2 ^ LEAST(GREATEST(e.attempts - 1, 0), 6))::integer))
                                       + (random() * 5) * interval '1 second'
                              END,
            finished_at     = CASE WHEN e.attempts >= e.max_attempts THEN now() ELSE NULL END,
            last_error_code = COALESCE(j.last_error_code, 'lease_expired'),
            lease_token     = NULL,
            lease_until     = NULL,
            locked_by       = NULL
        FROM expired e
        WHERE j.id = e.id
        RETURNING j.status
    )
    SELECT
        count(*) FILTER (WHERE status = 'retry')::integer,
        count(*) FILTER (WHERE status = 'dead')::integer
    FROM updated;
END;
$$;

-- ---------------------------------------------------------------------------
-- monitoring: vista operativa de la cola
-- ---------------------------------------------------------------------------
CREATE SCHEMA IF NOT EXISTS monitoring;

CREATE OR REPLACE VIEW monitoring.jobs_overview AS
SELECT
    j.job_type,
    j.status,
    count(*)                                AS jobs,
    min(j.run_after)                        AS oldest_run_after,
    max(j.attempts)                         AS max_attempts_used,
    min(j.lease_until)                      AS next_lease_expiry,
    max(j.updated_at)                       AS last_update
FROM orchestration.jobs AS j
GROUP BY j.job_type, j.status;

COMMENT ON SCHEMA orchestration IS 'Cola transaccional y planificación (SDD 12, F1). Aditiva: no sustituye workers hasta F2.';
COMMENT ON TABLE orchestration.jobs IS 'Cola at-least-once con lease, backoff y DLQ. Confirmar solo si complete_job() afecta 1 fila.';
COMMENT ON FUNCTION orchestration.claim_jobs(text, integer, integer, text) IS 'Reclama trabajos con FOR UPDATE SKIP LOCKED. Seguro con consumidores concurrentes.';

COMMIT;
