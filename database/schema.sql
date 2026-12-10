--
-- More News - esquema monolítico (SDD 13, F1)
--
-- Generado a partir de la base con las 74 migraciones aplicadas (2026-11-24)
-- y sustituye a init-db/*.sql + app.schema_migrations.
-- Se aplica SOLO sobre una base vacía:
--   psql -v ON_ERROR_STOP=1 -f database/schema.sql
-- La semilla de países, categorías e idiomas va en database/seed/core.sql.
--

--
-- PostgreSQL database dump
--

\restrict NImdaowBrjUxhWtvsmFsILvzW5hQoPbGtRbRmDAACl2r0pQIIbNcG3MIljRQbDo

-- Dumped from database version 16.16
-- Dumped by pg_dump version 16.16

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: analytics; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA analytics;


--
-- Name: app; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA app;


--
-- Name: monitoring; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA monitoring;


--
-- Name: orchestration; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA orchestration;


--
-- Name: SCHEMA orchestration; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON SCHEMA orchestration IS 'Cola transaccional y planificación (SDD 12, F1). Aditiva: no sustituye workers hasta F2.';


--
-- Name: vector; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS vector WITH SCHEMA public;


--
-- Name: EXTENSION vector; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON EXTENSION vector IS 'vector data type and ivfflat and hnsw access methods';


--
-- Name: enqueue_translation_batch(text, interval, integer, text[]); Type: FUNCTION; Schema: analytics; Owner: -
--

CREATE FUNCTION analytics.enqueue_translation_batch(p_window_col text DEFAULT 'created_at'::text, p_window interval DEFAULT '01:00:00'::interval, p_limit integer DEFAULT 2000, p_langs text[] DEFAULT NULL::text[]) RETURNS TABLE(lang text, created integer)
    LANGUAGE plpgsql
    AS $_$
DECLARE
    v_lang    text;
    v_created integer;
BEGIN
    IF p_window_col NOT IN ('created_at', 'updated_at') THEN
        RAISE EXCEPTION 'p_window_col invalido: % (usa created_at o updated_at)', p_window_col;
    END IF;
    IF p_window IS NULL OR p_window < interval '0' THEN
        RAISE EXCEPTION 'p_window no puede ser negativa';
    END IF;
    IF p_limit IS NULL OR p_limit < 1 THEN
        RAISE EXCEPTION 'p_limit debe ser >= 1 (recibido %)', p_limit;
    END IF;

    FOR v_lang IN
        SELECT l
        FROM unnest(COALESCE(
                 p_langs,
                 (SELECT array_agg(codigo::text ORDER BY codigo)
                  FROM idiomas_disponibles WHERE activo)
             )) AS l
        WHERE l IS NOT NULL AND btrim(l) <> ''
    LOOP
        -- El LIMIT es POR IDIOMA, como en el worker Python: con varios idiomas
        -- activos un LIMIT global dejaria sin cupo a los ultimos.
        EXECUTE format($sql$
            WITH ins AS (
                INSERT INTO traducciones (noticia_id, lang_from, lang_to, status, created_at)
                SELECT n.id, n.lang, $1, 'pending', now()
                FROM noticias n
                WHERE n.%1$I >= now() - $2
                  AND n.lang IS NOT NULL
                  AND btrim(n.lang) <> ''
                  AND n.lang <> $1
                  AND lower(n.lang) NOT IN ('und', 'unknown', 'mul', 'zxx', 'mis', 'sgn')
                  AND length(btrim(n.lang)) <= 5
                  AND ((n.resumen IS NOT NULL AND n.resumen <> '')
                       OR (n.contenido IS NOT NULL AND n.contenido <> ''))
                  AND NOT EXISTS (
                      SELECT 1 FROM traducciones t
                      WHERE t.noticia_id = n.id AND t.lang_to = $1
                  )
                ORDER BY n.%1$I DESC
                LIMIT $3
                ON CONFLICT (noticia_id, lang_to) DO NOTHING
                RETURNING noticia_id
            ), tracked AS (
                INSERT INTO traducciones_target (noticia_id, lang_to, created_at)
                SELECT noticia_id, $1, now() FROM ins
                ON CONFLICT (noticia_id, lang_to) DO NOTHING
                RETURNING 1
            )
            SELECT count(*) FROM ins
        $sql$, p_window_col)
        INTO v_created
        USING v_lang, p_window, p_limit;

        lang := v_lang;
        created := COALESCE(v_created, 0);
        RETURN NEXT;
    END LOOP;
END;
$_$;


--
-- Name: FUNCTION enqueue_translation_batch(p_window_col text, p_window interval, p_limit integer, p_langs text[]); Type: COMMENT; Schema: analytics; Owner: -
--

COMMENT ON FUNCTION analytics.enqueue_translation_batch(p_window_col text, p_window interval, p_limit integer, p_langs text[]) IS 'Crea trabajos de traduccion para noticias de la ventana indicada, un INSERT por idioma activo con LIMIT por idioma (paridad con translation_scheduler.py).';


--
-- Name: refresh_entity_cooccurrences(integer, integer); Type: FUNCTION; Schema: analytics; Owner: -
--

CREATE FUNCTION analytics.refresh_entity_cooccurrences(p_days integer DEFAULT 30, p_min_count integer DEFAULT 3) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_count integer;
BEGIN
    IF p_days IS NULL OR p_days < 1 THEN
        RAISE EXCEPTION 'p_days debe ser >= 1 (recibido %)', p_days;
    END IF;
    IF p_min_count IS NULL OR p_min_count < 1 THEN
        RAISE EXCEPTION 'p_min_count debe ser >= 1 (recibido %)', p_min_count;
    END IF;

    -- DELETE (no TRUNCATE): los lectores concurrentes no ven la tabla vacia.
    DELETE FROM entity_cooccurrences;

    INSERT INTO entity_cooccurrences (tag1_id, tag2_id, co_count, last_updated)
    SELECT
        LEAST(tn1.tag_id, tn2.tag_id)  AS tag1_id,
        GREATEST(tn1.tag_id, tn2.tag_id) AS tag2_id,
        COUNT(DISTINCT tn1.noticia_id)::integer AS co_count,
        now()
    FROM tags_noticia tn1
    JOIN tags_noticia tn2
      ON tn1.noticia_id = tn2.noticia_id
     AND tn1.tag_id < tn2.tag_id
    JOIN noticias n ON tn1.noticia_id = n.id
    WHERE n.fecha >= now() - make_interval(days => p_days)
    GROUP BY LEAST(tn1.tag_id, tn2.tag_id), GREATEST(tn1.tag_id, tn2.tag_id)
    HAVING COUNT(DISTINCT tn1.noticia_id) >= p_min_count;

    GET DIAGNOSTICS v_count = ROW_COUNT;
    RETURN v_count;
END;
$$;


--
-- Name: FUNCTION refresh_entity_cooccurrences(p_days integer, p_min_count integer); Type: COMMENT; Schema: analytics; Owner: -
--

COMMENT ON FUNCTION analytics.refresh_entity_cooccurrences(p_days integer, p_min_count integer) IS 'Recalcula entity_cooccurrences (ultimos N dias). DELETE+INSERT atomico: no deja la tabla vacia ni bloquea lectores.';


--
-- Name: refresh_related_noticias(text, integer, integer, double precision, interval); Type: FUNCTION; Schema: analytics; Owner: -
--

CREATE FUNCTION analytics.refresh_related_noticias(p_model text DEFAULT 'sentence-transformers/paraphrase-multilingual-MiniLM-L12-v2'::text, p_limit integer DEFAULT 200, p_topk integer DEFAULT 10, p_min_score double precision DEFAULT 0.0, p_empty_cooldown interval DEFAULT '7 days'::interval) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_count integer;
BEGIN
    IF p_limit IS NULL OR p_limit < 1 THEN
        RAISE EXCEPTION 'p_limit debe ser >= 1 (recibido %)', p_limit;
    END IF;
    IF p_topk IS NULL OR p_topk < 1 THEN
        RAISE EXCEPTION 'p_topk debe ser >= 1 (recibido %)', p_topk;
    END IF;
    IF p_empty_cooldown IS NULL OR p_empty_cooldown < interval '0' THEN
        RAISE EXCEPTION 'p_empty_cooldown no puede ser negativo';
    END IF;

    WITH pending AS (
        SELECT t.id AS traduccion_id, e.embedding_vector
        FROM traducciones t
        JOIN traduccion_embeddings e
          ON e.traduccion_id = t.id
         AND e.model = p_model
        LEFT JOIN related_noticias r ON r.traduccion_id = t.id
        WHERE t.lang_to = 'es'
          AND t.status = 'done'
          AND e.embedding_vector IS NOT NULL
          -- Recien intentadas y sin resultados: no repetir hasta el cooldown.
          AND NOT EXISTS (
              SELECT 1
              FROM analytics.related_state s
              WHERE s.traduccion_id = t.id
                AND s.model = p_model
                AND s.last_pairs = 0
                AND s.last_attempt_at > now() - p_empty_cooldown
          )
        GROUP BY t.id, e.embedding_vector
        HAVING COUNT(r.related_traduccion_id) = 0
        ORDER BY t.id DESC
        LIMIT p_limit
    ), pairs AS (
        SELECT p.traduccion_id, rel.traduccion_id AS related_id, rel.score
        FROM pending p
        CROSS JOIN LATERAL find_related_translations(
            p.embedding_vector, p_topk, p_min_score, p.traduccion_id) AS rel
        WHERE rel.score > 0
    ), inserted AS (
        INSERT INTO related_noticias (traduccion_id, related_traduccion_id, score)
        SELECT traduccion_id, related_id, score
        FROM pairs
        ON CONFLICT (traduccion_id, related_traduccion_id)
        DO UPDATE SET score = EXCLUDED.score
        RETURNING traduccion_id
    ), state AS (
        -- Se registra TAMBIEN cuando no hubo pares (last_pairs = 0).
        INSERT INTO analytics.related_state (traduccion_id, model, last_attempt_at, last_pairs)
        SELECT p.traduccion_id, p_model, now(), COALESCE(c.n, 0)
        FROM pending p
        LEFT JOIN (
            SELECT traduccion_id, count(*) AS n FROM pairs GROUP BY traduccion_id
        ) c ON c.traduccion_id = p.traduccion_id
        ON CONFLICT (traduccion_id, model) DO UPDATE
            SET last_attempt_at = EXCLUDED.last_attempt_at,
                last_pairs      = EXCLUDED.last_pairs
        RETURNING 1
    )
    SELECT count(*) INTO v_count FROM inserted;

    RETURN v_count;
END;
$$;


--
-- Name: FUNCTION refresh_related_noticias(p_model text, p_limit integer, p_topk integer, p_min_score double precision, p_empty_cooldown interval); Type: COMMENT; Schema: analytics; Owner: -
--

COMMENT ON FUNCTION analytics.refresh_related_noticias(p_model text, p_limit integer, p_topk integer, p_min_score double precision, p_empty_cooldown interval) IS 'Calcula top-k de noticias relacionadas. Omite durante el cooldown las que ya dieron 0 pares y registra el intento en analytics.related_state.';


--
-- Name: requeue_incomplete_translations(text[]); Type: FUNCTION; Schema: analytics; Owner: -
--

CREATE FUNCTION analytics.requeue_incomplete_translations(p_langs text[] DEFAULT NULL::text[]) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_count integer;
BEGIN
    UPDATE traducciones t
    SET status      = 'pending',
        worker_id   = NULL,
        locked_at   = NULL,
        retry_count = 0
    FROM noticias n
    WHERE n.id = t.noticia_id
      AND t.status = 'done'
      AND CASE
              WHEN p_langs IS NULL THEN EXISTS (
                  SELECT 1 FROM idiomas_disponibles d
                  WHERE d.codigo = t.lang_to AND d.activo
              )
              ELSE t.lang_to = ANY (p_langs)
          END
      AND (
          t.titulo_trad IS NULL
          OR t.resumen_trad IS NULL
          OR (t.contenido_trad IS NULL AND n.contenido IS NOT NULL AND n.contenido <> '')
      );

    GET DIAGNOSTICS v_count = ROW_COUNT;
    RETURN v_count;
END;
$$;


--
-- Name: FUNCTION requeue_incomplete_translations(p_langs text[]); Type: COMMENT; Schema: analytics; Owner: -
--

COMMENT ON FUNCTION analytics.requeue_incomplete_translations(p_langs text[]) IS 'Devuelve a pending las traducciones done incompletas (no las recoge nadie mas).';


--
-- Name: cancel_job(bigint); Type: FUNCTION; Schema: orchestration; Owner: -
--

CREATE FUNCTION orchestration.cancel_job(p_id bigint) RETURNS boolean
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: claim_jobs(text, integer, integer, text); Type: FUNCTION; Schema: orchestration; Owner: -
--

CREATE FUNCTION orchestration.claim_jobs(p_job_type text, p_limit integer DEFAULT 1, p_lease_seconds integer DEFAULT 300, p_worker text DEFAULT NULL::text) RETURNS TABLE(id bigint, job_type text, payload jsonb, lease_token uuid, attempts integer, max_attempts integer)
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: FUNCTION claim_jobs(p_job_type text, p_limit integer, p_lease_seconds integer, p_worker text); Type: COMMENT; Schema: orchestration; Owner: -
--

COMMENT ON FUNCTION orchestration.claim_jobs(p_job_type text, p_limit integer, p_lease_seconds integer, p_worker text) IS 'Reclama trabajos con FOR UPDATE SKIP LOCKED. Seguro con consumidores concurrentes.';


--
-- Name: complete_job(bigint, uuid, jsonb); Type: FUNCTION; Schema: orchestration; Owner: -
--

CREATE FUNCTION orchestration.complete_job(p_id bigint, p_token uuid, p_result jsonb DEFAULT NULL::jsonb) RETURNS boolean
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: enqueue_job(text, text, jsonb, integer, timestamp with time zone, integer); Type: FUNCTION; Schema: orchestration; Owner: -
--

CREATE FUNCTION orchestration.enqueue_job(p_job_type text, p_idempotency_key text, p_payload jsonb DEFAULT '{}'::jsonb, p_priority integer DEFAULT 0, p_run_after timestamp with time zone DEFAULT now(), p_max_attempts integer DEFAULT 4) RETURNS bigint
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: fail_job(bigint, uuid, text, boolean, jsonb); Type: FUNCTION; Schema: orchestration; Owner: -
--

CREATE FUNCTION orchestration.fail_job(p_id bigint, p_token uuid, p_error_code text, p_retryable boolean DEFAULT true, p_error jsonb DEFAULT NULL::jsonb) RETURNS text
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: heartbeat_job(bigint, uuid, integer); Type: FUNCTION; Schema: orchestration; Owner: -
--

CREATE FUNCTION orchestration.heartbeat_job(p_id bigint, p_token uuid, p_lease_seconds integer DEFAULT 300) RETURNS boolean
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: reap_expired_jobs(integer); Type: FUNCTION; Schema: orchestration; Owner: -
--

CREATE FUNCTION orchestration.reap_expired_jobs(p_limit integer DEFAULT 100) RETURNS TABLE(recovered integer, dead integer)
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: touch_updated_at(); Type: FUNCTION; Schema: orchestration; Owner: -
--

CREATE FUNCTION orchestration.touch_updated_at() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    NEW.updated_at := now();
    RETURN NEW;
END;
$$;


--
-- Name: actualizar_importancia_cluster(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.actualizar_importancia_cluster(p_cluster_id integer) RETURNS void
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_count INTEGER;
    v_importancia VARCHAR(20);
BEGIN
    SELECT COUNT(*) INTO v_count
    FROM noticia_clusters
    WHERE cluster_id = p_cluster_id;

    -- Clasificar por número de noticias en las últimas 24 horas
    SELECT CASE
        WHEN v_count >= 10 THEN 'breaking'
        WHEN v_count >= 5 THEN 'major'
        WHEN v_count >= 2 THEN 'normal'
        ELSE 'minor'
    END INTO v_importancia;

    UPDATE event_clusters
    SET importancia = v_importancia,
        popularidad = v_count,
        updated_at = NOW()
    WHERE id = p_cluster_id;
END;
$$;


--
-- Name: calcular_cluster_hash(text[]); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.calcular_cluster_hash(p_entity_values text[]) RETURNS character varying
    LANGUAGE plpgsql STABLE
    AS $$
DECLARE
    v_hash VARCHAR(64);
    v_sorted TEXT;
BEGIN
    -- Ordenar entidades para tener hash consistente
    SELECT string_agg(value, ',' ORDER BY value)
    INTO v_sorted
    FROM unnest(p_entity_values) AS value;

    -- Crear hash SHA256
    v_hash := encode(sha256(v_sorted::bytea), 'hex');
    RETURN v_hash;
END;
$$;


--
-- Name: cron_refresh_entity_stats(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.cron_refresh_entity_stats() RETURNS void
    LANGUAGE plpgsql
    AS $$
BEGIN
    -- Use TRUNCATE + INSERT for atomic refresh
    TRUNCATE entity_stats;
    
    INSERT INTO entity_stats (entity_type, canonical_name, count, last_date, wiki_summary, wiki_url, image_path, apellido)
    SELECT 
        t.tipo,
        COALESCE(ea.canonical_name, t.valor),
        COUNT(*)::int,
        MAX(n.fecha),
        MAX(t.wiki_summary),
        MAX(t.wiki_url),
        MAX(t.image_path),
        MAX(t.apellido)
    FROM tags_noticia tn
    JOIN tags t ON tn.tag_id = t.id
    JOIN traducciones tr ON tn.traduccion_id = tr.id
    JOIN noticias n ON tr.noticia_id = n.id
    LEFT JOIN entity_aliases ea ON LOWER(ea.alias) = LOWER(t.valor) AND ea.tipo = t.tipo
    WHERE NOT EXISTS (
        SELECT 1 FROM entity_blocklist b 
        WHERE b.tipo = t.tipo AND b.valor_lower = LOWER(t.valor)
    )
    GROUP BY t.tipo, COALESCE(ea.canonical_name, t.valor);
    
    -- Update timestamp
    UPDATE entity_stats SET updated_at = NOW();
END;
$$;


--
-- Name: find_related_translations(public.vector, integer, double precision, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.find_related_translations(query_embedding public.vector, match_count integer DEFAULT 10, match_threshold double precision DEFAULT 0.0, exclude_id integer DEFAULT NULL::integer) RETURNS TABLE(traduccion_id integer, score double precision)
    LANGUAGE plpgsql STABLE
    AS $$
BEGIN
    RETURN QUERY
    SELECT
        te.traduccion_id,
        1 - (te.embedding_vector <=> query_embedding) AS score
    FROM traduccion_embeddings te
    WHERE te.embedding_vector IS NOT NULL
      -- Los embeddings de noticias ya en espanol tienen traduccion_id NULL
      -- (migracion 60). No pueden ser "relacionadas" porque related_noticias
      -- referencia traducciones(id): si se cuelan, se insertan filas con
      -- related_traduccion_id NULL que no cuentan como hechas y se repiten
      -- en cada pasada.
      AND te.traduccion_id IS NOT NULL
      AND (1 - (te.embedding_vector <=> query_embedding)) > match_threshold
      AND (exclude_id IS NULL OR te.traduccion_id != exclude_id)
    ORDER BY te.embedding_vector <=> query_embedding
    LIMIT match_count;
END;
$$;


--
-- Name: noticias_search_vector_es_trigger(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.noticias_search_vector_es_trigger() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  new.search_vector_es := setweight(to_tsvector('spanish', coalesce(new.titulo,'')), 'A') ||
                         setweight(to_tsvector('spanish', coalesce(new.resumen,'')), 'B');
  return new;
END
$$;


--
-- Name: noticias_tsv_trigger(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.noticias_tsv_trigger() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  new.tsv := setweight(to_tsvector('spanish', coalesce(new.titulo,'')), 'A') ||
             setweight(to_tsvector('spanish', coalesce(new.resumen,'')), 'B') ||
             setweight(to_tsvector('spanish', coalesce(new.contenido,'')), 'C');
  return new;
END
$$;


--
-- Name: refresh_all_entity_cooccurrences(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.refresh_all_entity_cooccurrences() RETURNS void
    LANGUAGE plpgsql
    AS $$
BEGIN
    -- Clear existing data
    TRUNCATE entity_cooccurrences;
    
    -- Insert all co-occurrences from recent news (last 30 days)
    -- This is much faster than scanning all history
    INSERT INTO entity_cooccurrences (tag1_id, tag2_id, co_count, last_updated)
    SELECT 
        LEAST(tn1.tag_id, tn2.tag_id) AS tag1_id,
        GREATEST(tn1.tag_id, tn2.tag_id) AS tag2_id,
        COUNT(DISTINCT tn1.noticia_id) AS co_count
    FROM tags_noticia tn1
    JOIN tags_noticia tn2 ON tn1.noticia_id = tn2.noticia_id AND tn1.tag_id < tn2.tag_id
    JOIN noticias n ON tn1.noticia_id = n.id
    WHERE n.fecha >= NOW() - INTERVAL '30 days'
    GROUP BY LEAST(tn1.tag_id, tn2.tag_id), GREATEST(tn1.tag_id, tn2.tag_id)
    HAVING COUNT(DISTINCT tn1.noticia_id) >= 3
    ON CONFLICT (tag1_id, tag2_id) DO UPDATE SET
        co_count = EXCLUDED.co_count,
        last_updated = NOW();
END;
$$;


--
-- Name: refresh_entity_cooccurrences_for_tag(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.refresh_entity_cooccurrences_for_tag(p_tag_id integer) RETURNS void
    LANGUAGE plpgsql
    AS $$
BEGIN
    -- Remove existing co-occurrences for this tag
    DELETE FROM entity_cooccurrences WHERE tag1_id = p_tag_id OR tag2_id = p_tag_id;
    
    -- Insert new co-occurrences
    INSERT INTO entity_cooccurrences (tag1_id, tag2_id, co_count, last_updated)
    SELECT 
        LEAST(tn1.tag_id, tn2.tag_id) AS tag1_id,
        GREATEST(tn1.tag_id, tn2.tag_id) AS tag2_id,
        COUNT(DISTINCT tn1.noticia_id) AS co_count
    FROM tags_noticia tn1
    JOIN tags_noticia tn2 ON tn1.noticia_id = tn2.noticia_id AND tn1.tag_id < tn2.tag_id
    WHERE tn1.tag_id = p_tag_id OR tn2.tag_id = p_tag_id
    GROUP BY LEAST(tn1.tag_id, tn2.tag_id), GREATEST(tn1.tag_id, tn2.tag_id)
    HAVING COUNT(DISTINCT tn1.noticia_id) >= 2
    ON CONFLICT (tag1_id, tag2_id) DO UPDATE SET
        co_count = EXCLUDED.co_count,
        last_updated = NOW();
END;
$$;


--
-- Name: refresh_entity_stats(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.refresh_entity_stats() RETURNS void
    LANGUAGE plpgsql
    AS $$
BEGIN
    TRUNCATE entity_stats;
    
    INSERT INTO entity_stats (entity_type, canonical_name, count, last_date, wiki_summary, wiki_url, image_path, apellido)
    SELECT 
        t.tipo,
        COALESCE(ea.canonical_name, t.valor),
        COUNT(*)::int,
        MAX(n.fecha),
        MAX(t.wiki_summary),
        MAX(t.wiki_url),
        MAX(t.image_path),
        MAX(t.apellido)
    FROM tags_noticia tn
    JOIN tags t ON tn.tag_id = t.id
    JOIN traducciones tr ON tn.traduccion_id = tr.id
    JOIN noticias n ON tr.noticia_id = n.id
    LEFT JOIN entity_aliases ea ON LOWER(ea.alias) = LOWER(t.valor) AND ea.tipo = t.tipo
    WHERE NOT EXISTS (
        SELECT 1 FROM entity_blocklist b 
        WHERE b.tipo = t.tipo AND b.valor_lower = LOWER(t.valor)
    )
    GROUP BY t.tipo, COALESCE(ea.canonical_name, t.valor);
    
    UPDATE entity_stats SET updated_at = NOW();
END;
$$;


--
-- Name: traducciones_search_vector_es_trigger(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.traducciones_search_vector_es_trigger() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  new.search_vector_es := setweight(to_tsvector('spanish', coalesce(new.titulo_trad,'')), 'A') ||
                         setweight(to_tsvector('spanish', coalesce(new.resumen_trad,'')), 'B');
  return new;
END
$$;


--
-- Name: update_feed_stats(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.update_feed_stats() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_count BIGINT;
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO feed_stats (fuente_nombre, noticias_count) 
        VALUES (NEW.fuente_nombre, 1)
        ON CONFLICT (fuente_nombre) DO UPDATE
        SET noticias_count = feed_stats.noticias_count + 1;
        RETURN NEW;
    ELSIF TG_OP = 'DELETE' THEN
        UPDATE feed_stats SET noticias_count = noticias_count - 1
        WHERE fuente_nombre = OLD.fuente_nombre;
        RETURN OLD;
    END IF;
    RETURN NULL;
END;
$$;


--
-- Name: update_updated_at_column(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.update_updated_at_column() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$;


--
-- Name: update_usuario_timestamp(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.update_usuario_timestamp() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: related_state; Type: TABLE; Schema: analytics; Owner: -
--

CREATE TABLE analytics.related_state (
    traduccion_id integer NOT NULL,
    model text NOT NULL,
    last_attempt_at timestamp with time zone DEFAULT now() NOT NULL,
    last_pairs integer DEFAULT 0 NOT NULL,
    CONSTRAINT related_state_last_pairs_check CHECK ((last_pairs >= 0))
);


--
-- Name: TABLE related_state; Type: COMMENT; Schema: analytics; Owner: -
--

COMMENT ON TABLE analytics.related_state IS 'Ultimo intento de calculo de related por traduccion y modelo. Evita re-escanear en bucle las que no tienen vecinos.';


--
-- Name: feature_flags; Type: TABLE; Schema: app; Owner: -
--

CREATE TABLE app.feature_flags (
    key text NOT NULL,
    enabled boolean DEFAULT false NOT NULL,
    description text DEFAULT ''::text NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: jobs; Type: TABLE; Schema: orchestration; Owner: -
--

CREATE TABLE orchestration.jobs (
    id bigint NOT NULL,
    job_type text NOT NULL,
    idempotency_key text NOT NULL,
    payload jsonb DEFAULT '{}'::jsonb NOT NULL,
    status text DEFAULT 'pending'::text NOT NULL,
    priority integer DEFAULT 0 NOT NULL,
    attempts integer DEFAULT 0 NOT NULL,
    max_attempts integer DEFAULT 4 NOT NULL,
    run_after timestamp with time zone DEFAULT now() NOT NULL,
    lease_until timestamp with time zone,
    lease_token uuid,
    locked_by text,
    result jsonb,
    last_error_code text,
    last_error jsonb,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    finished_at timestamp with time zone,
    CONSTRAINT jobs_lease_consistency CHECK ((((status = 'running'::text) AND (lease_token IS NOT NULL) AND (lease_until IS NOT NULL)) OR ((status <> 'running'::text) AND (lease_token IS NULL) AND (lease_until IS NULL)))),
    CONSTRAINT jobs_max_attempts_check CHECK ((max_attempts >= 1)),
    CONSTRAINT jobs_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'running'::text, 'retry'::text, 'done'::text, 'dead'::text, 'cancelled'::text])))
);


--
-- Name: TABLE jobs; Type: COMMENT; Schema: orchestration; Owner: -
--

COMMENT ON TABLE orchestration.jobs IS 'Cola at-least-once con lease, backoff y DLQ. Confirmar solo si complete_job() afecta 1 fila.';


--
-- Name: jobs_overview; Type: VIEW; Schema: monitoring; Owner: -
--

CREATE VIEW monitoring.jobs_overview AS
 SELECT job_type,
    status,
    count(*) AS jobs,
    min(run_after) AS oldest_run_after,
    max(attempts) AS max_attempts_used,
    min(lease_until) AS next_lease_expiry,
    max(updated_at) AS last_update
   FROM orchestration.jobs j
  GROUP BY job_type, status;


--
-- Name: jobs_id_seq; Type: SEQUENCE; Schema: orchestration; Owner: -
--

CREATE SEQUENCE orchestration.jobs_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: jobs_id_seq; Type: SEQUENCE OWNED BY; Schema: orchestration; Owner: -
--

ALTER SEQUENCE orchestration.jobs_id_seq OWNED BY orchestration.jobs.id;


--
-- Name: alertas; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.alertas (
    id integer NOT NULL,
    valor character varying(255) NOT NULL,
    tipo character varying(32) NOT NULL,
    periodo timestamp without time zone NOT NULL,
    hits integer NOT NULL,
    baseline double precision NOT NULL,
    ratio double precision NOT NULL,
    status character varying(16) DEFAULT 'nueva'::character varying NOT NULL,
    created_at timestamp without time zone DEFAULT now()
);


--
-- Name: alertas_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.alertas_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: alertas_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.alertas_id_seq OWNED BY public.alertas.id;


--
-- Name: categorias; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.categorias (
    id integer NOT NULL,
    nombre character varying(100) NOT NULL,
    slug text
);


--
-- Name: categorias_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.categorias_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: categorias_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.categorias_id_seq OWNED BY public.categorias.id;


--
-- Name: config; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.config (
    key character varying(100) NOT NULL,
    value text,
    updated_at timestamp without time zone DEFAULT now()
);


--
-- Name: continentes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.continentes (
    id integer NOT NULL,
    nombre character varying(50) NOT NULL,
    code text
);


--
-- Name: continentes_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.continentes_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: continentes_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.continentes_id_seq OWNED BY public.continentes.id;


--
-- Name: traduccion_embeddings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.traduccion_embeddings (
    id integer NOT NULL,
    traduccion_id integer,
    model text NOT NULL,
    dim integer NOT NULL,
    embedding double precision[] NOT NULL,
    created_at timestamp without time zone DEFAULT now(),
    embedding_vector public.vector(384),
    noticia_id character varying(32)
);


--
-- Name: embeddings; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.embeddings AS
 SELECT traduccion_id,
    dim,
    embedding AS vec
   FROM public.traduccion_embeddings te
  WHERE (model = 'sentence-transformers/paraphrase-multilingual-MiniLM-L12-v2'::text);


--
-- Name: entity_aliases; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.entity_aliases (
    id integer NOT NULL,
    canonical_name character varying(255) NOT NULL,
    alias character varying(255) NOT NULL,
    tipo character varying(50) NOT NULL,
    created_at timestamp without time zone DEFAULT now(),
    CONSTRAINT entity_aliases_tipo_check CHECK (((tipo)::text = ANY ((ARRAY['persona'::character varying, 'organizacion'::character varying, 'lugar'::character varying, 'tema'::character varying])::text[])))
);


--
-- Name: entity_aliases_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.entity_aliases_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: entity_aliases_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.entity_aliases_id_seq OWNED BY public.entity_aliases.id;


--
-- Name: entity_blocklist; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.entity_blocklist (
    id bigint NOT NULL,
    tipo text NOT NULL,
    valor text NOT NULL,
    valor_lower text NOT NULL,
    motivo text NOT NULL,
    menciones integer DEFAULT 0 NOT NULL,
    origen text DEFAULT 'entityscan'::text NOT NULL,
    created_at timestamp without time zone DEFAULT now() NOT NULL
);


--
-- Name: entity_blocklist_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.entity_blocklist_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: entity_blocklist_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.entity_blocklist_id_seq OWNED BY public.entity_blocklist.id;


--
-- Name: entity_cooccurrences; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.entity_cooccurrences (
    id integer NOT NULL,
    tag1_id integer NOT NULL,
    tag2_id integer NOT NULL,
    co_count integer DEFAULT 0 NOT NULL,
    last_updated timestamp with time zone DEFAULT now()
);


--
-- Name: TABLE entity_cooccurrences; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.entity_cooccurrences IS 'Pre-computed entity co-occurrences for graph visualization. Updated periodically by background job.';


--
-- Name: entity_cooccurrences_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.entity_cooccurrences_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: entity_cooccurrences_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.entity_cooccurrences_id_seq OWNED BY public.entity_cooccurrences.id;


--
-- Name: entity_images; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.entity_images (
    id integer NOT NULL,
    entity_name text NOT NULL,
    image_url text,
    summary text,
    source text DEFAULT 'wikipedia'::text,
    last_checked timestamp with time zone DEFAULT now()
);


--
-- Name: entity_images_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.entity_images_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: entity_images_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.entity_images_id_seq OWNED BY public.entity_images.id;


--
-- Name: entity_stats; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.entity_stats (
    id integer NOT NULL,
    entity_type text NOT NULL,
    canonical_name text NOT NULL,
    count integer DEFAULT 0 NOT NULL,
    last_date timestamp without time zone,
    wiki_summary text,
    wiki_url text,
    image_path text,
    apellido text,
    updated_at timestamp without time zone DEFAULT now()
);


--
-- Name: entity_stats_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.entity_stats_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: entity_stats_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.entity_stats_id_seq OWNED BY public.entity_stats.id;


--
-- Name: event_clusters; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.event_clusters (
    id integer NOT NULL,
    cluster_hash character varying(64) NOT NULL,
    titulo_template text,
    primer_noticia_id character varying(32),
    fecha_inicio timestamp without time zone,
    fecha_fin timestamp without time zone,
    popularidad integer DEFAULT 0,
    importancia character varying(20) DEFAULT 'normal'::character varying,
    embedding_vector public.vector(384),
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now(),
    CONSTRAINT event_clusters_importancia_check CHECK (((importancia)::text = ANY ((ARRAY['breaking'::character varying, 'major'::character varying, 'normal'::character varying, 'minor'::character varying])::text[])))
);


--
-- Name: event_clusters_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.event_clusters_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: event_clusters_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.event_clusters_id_seq OWNED BY public.event_clusters.id;


--
-- Name: eventos; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.eventos (
    id integer NOT NULL,
    titulo character varying(255),
    descripcion text,
    fecha timestamp without time zone,
    fuente character varying(100),
    url text,
    idioma character(2),
    pais_id integer,
    created_at timestamp without time zone DEFAULT now(),
    centroid jsonb,
    total_traducciones integer DEFAULT 1,
    fecha_inicio timestamp without time zone,
    fecha_fin timestamp without time zone,
    n_noticias integer DEFAULT 1
);


--
-- Name: eventos_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.eventos_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: eventos_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.eventos_id_seq OWNED BY public.eventos.id;


--
-- Name: eventos_noticias; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.eventos_noticias (
    id integer NOT NULL,
    evento_id integer,
    noticia_id character varying(32),
    traduccion_id integer,
    created_at timestamp without time zone DEFAULT now()
);


--
-- Name: eventos_noticias_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.eventos_noticias_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: eventos_noticias_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.eventos_noticias_id_seq OWNED BY public.eventos_noticias.id;


--
-- Name: favoritos; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.favoritos (
    id integer NOT NULL,
    user_id integer,
    noticia_id character varying(32),
    created_at timestamp without time zone DEFAULT now()
);


--
-- Name: favoritos_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.favoritos_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: favoritos_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.favoritos_id_seq OWNED BY public.favoritos.id;


--
-- Name: feed_stats; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.feed_stats (
    fuente_nombre character varying(255) NOT NULL,
    noticias_count bigint DEFAULT 0 NOT NULL
);


--
-- Name: feeds; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.feeds (
    id integer NOT NULL,
    nombre character varying(255),
    descripcion text,
    url text NOT NULL,
    categoria_id integer,
    pais_id integer,
    idioma character(2),
    activo boolean DEFAULT true,
    fallos integer DEFAULT 0,
    last_etag text,
    last_modified text,
    last_error text,
    last_fetch timestamp without time zone,
    fuente_url_id integer,
    traducido boolean DEFAULT false NOT NULL
);


--
-- Name: COLUMN feeds.fuente_url_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.feeds.fuente_url_id IS 'ID of the URL source that discovered this feed';


--
-- Name: feeds_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.feeds_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: feeds_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.feeds_id_seq OWNED BY public.feeds.id;


--
-- Name: feeds_pending; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.feeds_pending (
    id integer NOT NULL,
    fuente_url_id integer,
    feed_url text NOT NULL,
    feed_title character varying(255),
    feed_description text,
    feed_language character(5),
    feed_type character varying(20),
    entry_count integer DEFAULT 0,
    detected_country_id integer,
    suggested_categoria_id integer,
    categoria_id integer,
    pais_id integer,
    idioma character(2),
    discovered_at timestamp without time zone DEFAULT now(),
    reviewed boolean DEFAULT false,
    approved boolean DEFAULT false,
    reviewed_at timestamp without time zone,
    reviewed_by character varying(100),
    notes text
);


--
-- Name: TABLE feeds_pending; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.feeds_pending IS 'Feeds discovered but pending review/approval before being added to active feeds';


--
-- Name: COLUMN feeds_pending.detected_country_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.feeds_pending.detected_country_id IS 'Country detected automatically from feed language/domain';


--
-- Name: COLUMN feeds_pending.suggested_categoria_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.feeds_pending.suggested_categoria_id IS 'Category suggested based on feed content/keywords';


--
-- Name: feeds_pending_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.feeds_pending_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: feeds_pending_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.feeds_pending_id_seq OWNED BY public.feeds_pending.id;


--
-- Name: fuentes_url; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.fuentes_url (
    id integer NOT NULL,
    nombre character varying(255) NOT NULL,
    url text NOT NULL,
    categoria_id integer,
    pais_id integer,
    idioma character(2) DEFAULT 'es'::bpchar,
    last_check timestamp without time zone,
    last_status character varying(50),
    status_message text,
    last_http_code integer,
    active boolean DEFAULT true,
    require_review boolean DEFAULT true,
    auto_approve boolean DEFAULT false,
    failures_count integer DEFAULT 0,
    last_success timestamp without time zone,
    is_healthy boolean DEFAULT true
);


--
-- Name: COLUMN fuentes_url.require_review; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.fuentes_url.require_review IS 'If TRUE, feeds from this URL need manual approval';


--
-- Name: COLUMN fuentes_url.auto_approve; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.fuentes_url.auto_approve IS 'If TRUE, feeds are automatically approved and activated';


--
-- Name: COLUMN fuentes_url.failures_count; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.fuentes_url.failures_count IS 'Consecutive failed checks for this feed source';


--
-- Name: COLUMN fuentes_url.last_success; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.fuentes_url.last_success IS 'Timestamp of the last successful check (returned feeds)';


--
-- Name: COLUMN fuentes_url.is_healthy; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.fuentes_url.is_healthy IS 'True if feed is considered healthy (hasnt exceeded failure threshold)';


--
-- Name: fuentes_url_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.fuentes_url_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: fuentes_url_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.fuentes_url_id_seq OWNED BY public.fuentes_url.id;


--
-- Name: idiomas_disponibles; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.idiomas_disponibles (
    codigo character(5) NOT NULL,
    nombre character varying(50) NOT NULL,
    nombre_en character varying(50) NOT NULL,
    flag_emoji character varying(10),
    activo boolean DEFAULT true,
    created_at timestamp without time zone DEFAULT now()
);


--
-- Name: news_topics; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.news_topics (
    id integer NOT NULL,
    noticia_id character varying(32),
    topic_id integer,
    confidence real,
    created_at timestamp without time zone DEFAULT now(),
    score integer DEFAULT 0
);


--
-- Name: news_topics_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.news_topics_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: news_topics_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.news_topics_id_seq OWNED BY public.news_topics.id;


--
-- Name: noticia_clusters; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.noticia_clusters (
    noticia_id character varying(32) NOT NULL,
    cluster_id integer NOT NULL,
    similitud double precision NOT NULL,
    es_principal boolean DEFAULT false,
    created_at timestamp without time zone DEFAULT now()
);


--
-- Name: noticias; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.noticias (
    id character varying(32) NOT NULL,
    titulo text,
    resumen text,
    url text NOT NULL,
    fecha timestamp without time zone,
    imagen_url text,
    fuente_nombre character varying(255),
    categoria_id integer,
    pais_id integer,
    tsv tsvector,
    topics_processed boolean DEFAULT false,
    lang text,
    contenido text,
    search_vector_es tsvector,
    titulo_raw text,
    resumen_raw text,
    cleaned_at timestamp without time zone,
    created_at timestamp without time zone DEFAULT now(),
    feed_id integer,
    updated_at timestamp without time zone DEFAULT now()
);


--
-- Name: COLUMN noticias.titulo_raw; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.noticias.titulo_raw IS 'Título original antes de textclean (NULL si no cambió)';


--
-- Name: COLUMN noticias.resumen_raw; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.noticias.resumen_raw IS 'Resumen original antes de textclean (NULL si no cambió)';


--
-- Name: COLUMN noticias.cleaned_at; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.noticias.cleaned_at IS 'Última pasada del sanitizador sobre esta fila';


--
-- Name: noticias_enrich_log; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.noticias_enrich_log (
    noticia_id character varying(32) NOT NULL,
    attempts integer DEFAULT 0 NOT NULL,
    last_attempt timestamp with time zone DEFAULT now() NOT NULL,
    last_error text
);


--
-- Name: TABLE noticias_enrich_log; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.noticias_enrich_log IS 'Intentos fallidos de enriquecimiento (scraper). A los 3 la noticia se salta una semana.';


--
-- Name: COLUMN noticias_enrich_log.attempts; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.noticias_enrich_log.attempts IS 'Numero de intentos fallidos de enriquecimiento.';


--
-- Name: COLUMN noticias_enrich_log.last_attempt; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.noticias_enrich_log.last_attempt IS 'Ultimo intento de enriquecimiento, para el periodo de enfriamiento.';


--
-- Name: COLUMN noticias_enrich_log.last_error; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.noticias_enrich_log.last_error IS 'Ultimo error de enriquecimiento (diagnostico).';


--
-- Name: paises; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.paises (
    id integer NOT NULL,
    nombre character varying(100) NOT NULL,
    continente_id integer,
    iso2 character(2),
    iso3 character(3)
);


--
-- Name: paises_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.paises_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: paises_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.paises_id_seq OWNED BY public.paises.id;


--
-- Name: related_noticias; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.related_noticias (
    id integer NOT NULL,
    noticia_id character varying(32),
    related_id character varying(32),
    traduccion_id integer,
    score real,
    created_at timestamp without time zone DEFAULT now(),
    related_traduccion_id integer
);


--
-- Name: related_noticias_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.related_noticias_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: related_noticias_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.related_noticias_id_seq OWNED BY public.related_noticias.id;


--
-- Name: remote_workers; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.remote_workers (
    id integer NOT NULL,
    name character varying(255) NOT NULL,
    api_key character varying(64) NOT NULL,
    capabilities character varying(50) DEFAULT 'cpu'::character varying,
    status character varying(20) DEFAULT 'offline'::character varying,
    last_seen timestamp without time zone,
    created_at timestamp without time zone DEFAULT now()
);


--
-- Name: remote_workers_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.remote_workers_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: remote_workers_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.remote_workers_id_seq OWNED BY public.remote_workers.id;


--
-- Name: search_history; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.search_history (
    id integer NOT NULL,
    user_id integer,
    query character varying(255),
    category_id integer,
    country_id integer,
    results_count integer DEFAULT 0,
    searched_at timestamp without time zone DEFAULT now()
);


--
-- Name: TABLE search_history; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.search_history IS 'Historial de búsquedas de usuarios';


--
-- Name: COLUMN search_history.user_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.search_history.user_id IS 'Usuario que realizó la búsqueda';


--
-- Name: COLUMN search_history.query; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.search_history.query IS 'Término de búsqueda';


--
-- Name: COLUMN search_history.results_count; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.search_history.results_count IS 'Cantidad de resultados encontrados';


--
-- Name: search_history_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.search_history_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: search_history_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.search_history_id_seq OWNED BY public.search_history.id;


--
-- Name: system_state; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.system_state (
    id integer DEFAULT 1 NOT NULL,
    last_reactivation_check timestamp without time zone,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now()
);


--
-- Name: TABLE system_state; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.system_state IS 'Stores worker state like last reactivation check timestamps';


--
-- Name: COLUMN system_state.last_reactivation_check; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.system_state.last_reactivation_check IS 'Timestamp of the last reactivation check for inactive feeds';


--
-- Name: tags; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.tags (
    id integer NOT NULL,
    valor character varying(255) NOT NULL,
    tipo character varying(32) NOT NULL,
    apellido character varying(100),
    wiki_summary text,
    wiki_url text,
    image_path text,
    wiki_checked boolean DEFAULT false,
    recent_cnt_7d integer DEFAULT 0,
    recent_cnt_30d integer DEFAULT 0,
    last_mentioned_at timestamp without time zone
);


--
-- Name: tags_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.tags_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: tags_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.tags_id_seq OWNED BY public.tags.id;


--
-- Name: tags_noticia; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.tags_noticia (
    id integer NOT NULL,
    tag_id integer,
    noticia_id character varying(32),
    traduccion_id integer,
    created_at timestamp without time zone DEFAULT now()
);


--
-- Name: tags_noticia_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.tags_noticia_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: tags_noticia_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.tags_noticia_id_seq OWNED BY public.tags_noticia.id;


--
-- Name: topics; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.topics (
    id integer NOT NULL,
    nombre character varying(100) NOT NULL,
    descripcion text,
    created_at timestamp without time zone DEFAULT now(),
    weight real,
    keywords text
);


--
-- Name: topics_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.topics_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: topics_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.topics_id_seq OWNED BY public.topics.id;


--
-- Name: traduccion_embeddings_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.traduccion_embeddings_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: traduccion_embeddings_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.traduccion_embeddings_id_seq OWNED BY public.traduccion_embeddings.id;


--
-- Name: traducciones; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.traducciones (
    id integer NOT NULL,
    noticia_id character varying(32),
    lang_from character(5),
    lang_to character(5) NOT NULL,
    titulo_trad text,
    resumen_trad text,
    status character varying(16) DEFAULT 'done'::character varying,
    error text,
    created_at timestamp without time zone DEFAULT now(),
    evento_id bigint,
    locked_at timestamp without time zone,
    vectorized boolean DEFAULT false,
    contenido_trad text,
    search_vector_es tsvector,
    worker_id integer,
    assigned_at timestamp without time zone,
    vectorization_date timestamp without time zone,
    qdrant_point_id text,
    retry_count integer DEFAULT 0,
    confidence double precision
);


--
-- Name: traducciones_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.traducciones_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: traducciones_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.traducciones_id_seq OWNED BY public.traducciones.id;


--
-- Name: traducciones_target; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.traducciones_target (
    noticia_id character varying(32) NOT NULL,
    lang_to character(5) NOT NULL,
    created_at timestamp without time zone DEFAULT now()
);


--
-- Name: translation_stats; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.translation_stats (
    id integer NOT NULL,
    created_at timestamp without time zone DEFAULT now(),
    lang_to character varying(10),
    items_translated integer DEFAULT 0,
    elapsed_ms integer DEFAULT 0,
    hostname character varying(100)
);


--
-- Name: translation_stats_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.translation_stats_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: translation_stats_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.translation_stats_id_seq OWNED BY public.translation_stats.id;


--
-- Name: tts_audios; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.tts_audios (
    id integer NOT NULL,
    job_id bigint NOT NULL,
    script_id integer NOT NULL,
    voice_id integer,
    engine character varying(32) NOT NULL,
    engine_version character varying(64),
    storage_path text NOT NULL,
    format character varying(8) DEFAULT 'wav'::character varying NOT NULL,
    duration_seconds double precision,
    sample_rate integer,
    size_bytes bigint,
    sha256 character(64),
    parameters jsonb DEFAULT '{}'::jsonb NOT NULL,
    status character varying(16) DEFAULT 'pending_review'::character varying NOT NULL,
    approved_by integer,
    approved_at timestamp without time zone,
    created_at timestamp without time zone DEFAULT now()
);


--
-- Name: tts_audios_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.tts_audios_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: tts_audios_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.tts_audios_id_seq OWNED BY public.tts_audios.id;


--
-- Name: tts_bulletin_items; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.tts_bulletin_items (
    id integer NOT NULL,
    bulletin_id integer NOT NULL,
    script_id integer NOT NULL,
    "position" integer NOT NULL,
    audio_id integer,
    audio_path text,
    duration_seconds double precision,
    start_offset double precision,
    source_url text,
    source_name text,
    source_title text,
    created_at timestamp without time zone DEFAULT now()
);


--
-- Name: tts_bulletin_items_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.tts_bulletin_items_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: tts_bulletin_items_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.tts_bulletin_items_id_seq OWNED BY public.tts_bulletin_items.id;


--
-- Name: tts_bulletins; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.tts_bulletins (
    id integer NOT NULL,
    title text NOT NULL,
    language character(5) DEFAULT 'es'::bpchar NOT NULL,
    status character varying(16) DEFAULT 'pending'::character varying NOT NULL,
    voice_id integer,
    engine character varying(32) DEFAULT 'melotts'::character varying NOT NULL,
    speed real DEFAULT 1.0 NOT NULL,
    audio_path text,
    duration_seconds double precision,
    size_bytes bigint,
    sha256 character(64),
    item_count integer DEFAULT 0 NOT NULL,
    silence_ms integer DEFAULT 800 NOT NULL,
    created_by integer,
    approved_by integer,
    approved_at timestamp without time zone,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now()
);


--
-- Name: tts_bulletins_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.tts_bulletins_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: tts_bulletins_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.tts_bulletins_id_seq OWNED BY public.tts_bulletins.id;


--
-- Name: tts_jobs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.tts_jobs (
    id bigint NOT NULL,
    script_id integer NOT NULL,
    voice_id integer,
    engine character varying(32) DEFAULT 'melotts'::character varying NOT NULL,
    status character varying(16) DEFAULT 'queued'::character varying NOT NULL,
    idempotency_key character varying(160),
    speed real DEFAULT 1.0 NOT NULL,
    attempts integer DEFAULT 0 NOT NULL,
    max_attempts integer DEFAULT 2 NOT NULL,
    error_code character varying(64),
    error_message text,
    queued_at timestamp without time zone DEFAULT now(),
    started_at timestamp without time zone,
    finished_at timestamp without time zone,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now()
);


--
-- Name: tts_jobs_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.tts_jobs_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: tts_jobs_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.tts_jobs_id_seq OWNED BY public.tts_jobs.id;


--
-- Name: tts_scripts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.tts_scripts (
    id integer NOT NULL,
    noticia_id character varying(32),
    translation_id integer,
    language character(5) DEFAULT 'es'::bpchar NOT NULL,
    title text,
    raw_content text,
    content text NOT NULL,
    source_title text,
    source_url text,
    source_name text,
    status character varying(16) DEFAULT 'draft'::character varying NOT NULL,
    created_by integer,
    approved_by integer,
    approved_at timestamp without time zone,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now()
);


--
-- Name: tts_scripts_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.tts_scripts_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: tts_scripts_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.tts_scripts_id_seq OWNED BY public.tts_scripts.id;


--
-- Name: tts_voices; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.tts_voices (
    id integer NOT NULL,
    slug character varying(64) NOT NULL,
    display_name character varying(128) NOT NULL,
    engine character varying(32) DEFAULT 'melotts'::character varying NOT NULL,
    language character(5) DEFAULT 'es'::bpchar NOT NULL,
    speaker_id character varying(16),
    reference_file text,
    duration_seconds double precision,
    sample_rate integer,
    quality_status character varying(16) DEFAULT 'unchecked'::character varying NOT NULL,
    quality_report jsonb,
    is_builtin boolean DEFAULT false NOT NULL,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now()
);


--
-- Name: tts_voices_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.tts_voices_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: tts_voices_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.tts_voices_id_seq OWNED BY public.tts_voices.id;


--
-- Name: user_favorites; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.user_favorites (
    id integer NOT NULL,
    user_id integer NOT NULL,
    noticia_id character varying(32) NOT NULL,
    created_at timestamp without time zone DEFAULT now()
);


--
-- Name: user_favorites_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.user_favorites_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: user_favorites_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.user_favorites_id_seq OWNED BY public.user_favorites.id;


--
-- Name: user_list_items; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.user_list_items (
    id integer NOT NULL,
    list_id integer NOT NULL,
    noticia_id character varying(32) NOT NULL,
    created_at timestamp without time zone DEFAULT now()
);


--
-- Name: user_list_items_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.user_list_items_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: user_list_items_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.user_list_items_id_seq OWNED BY public.user_list_items.id;


--
-- Name: user_lists; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.user_lists (
    id integer NOT NULL,
    user_id integer NOT NULL,
    name character varying(255) NOT NULL,
    keywords text DEFAULT ''::text,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now()
);


--
-- Name: user_lists_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.user_lists_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: user_lists_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.user_lists_id_seq OWNED BY public.user_lists.id;


--
-- Name: user_saved_searches; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.user_saved_searches (
    id integer NOT NULL,
    user_id integer NOT NULL,
    type character varying(20) NOT NULL,
    label character varying(255) NOT NULL,
    params jsonb NOT NULL,
    created_at timestamp without time zone DEFAULT now(),
    last_used timestamp without time zone,
    use_count integer DEFAULT 0
);


--
-- Name: user_saved_searches_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.user_saved_searches_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: user_saved_searches_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.user_saved_searches_id_seq OWNED BY public.user_saved_searches.id;


--
-- Name: user_search_tags; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.user_search_tags (
    id integer NOT NULL,
    user_id integer NOT NULL,
    term text NOT NULL,
    count integer DEFAULT 1,
    last_used timestamp without time zone DEFAULT now()
);


--
-- Name: user_search_tags_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.user_search_tags_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: user_search_tags_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.user_search_tags_id_seq OWNED BY public.user_search_tags.id;


--
-- Name: users; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.users (
    id integer NOT NULL,
    username character varying(50) NOT NULL,
    email character varying(255) NOT NULL,
    password_hash character varying(255) NOT NULL,
    is_admin boolean DEFAULT false,
    role character varying(20) DEFAULT 'user'::character varying,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now(),
    plan character varying(20) DEFAULT 'free'::character varying,
    subscription_status character varying(20) DEFAULT 'none'::character varying,
    subscription_end timestamp without time zone,
    google_play_token text,
    google_play_product_id text,
    limits_json jsonb DEFAULT '{"feeds": 5, "alerts_limit": 0, "search_enabled": false, "translations_per_day": 0}'::jsonb
);


--
-- Name: COLUMN users.plan; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.users.plan IS 'Plan del usuario: free, pro, premium';


--
-- Name: COLUMN users.subscription_status; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.users.subscription_status IS 'Estado de suscripción: none, active, cancelled, expired';


--
-- Name: COLUMN users.subscription_end; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.users.subscription_end IS 'Fecha de fin de suscripción';


--
-- Name: COLUMN users.google_play_token; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.users.google_play_token IS 'Token de receipt de Google Play';


--
-- Name: COLUMN users.google_play_product_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.users.google_play_product_id IS 'Product ID de Google Play (pro_monthly, premium_monthly)';


--
-- Name: COLUMN users.limits_json; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.users.limits_json IS 'Límites aplicados según el plan en formato JSON';


--
-- Name: users_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.users_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: users_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.users_id_seq OWNED BY public.users.id;


--
-- Name: usuarios; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.usuarios (
    id integer NOT NULL,
    username character varying(50) NOT NULL,
    email character varying(255) NOT NULL,
    password_hash character varying(255) NOT NULL,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now(),
    last_login timestamp without time zone,
    is_active boolean DEFAULT true,
    avatar_url text,
    CONSTRAINT email_format CHECK (((email)::text ~* '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$'::text)),
    CONSTRAINT username_min_length CHECK ((length((username)::text) >= 3))
);


--
-- Name: TABLE usuarios; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.usuarios IS 'Usuarios registrados del sistema';


--
-- Name: COLUMN usuarios.username; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.usuarios.username IS 'Nombre de usuario único';


--
-- Name: COLUMN usuarios.email; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.usuarios.email IS 'Correo electrónico único';


--
-- Name: COLUMN usuarios.password_hash; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.usuarios.password_hash IS 'Hash bcrypt de la contraseña';


--
-- Name: COLUMN usuarios.is_active; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.usuarios.is_active IS 'Indica si la cuenta está activa';


--
-- Name: usuarios_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.usuarios_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: usuarios_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.usuarios_id_seq OWNED BY public.usuarios.id;


--
-- Name: v_tag_counts_24h; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_tag_counts_24h AS
 SELECT tg.id,
    tg.valor AS tag_name,
    count(*) AS apariciones
   FROM (((public.tags tg
     JOIN public.tags_noticia tn ON ((tn.tag_id = tg.id)))
     JOIN public.traducciones t ON ((t.id = tn.traduccion_id)))
     JOIN public.noticias n ON (((n.id)::text = (t.noticia_id)::text)))
  WHERE (((t.status)::text = 'done'::text) AND (t.lang_to = 'es'::bpchar) AND (n.fecha >= (now() - '24:00:00'::interval)))
  GROUP BY tg.id, tg.valor
  ORDER BY (count(*)) DESC, tg.valor;


--
-- Name: video_parrillas; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.video_parrillas (
    id integer NOT NULL,
    titulo character varying(255) NOT NULL,
    descripcion text,
    fecha_inicio timestamp without time zone,
    fecha_fin timestamp without time zone,
    created_at timestamp without time zone DEFAULT now()
);


--
-- Name: video_parrillas_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.video_parrillas_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: video_parrillas_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.video_parrillas_id_seq OWNED BY public.video_parrillas.id;


--
-- Name: videos; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.videos (
    id integer NOT NULL,
    titulo character varying(255),
    descripcion text,
    url text NOT NULL,
    thumbnail_url text,
    duration integer,
    published_at timestamp without time zone,
    fuente character varying(100),
    created_at timestamp without time zone DEFAULT now()
);


--
-- Name: videos_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.videos_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: videos_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.videos_id_seq OWNED BY public.videos.id;


--
-- Name: jobs id; Type: DEFAULT; Schema: orchestration; Owner: -
--

ALTER TABLE ONLY orchestration.jobs ALTER COLUMN id SET DEFAULT nextval('orchestration.jobs_id_seq'::regclass);


--
-- Name: alertas id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.alertas ALTER COLUMN id SET DEFAULT nextval('public.alertas_id_seq'::regclass);


--
-- Name: categorias id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.categorias ALTER COLUMN id SET DEFAULT nextval('public.categorias_id_seq'::regclass);


--
-- Name: continentes id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.continentes ALTER COLUMN id SET DEFAULT nextval('public.continentes_id_seq'::regclass);


--
-- Name: entity_aliases id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entity_aliases ALTER COLUMN id SET DEFAULT nextval('public.entity_aliases_id_seq'::regclass);


--
-- Name: entity_blocklist id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entity_blocklist ALTER COLUMN id SET DEFAULT nextval('public.entity_blocklist_id_seq'::regclass);


--
-- Name: entity_cooccurrences id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entity_cooccurrences ALTER COLUMN id SET DEFAULT nextval('public.entity_cooccurrences_id_seq'::regclass);


--
-- Name: entity_images id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entity_images ALTER COLUMN id SET DEFAULT nextval('public.entity_images_id_seq'::regclass);


--
-- Name: entity_stats id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entity_stats ALTER COLUMN id SET DEFAULT nextval('public.entity_stats_id_seq'::regclass);


--
-- Name: event_clusters id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.event_clusters ALTER COLUMN id SET DEFAULT nextval('public.event_clusters_id_seq'::regclass);


--
-- Name: eventos id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.eventos ALTER COLUMN id SET DEFAULT nextval('public.eventos_id_seq'::regclass);


--
-- Name: eventos_noticias id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.eventos_noticias ALTER COLUMN id SET DEFAULT nextval('public.eventos_noticias_id_seq'::regclass);


--
-- Name: favoritos id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.favoritos ALTER COLUMN id SET DEFAULT nextval('public.favoritos_id_seq'::regclass);


--
-- Name: feeds id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.feeds ALTER COLUMN id SET DEFAULT nextval('public.feeds_id_seq'::regclass);


--
-- Name: feeds_pending id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.feeds_pending ALTER COLUMN id SET DEFAULT nextval('public.feeds_pending_id_seq'::regclass);


--
-- Name: fuentes_url id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.fuentes_url ALTER COLUMN id SET DEFAULT nextval('public.fuentes_url_id_seq'::regclass);


--
-- Name: news_topics id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.news_topics ALTER COLUMN id SET DEFAULT nextval('public.news_topics_id_seq'::regclass);


--
-- Name: paises id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.paises ALTER COLUMN id SET DEFAULT nextval('public.paises_id_seq'::regclass);


--
-- Name: related_noticias id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.related_noticias ALTER COLUMN id SET DEFAULT nextval('public.related_noticias_id_seq'::regclass);


--
-- Name: remote_workers id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.remote_workers ALTER COLUMN id SET DEFAULT nextval('public.remote_workers_id_seq'::regclass);


--
-- Name: search_history id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.search_history ALTER COLUMN id SET DEFAULT nextval('public.search_history_id_seq'::regclass);


--
-- Name: tags id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tags ALTER COLUMN id SET DEFAULT nextval('public.tags_id_seq'::regclass);


--
-- Name: tags_noticia id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tags_noticia ALTER COLUMN id SET DEFAULT nextval('public.tags_noticia_id_seq'::regclass);


--
-- Name: topics id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.topics ALTER COLUMN id SET DEFAULT nextval('public.topics_id_seq'::regclass);


--
-- Name: traduccion_embeddings id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.traduccion_embeddings ALTER COLUMN id SET DEFAULT nextval('public.traduccion_embeddings_id_seq'::regclass);


--
-- Name: traducciones id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.traducciones ALTER COLUMN id SET DEFAULT nextval('public.traducciones_id_seq'::regclass);


--
-- Name: translation_stats id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.translation_stats ALTER COLUMN id SET DEFAULT nextval('public.translation_stats_id_seq'::regclass);


--
-- Name: tts_audios id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_audios ALTER COLUMN id SET DEFAULT nextval('public.tts_audios_id_seq'::regclass);


--
-- Name: tts_bulletin_items id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_bulletin_items ALTER COLUMN id SET DEFAULT nextval('public.tts_bulletin_items_id_seq'::regclass);


--
-- Name: tts_bulletins id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_bulletins ALTER COLUMN id SET DEFAULT nextval('public.tts_bulletins_id_seq'::regclass);


--
-- Name: tts_jobs id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_jobs ALTER COLUMN id SET DEFAULT nextval('public.tts_jobs_id_seq'::regclass);


--
-- Name: tts_scripts id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_scripts ALTER COLUMN id SET DEFAULT nextval('public.tts_scripts_id_seq'::regclass);


--
-- Name: tts_voices id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_voices ALTER COLUMN id SET DEFAULT nextval('public.tts_voices_id_seq'::regclass);


--
-- Name: user_favorites id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_favorites ALTER COLUMN id SET DEFAULT nextval('public.user_favorites_id_seq'::regclass);


--
-- Name: user_list_items id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_list_items ALTER COLUMN id SET DEFAULT nextval('public.user_list_items_id_seq'::regclass);


--
-- Name: user_lists id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_lists ALTER COLUMN id SET DEFAULT nextval('public.user_lists_id_seq'::regclass);


--
-- Name: user_saved_searches id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_saved_searches ALTER COLUMN id SET DEFAULT nextval('public.user_saved_searches_id_seq'::regclass);


--
-- Name: user_search_tags id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_search_tags ALTER COLUMN id SET DEFAULT nextval('public.user_search_tags_id_seq'::regclass);


--
-- Name: users id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users ALTER COLUMN id SET DEFAULT nextval('public.users_id_seq'::regclass);


--
-- Name: usuarios id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usuarios ALTER COLUMN id SET DEFAULT nextval('public.usuarios_id_seq'::regclass);


--
-- Name: video_parrillas id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.video_parrillas ALTER COLUMN id SET DEFAULT nextval('public.video_parrillas_id_seq'::regclass);


--
-- Name: videos id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.videos ALTER COLUMN id SET DEFAULT nextval('public.videos_id_seq'::regclass);


--
-- Name: related_state related_state_pkey; Type: CONSTRAINT; Schema: analytics; Owner: -
--

ALTER TABLE ONLY analytics.related_state
    ADD CONSTRAINT related_state_pkey PRIMARY KEY (traduccion_id, model);


--
-- Name: feature_flags feature_flags_pkey; Type: CONSTRAINT; Schema: app; Owner: -
--

ALTER TABLE ONLY app.feature_flags
    ADD CONSTRAINT feature_flags_pkey PRIMARY KEY (key);


--
-- Name: jobs jobs_job_type_idempotency_key_key; Type: CONSTRAINT; Schema: orchestration; Owner: -
--

ALTER TABLE ONLY orchestration.jobs
    ADD CONSTRAINT jobs_job_type_idempotency_key_key UNIQUE (job_type, idempotency_key);


--
-- Name: jobs jobs_pkey; Type: CONSTRAINT; Schema: orchestration; Owner: -
--

ALTER TABLE ONLY orchestration.jobs
    ADD CONSTRAINT jobs_pkey PRIMARY KEY (id);


--
-- Name: alertas alertas_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.alertas
    ADD CONSTRAINT alertas_pkey PRIMARY KEY (id);


--
-- Name: alertas alertas_valor_tipo_periodo_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.alertas
    ADD CONSTRAINT alertas_valor_tipo_periodo_key UNIQUE (valor, tipo, periodo);


--
-- Name: categorias categorias_nombre_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.categorias
    ADD CONSTRAINT categorias_nombre_key UNIQUE (nombre);


--
-- Name: categorias categorias_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.categorias
    ADD CONSTRAINT categorias_pkey PRIMARY KEY (id);


--
-- Name: categorias categorias_slug_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.categorias
    ADD CONSTRAINT categorias_slug_key UNIQUE (slug);


--
-- Name: config config_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.config
    ADD CONSTRAINT config_pkey PRIMARY KEY (key);


--
-- Name: continentes continentes_code_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.continentes
    ADD CONSTRAINT continentes_code_key UNIQUE (code);


--
-- Name: continentes continentes_nombre_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.continentes
    ADD CONSTRAINT continentes_nombre_key UNIQUE (nombre);


--
-- Name: continentes continentes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.continentes
    ADD CONSTRAINT continentes_pkey PRIMARY KEY (id);


--
-- Name: entity_aliases entity_aliases_alias_tipo_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entity_aliases
    ADD CONSTRAINT entity_aliases_alias_tipo_key UNIQUE (alias, tipo);


--
-- Name: entity_aliases entity_aliases_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entity_aliases
    ADD CONSTRAINT entity_aliases_pkey PRIMARY KEY (id);


--
-- Name: entity_blocklist entity_blocklist_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entity_blocklist
    ADD CONSTRAINT entity_blocklist_pkey PRIMARY KEY (id);


--
-- Name: entity_blocklist entity_blocklist_tipo_valor_lower_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entity_blocklist
    ADD CONSTRAINT entity_blocklist_tipo_valor_lower_key UNIQUE (tipo, valor_lower);


--
-- Name: entity_cooccurrences entity_cooccurrences_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entity_cooccurrences
    ADD CONSTRAINT entity_cooccurrences_pkey PRIMARY KEY (id);


--
-- Name: entity_cooccurrences entity_cooccurrences_tag1_id_tag2_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entity_cooccurrences
    ADD CONSTRAINT entity_cooccurrences_tag1_id_tag2_id_key UNIQUE (tag1_id, tag2_id);


--
-- Name: entity_images entity_images_entity_name_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entity_images
    ADD CONSTRAINT entity_images_entity_name_key UNIQUE (entity_name);


--
-- Name: entity_images entity_images_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entity_images
    ADD CONSTRAINT entity_images_pkey PRIMARY KEY (id);


--
-- Name: entity_stats entity_stats_entity_type_canonical_name_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entity_stats
    ADD CONSTRAINT entity_stats_entity_type_canonical_name_key UNIQUE (entity_type, canonical_name);


--
-- Name: entity_stats entity_stats_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entity_stats
    ADD CONSTRAINT entity_stats_pkey PRIMARY KEY (id);


--
-- Name: event_clusters event_clusters_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.event_clusters
    ADD CONSTRAINT event_clusters_pkey PRIMARY KEY (id);


--
-- Name: eventos_noticias eventos_noticias_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.eventos_noticias
    ADD CONSTRAINT eventos_noticias_pkey PRIMARY KEY (id);


--
-- Name: eventos eventos_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.eventos
    ADD CONSTRAINT eventos_pkey PRIMARY KEY (id);


--
-- Name: favoritos favoritos_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.favoritos
    ADD CONSTRAINT favoritos_pkey PRIMARY KEY (id);


--
-- Name: favoritos favoritos_user_id_noticia_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.favoritos
    ADD CONSTRAINT favoritos_user_id_noticia_id_key UNIQUE (user_id, noticia_id);


--
-- Name: feed_stats feed_stats_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.feed_stats
    ADD CONSTRAINT feed_stats_pkey PRIMARY KEY (fuente_nombre);


--
-- Name: feeds_pending feeds_pending_feed_url_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.feeds_pending
    ADD CONSTRAINT feeds_pending_feed_url_key UNIQUE (feed_url);


--
-- Name: feeds_pending feeds_pending_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.feeds_pending
    ADD CONSTRAINT feeds_pending_pkey PRIMARY KEY (id);


--
-- Name: feeds feeds_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.feeds
    ADD CONSTRAINT feeds_pkey PRIMARY KEY (id);


--
-- Name: feeds feeds_url_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.feeds
    ADD CONSTRAINT feeds_url_key UNIQUE (url);


--
-- Name: fuentes_url fuentes_url_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.fuentes_url
    ADD CONSTRAINT fuentes_url_pkey PRIMARY KEY (id);


--
-- Name: fuentes_url fuentes_url_url_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.fuentes_url
    ADD CONSTRAINT fuentes_url_url_key UNIQUE (url);


--
-- Name: idiomas_disponibles idiomas_disponibles_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.idiomas_disponibles
    ADD CONSTRAINT idiomas_disponibles_pkey PRIMARY KEY (codigo);


--
-- Name: news_topics news_topics_noticia_id_topic_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.news_topics
    ADD CONSTRAINT news_topics_noticia_id_topic_id_key UNIQUE (noticia_id, topic_id);


--
-- Name: news_topics news_topics_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.news_topics
    ADD CONSTRAINT news_topics_pkey PRIMARY KEY (id);


--
-- Name: noticia_clusters noticia_clusters_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.noticia_clusters
    ADD CONSTRAINT noticia_clusters_pkey PRIMARY KEY (noticia_id, cluster_id);


--
-- Name: noticias_enrich_log noticias_enrich_log_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.noticias_enrich_log
    ADD CONSTRAINT noticias_enrich_log_pkey PRIMARY KEY (noticia_id);


--
-- Name: noticias noticias_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.noticias
    ADD CONSTRAINT noticias_pkey PRIMARY KEY (id);


--
-- Name: noticias noticias_url_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.noticias
    ADD CONSTRAINT noticias_url_key UNIQUE (url);


--
-- Name: paises paises_iso2_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.paises
    ADD CONSTRAINT paises_iso2_key UNIQUE (iso2);


--
-- Name: paises paises_iso3_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.paises
    ADD CONSTRAINT paises_iso3_key UNIQUE (iso3);


--
-- Name: paises paises_nombre_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.paises
    ADD CONSTRAINT paises_nombre_key UNIQUE (nombre);


--
-- Name: paises paises_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.paises
    ADD CONSTRAINT paises_pkey PRIMARY KEY (id);


--
-- Name: related_noticias related_noticias_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.related_noticias
    ADD CONSTRAINT related_noticias_pkey PRIMARY KEY (id);


--
-- Name: remote_workers remote_workers_api_key_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.remote_workers
    ADD CONSTRAINT remote_workers_api_key_key UNIQUE (api_key);


--
-- Name: remote_workers remote_workers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.remote_workers
    ADD CONSTRAINT remote_workers_pkey PRIMARY KEY (id);


--
-- Name: search_history search_history_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.search_history
    ADD CONSTRAINT search_history_pkey PRIMARY KEY (id);


--
-- Name: system_state system_state_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.system_state
    ADD CONSTRAINT system_state_pkey PRIMARY KEY (id);


--
-- Name: tags_noticia tags_noticia_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tags_noticia
    ADD CONSTRAINT tags_noticia_pkey PRIMARY KEY (id);


--
-- Name: tags_noticia tags_noticia_tag_id_noticia_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tags_noticia
    ADD CONSTRAINT tags_noticia_tag_id_noticia_id_key UNIQUE (tag_id, noticia_id);


--
-- Name: tags tags_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tags
    ADD CONSTRAINT tags_pkey PRIMARY KEY (id);


--
-- Name: tags tags_valor_tipo_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tags
    ADD CONSTRAINT tags_valor_tipo_key UNIQUE (valor, tipo);


--
-- Name: topics topics_nombre_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.topics
    ADD CONSTRAINT topics_nombre_key UNIQUE (nombre);


--
-- Name: topics topics_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.topics
    ADD CONSTRAINT topics_pkey PRIMARY KEY (id);


--
-- Name: traduccion_embeddings traduccion_embeddings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.traduccion_embeddings
    ADD CONSTRAINT traduccion_embeddings_pkey PRIMARY KEY (id);


--
-- Name: traduccion_embeddings traduccion_embeddings_traduccion_id_model_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.traduccion_embeddings
    ADD CONSTRAINT traduccion_embeddings_traduccion_id_model_key UNIQUE (traduccion_id, model);


--
-- Name: traducciones traducciones_noticia_id_lang_to_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.traducciones
    ADD CONSTRAINT traducciones_noticia_id_lang_to_key UNIQUE (noticia_id, lang_to);


--
-- Name: traducciones traducciones_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.traducciones
    ADD CONSTRAINT traducciones_pkey PRIMARY KEY (id);


--
-- Name: traducciones_target traducciones_target_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.traducciones_target
    ADD CONSTRAINT traducciones_target_pkey PRIMARY KEY (noticia_id, lang_to);


--
-- Name: translation_stats translation_stats_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.translation_stats
    ADD CONSTRAINT translation_stats_pkey PRIMARY KEY (id);


--
-- Name: tts_audios tts_audios_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_audios
    ADD CONSTRAINT tts_audios_pkey PRIMARY KEY (id);


--
-- Name: tts_bulletin_items tts_bulletin_items_bulletin_id_position_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_bulletin_items
    ADD CONSTRAINT tts_bulletin_items_bulletin_id_position_key UNIQUE (bulletin_id, "position");


--
-- Name: tts_bulletin_items tts_bulletin_items_bulletin_id_script_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_bulletin_items
    ADD CONSTRAINT tts_bulletin_items_bulletin_id_script_id_key UNIQUE (bulletin_id, script_id);


--
-- Name: tts_bulletin_items tts_bulletin_items_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_bulletin_items
    ADD CONSTRAINT tts_bulletin_items_pkey PRIMARY KEY (id);


--
-- Name: tts_bulletins tts_bulletins_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_bulletins
    ADD CONSTRAINT tts_bulletins_pkey PRIMARY KEY (id);


--
-- Name: tts_jobs tts_jobs_idempotency_key_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_jobs
    ADD CONSTRAINT tts_jobs_idempotency_key_key UNIQUE (idempotency_key);


--
-- Name: tts_jobs tts_jobs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_jobs
    ADD CONSTRAINT tts_jobs_pkey PRIMARY KEY (id);


--
-- Name: tts_scripts tts_scripts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_scripts
    ADD CONSTRAINT tts_scripts_pkey PRIMARY KEY (id);


--
-- Name: tts_voices tts_voices_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_voices
    ADD CONSTRAINT tts_voices_pkey PRIMARY KEY (id);


--
-- Name: tts_voices tts_voices_slug_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_voices
    ADD CONSTRAINT tts_voices_slug_key UNIQUE (slug);


--
-- Name: user_favorites user_favorites_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_favorites
    ADD CONSTRAINT user_favorites_pkey PRIMARY KEY (id);


--
-- Name: user_favorites user_favorites_user_id_noticia_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_favorites
    ADD CONSTRAINT user_favorites_user_id_noticia_id_key UNIQUE (user_id, noticia_id);


--
-- Name: user_list_items user_list_items_list_id_noticia_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_list_items
    ADD CONSTRAINT user_list_items_list_id_noticia_id_key UNIQUE (list_id, noticia_id);


--
-- Name: user_list_items user_list_items_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_list_items
    ADD CONSTRAINT user_list_items_pkey PRIMARY KEY (id);


--
-- Name: user_lists user_lists_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_lists
    ADD CONSTRAINT user_lists_pkey PRIMARY KEY (id);


--
-- Name: user_saved_searches user_saved_searches_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_saved_searches
    ADD CONSTRAINT user_saved_searches_pkey PRIMARY KEY (id);


--
-- Name: user_search_tags user_search_tags_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_search_tags
    ADD CONSTRAINT user_search_tags_pkey PRIMARY KEY (id);


--
-- Name: user_search_tags user_search_tags_user_id_term_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_search_tags
    ADD CONSTRAINT user_search_tags_user_id_term_key UNIQUE (user_id, term);


--
-- Name: users users_email_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_email_key UNIQUE (email);


--
-- Name: users users_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (id);


--
-- Name: users users_username_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_username_key UNIQUE (username);


--
-- Name: usuarios usuarios_email_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usuarios
    ADD CONSTRAINT usuarios_email_key UNIQUE (email);


--
-- Name: usuarios usuarios_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usuarios
    ADD CONSTRAINT usuarios_pkey PRIMARY KEY (id);


--
-- Name: usuarios usuarios_username_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usuarios
    ADD CONSTRAINT usuarios_username_key UNIQUE (username);


--
-- Name: video_parrillas video_parrillas_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.video_parrillas
    ADD CONSTRAINT video_parrillas_pkey PRIMARY KEY (id);


--
-- Name: videos videos_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.videos
    ADD CONSTRAINT videos_pkey PRIMARY KEY (id);


--
-- Name: videos videos_url_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.videos
    ADD CONSTRAINT videos_url_key UNIQUE (url);


--
-- Name: jobs_expired_lease_idx; Type: INDEX; Schema: orchestration; Owner: -
--

CREATE INDEX jobs_expired_lease_idx ON orchestration.jobs USING btree (lease_until, id) WHERE (status = 'running'::text);


--
-- Name: jobs_ready_idx; Type: INDEX; Schema: orchestration; Owner: -
--

CREATE INDEX jobs_ready_idx ON orchestration.jobs USING btree (job_type, priority DESC, run_after, id) WHERE (status = ANY (ARRAY['pending'::text, 'retry'::text]));


--
-- Name: jobs_type_status_idx; Type: INDEX; Schema: orchestration; Owner: -
--

CREATE INDEX jobs_type_status_idx ON orchestration.jobs USING btree (job_type, status);


--
-- Name: idx_alertas_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_alertas_status ON public.alertas USING btree (status);


--
-- Name: idx_alertas_valor_tipo_periodo; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_alertas_valor_tipo_periodo ON public.alertas USING btree (valor, tipo, periodo);


--
-- Name: idx_categorias_slug; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_categorias_slug ON public.categorias USING btree (slug);


--
-- Name: idx_continentes_code; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_continentes_code ON public.continentes USING btree (code);


--
-- Name: idx_coocc_count; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_coocc_count ON public.entity_cooccurrences USING btree (co_count DESC);


--
-- Name: idx_coocc_tag1; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_coocc_tag1 ON public.entity_cooccurrences USING btree (tag1_id);


--
-- Name: idx_coocc_tag2; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_coocc_tag2 ON public.entity_cooccurrences USING btree (tag2_id);


--
-- Name: idx_entity_aliases_alias_tipo; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_entity_aliases_alias_tipo ON public.entity_aliases USING btree (alias, tipo);


--
-- Name: idx_entity_aliases_canonical; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_entity_aliases_canonical ON public.entity_aliases USING btree (lower((canonical_name)::text));


--
-- Name: idx_entity_blocklist_tipo; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_entity_blocklist_tipo ON public.entity_blocklist USING btree (tipo);


--
-- Name: idx_entity_stats_name; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_entity_stats_name ON public.entity_stats USING btree (entity_type, canonical_name);


--
-- Name: idx_entity_stats_type_count; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_entity_stats_type_count ON public.entity_stats USING btree (entity_type, count DESC);


--
-- Name: idx_event_clusters_fecha_inicio; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_event_clusters_fecha_inicio ON public.event_clusters USING btree (fecha_inicio DESC);


--
-- Name: idx_event_clusters_hash; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_event_clusters_hash ON public.event_clusters USING btree (cluster_hash);


--
-- Name: idx_event_clusters_importancia; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_event_clusters_importancia ON public.event_clusters USING btree (importancia);


--
-- Name: idx_event_clusters_popularidad; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_event_clusters_popularidad ON public.event_clusters USING btree (popularidad DESC);


--
-- Name: idx_event_clusters_vector; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_event_clusters_vector ON public.event_clusters USING hnsw (embedding_vector public.vector_cosine_ops);


--
-- Name: idx_eventos_fecha; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_eventos_fecha ON public.eventos USING btree (fecha DESC NULLS LAST);


--
-- Name: idx_eventos_noticias_evento; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_eventos_noticias_evento ON public.eventos_noticias USING btree (evento_id);


--
-- Name: idx_eventos_noticias_noticia; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_eventos_noticias_noticia ON public.eventos_noticias USING btree (noticia_id);


--
-- Name: idx_eventos_noticias_traduccion; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_eventos_noticias_traduccion ON public.eventos_noticias USING btree (traduccion_id);


--
-- Name: idx_favoritos_noticia; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_favoritos_noticia ON public.favoritos USING btree (noticia_id);


--
-- Name: idx_favoritos_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_favoritos_user ON public.favoritos USING btree (user_id);


--
-- Name: idx_favoritos_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_favoritos_user_id ON public.favoritos USING btree (user_id);


--
-- Name: idx_feeds_activo; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_feeds_activo ON public.feeds USING btree (activo);


--
-- Name: idx_feeds_activo_fallos; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_feeds_activo_fallos ON public.feeds USING btree (activo, fallos);


--
-- Name: idx_feeds_categoria_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_feeds_categoria_id ON public.feeds USING btree (categoria_id);


--
-- Name: idx_feeds_fuente_url; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_feeds_fuente_url ON public.feeds USING btree (fuente_url_id);


--
-- Name: idx_feeds_pais_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_feeds_pais_id ON public.feeds USING btree (pais_id);


--
-- Name: idx_feeds_pending_fuente; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_feeds_pending_fuente ON public.feeds_pending USING btree (fuente_url_id);


--
-- Name: idx_feeds_pending_reviewed; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_feeds_pending_reviewed ON public.feeds_pending USING btree (reviewed, approved);


--
-- Name: idx_feeds_traducido; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_feeds_traducido ON public.feeds USING btree (nombre) WHERE (traducido = true);


--
-- Name: idx_fuentes_url_active_healthy; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_fuentes_url_active_healthy ON public.fuentes_url USING btree (active, is_healthy) WHERE ((active = true) AND (is_healthy = false));


--
-- Name: idx_fuentes_url_inactive_for_reactivation; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_fuentes_url_inactive_for_reactivation ON public.fuentes_url USING btree (last_check NULLS FIRST) WHERE (active = false);


--
-- Name: idx_news_topics_confidence; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_news_topics_confidence ON public.news_topics USING btree (confidence DESC);


--
-- Name: idx_news_topics_topic_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_news_topics_topic_id ON public.news_topics USING btree (topic_id);


--
-- Name: idx_noticia_clusters_cluster_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_noticia_clusters_cluster_id ON public.noticia_clusters USING btree (cluster_id);


--
-- Name: idx_noticia_clusters_noticia_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_noticia_clusters_noticia_id ON public.noticia_clusters USING btree (noticia_id);


--
-- Name: idx_noticia_clusters_similitud; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_noticia_clusters_similitud ON public.noticia_clusters USING btree (similitud DESC);


--
-- Name: idx_noticias_categoria; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_noticias_categoria ON public.noticias USING btree (categoria_id);


--
-- Name: idx_noticias_categoria_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_noticias_categoria_id ON public.noticias USING btree (categoria_id);


--
-- Name: idx_noticias_cleaned_null; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_noticias_cleaned_null ON public.noticias USING btree (id) WHERE (cleaned_at IS NULL);


--
-- Name: idx_noticias_contenido; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_noticias_contenido ON public.noticias USING gin (to_tsvector('spanish'::regconfig, COALESCE(contenido, ''::text)));


--
-- Name: idx_noticias_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_noticias_created_at ON public.noticias USING btree (created_at DESC);


--
-- Name: idx_noticias_enrich_pending; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_noticias_enrich_pending ON public.noticias USING btree (created_at DESC) WHERE (contenido IS NULL);


--
-- Name: idx_noticias_fecha; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_noticias_fecha ON public.noticias USING btree (fecha);


--
-- Name: idx_noticias_fecha_pais_categoria; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_noticias_fecha_pais_categoria ON public.noticias USING btree (fecha DESC, pais_id, categoria_id);


--
-- Name: idx_noticias_feed_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_noticias_feed_id ON public.noticias USING btree (feed_id);


--
-- Name: idx_noticias_fuente_nombre; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_noticias_fuente_nombre ON public.noticias USING btree (fuente_nombre);


--
-- Name: idx_noticias_lang; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_noticias_lang ON public.noticias USING btree (lang) WHERE ((lang IS NOT NULL) AND (lang <> ''::text));


--
-- Name: idx_noticias_lang_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_noticias_lang_created ON public.noticias USING btree (lang, created_at) WHERE ((lang IS NOT NULL) AND (lang <> ''::text));


--
-- Name: idx_noticias_pais; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_noticias_pais ON public.noticias USING btree (pais_id);


--
-- Name: idx_noticias_pais_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_noticias_pais_id ON public.noticias USING btree (pais_id);


--
-- Name: idx_noticias_trad_elegibles; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_noticias_trad_elegibles ON public.noticias USING btree (created_at DESC) WHERE ((lang IS NOT NULL) AND (lang <> 'es'::text));


--
-- Name: idx_noticias_updated_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_noticias_updated_at ON public.noticias USING btree (updated_at DESC);


--
-- Name: idx_paises_iso2; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_paises_iso2 ON public.paises USING btree (iso2);


--
-- Name: idx_paises_iso3; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_paises_iso3 ON public.paises USING btree (iso3);


--
-- Name: idx_related_by_relatedid; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_related_by_relatedid ON public.related_noticias USING btree (related_id);


--
-- Name: idx_related_by_tr; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_related_by_tr ON public.related_noticias USING btree (traduccion_id);


--
-- Name: idx_related_tr_pair; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_related_tr_pair ON public.related_noticias USING btree (traduccion_id, related_traduccion_id);


--
-- Name: idx_remote_workers_api_key; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_remote_workers_api_key ON public.remote_workers USING btree (api_key);


--
-- Name: idx_remote_workers_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_remote_workers_status ON public.remote_workers USING btree (status);


--
-- Name: idx_saved_searches_last_used; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_saved_searches_last_used ON public.user_saved_searches USING btree (last_used DESC);


--
-- Name: idx_search_history_query; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_search_history_query ON public.search_history USING btree (query);


--
-- Name: idx_search_history_user_date; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_search_history_user_date ON public.search_history USING btree (user_id, searched_at DESC);


--
-- Name: idx_search_history_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_search_history_user_id ON public.search_history USING btree (user_id);


--
-- Name: idx_tags_apellido; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tags_apellido ON public.tags USING btree (apellido) WHERE (apellido IS NOT NULL);


--
-- Name: idx_tags_last_mentioned; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tags_last_mentioned ON public.tags USING btree (last_mentioned_at DESC);


--
-- Name: idx_tags_noticia_noticia_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tags_noticia_noticia_id ON public.tags_noticia USING btree (noticia_id);


--
-- Name: idx_tags_noticia_noticia_id_tag_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tags_noticia_noticia_id_tag_id ON public.tags_noticia USING btree (noticia_id, tag_id);


--
-- Name: idx_tags_noticia_tag; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tags_noticia_tag ON public.tags_noticia USING btree (tag_id);


--
-- Name: idx_tags_noticia_traduccion; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tags_noticia_traduccion ON public.tags_noticia USING btree (traduccion_id);


--
-- Name: idx_tags_noticia_traduccion_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tags_noticia_traduccion_id ON public.tags_noticia USING btree (traduccion_id);


--
-- Name: idx_tags_noticia_trid; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tags_noticia_trid ON public.tags_noticia USING btree (traduccion_id);


--
-- Name: idx_tags_recent_cnt_30d; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tags_recent_cnt_30d ON public.tags USING btree (recent_cnt_30d DESC);


--
-- Name: idx_tags_tipo; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tags_tipo ON public.tags USING btree (tipo);


--
-- Name: idx_tags_valor; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tags_valor ON public.tags USING btree (valor);


--
-- Name: idx_tags_valor_lower; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tags_valor_lower ON public.tags USING btree (lower((valor)::text));


--
-- Name: idx_tags_valor_tipo; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tags_valor_tipo ON public.tags USING btree (valor, tipo);


--
-- Name: idx_tags_valor_tipo_apellido; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tags_valor_tipo_apellido ON public.tags USING btree (valor, tipo, apellido);


--
-- Name: idx_tr_emb_model; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tr_emb_model ON public.traduccion_embeddings USING btree (model);


--
-- Name: idx_tr_emb_noticia_lookup; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tr_emb_noticia_lookup ON public.traduccion_embeddings USING btree (noticia_id, model) WHERE ((noticia_id IS NOT NULL) AND (traduccion_id IS NULL));


--
-- Name: idx_tr_emb_noticia_model; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_tr_emb_noticia_model ON public.traduccion_embeddings USING btree (noticia_id, model) WHERE (noticia_id IS NOT NULL);


--
-- Name: idx_tr_emb_traduccion_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tr_emb_traduccion_id ON public.traduccion_embeddings USING btree (traduccion_id);


--
-- Name: idx_tr_emb_vector_hnsw; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tr_emb_vector_hnsw ON public.traduccion_embeddings USING hnsw (embedding_vector public.vector_cosine_ops) WITH (m='16', ef_construction='64');


--
-- Name: idx_traducciones_assigned_timeout; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_traducciones_assigned_timeout ON public.traducciones USING btree (assigned_at) WHERE (((status)::text = 'assigned'::text) AND (assigned_at IS NOT NULL));


--
-- Name: idx_traducciones_contenido_trad; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_traducciones_contenido_trad ON public.traducciones USING btree (contenido_trad) WHERE (contenido_trad IS NOT NULL);


--
-- Name: idx_traducciones_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_traducciones_created_at ON public.traducciones USING btree (created_at);


--
-- Name: idx_traducciones_done_incompletas; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_traducciones_done_incompletas ON public.traducciones USING btree (lang_to) WHERE (((status)::text = 'done'::text) AND ((titulo_trad IS NULL) OR (resumen_trad IS NULL) OR (contenido_trad IS NULL)));


--
-- Name: idx_traducciones_done_lang_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_traducciones_done_lang_id ON public.traducciones USING btree (lang_to, id) WHERE ((status)::text = 'done'::text);


--
-- Name: idx_traducciones_evento; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_traducciones_evento ON public.traducciones USING btree (evento_id);


--
-- Name: idx_traducciones_evento_fecha; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_traducciones_evento_fecha ON public.traducciones USING btree (evento_id, noticia_id);


--
-- Name: idx_traducciones_noticia_id_lang_to; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_traducciones_noticia_id_lang_to ON public.traducciones USING btree (noticia_id, lang_to);


--
-- Name: idx_traducciones_noticia_lang_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_traducciones_noticia_lang_status ON public.traducciones USING btree (noticia_id, lang_to, status);


--
-- Name: idx_traducciones_pending_worker; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_traducciones_pending_worker ON public.traducciones USING btree (lang_to, status, worker_id) WHERE (((status)::text = 'pending'::text) AND (worker_id IS NULL));


--
-- Name: idx_traducciones_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_traducciones_status ON public.traducciones USING btree (status);


--
-- Name: idx_traducciones_status_partial_done; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_traducciones_status_partial_done ON public.traducciones USING btree (status) WHERE ((status)::text = 'done'::text);


--
-- Name: idx_traducciones_status_partial_pending; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_traducciones_status_partial_pending ON public.traducciones USING btree (status) WHERE ((status)::text = 'pending'::text);


--
-- Name: idx_traducciones_status_retry; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_traducciones_status_retry ON public.traducciones USING btree (status, retry_count) WHERE ((status)::text = 'pending'::text);


--
-- Name: idx_traducciones_target_lang_to; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_traducciones_target_lang_to ON public.traducciones_target USING btree (lang_to);


--
-- Name: idx_traducciones_target_noticia_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_traducciones_target_noticia_id ON public.traducciones_target USING btree (noticia_id);


--
-- Name: idx_trans_stats_date; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_trans_stats_date ON public.translation_stats USING btree (created_at);


--
-- Name: idx_trans_stats_lang; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_trans_stats_lang ON public.translation_stats USING btree (lang_to);


--
-- Name: idx_tts_audios_job; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tts_audios_job ON public.tts_audios USING btree (job_id);


--
-- Name: idx_tts_audios_script; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tts_audios_script ON public.tts_audios USING btree (script_id);


--
-- Name: idx_tts_audios_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tts_audios_status ON public.tts_audios USING btree (status);


--
-- Name: idx_tts_bulletin_items_bulletin; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tts_bulletin_items_bulletin ON public.tts_bulletin_items USING btree (bulletin_id);


--
-- Name: idx_tts_bulletin_items_script; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tts_bulletin_items_script ON public.tts_bulletin_items USING btree (script_id);


--
-- Name: idx_tts_bulletins_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tts_bulletins_created_at ON public.tts_bulletins USING btree (created_at DESC);


--
-- Name: idx_tts_bulletins_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tts_bulletins_status ON public.tts_bulletins USING btree (status);


--
-- Name: idx_tts_jobs_script; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tts_jobs_script ON public.tts_jobs USING btree (script_id);


--
-- Name: idx_tts_jobs_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tts_jobs_status ON public.tts_jobs USING btree (status);


--
-- Name: idx_tts_scripts_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tts_scripts_created_at ON public.tts_scripts USING btree (created_at DESC);


--
-- Name: idx_tts_scripts_noticia; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tts_scripts_noticia ON public.tts_scripts USING btree (noticia_id);


--
-- Name: idx_tts_scripts_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tts_scripts_status ON public.tts_scripts USING btree (status);


--
-- Name: idx_tts_voices_engine; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tts_voices_engine ON public.tts_voices USING btree (engine);


--
-- Name: idx_user_search_tags_user_count; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_user_search_tags_user_count ON public.user_search_tags USING btree (user_id, count DESC, last_used DESC);


--
-- Name: idx_users_email; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_users_email ON public.users USING btree (email);


--
-- Name: idx_users_plan; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_users_plan ON public.users USING btree (plan);


--
-- Name: idx_users_subscription_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_users_subscription_status ON public.users USING btree (subscription_status);


--
-- Name: idx_users_username; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_users_username ON public.users USING btree (username);


--
-- Name: idx_usuarios_active; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_usuarios_active ON public.usuarios USING btree (is_active) WHERE (is_active = true);


--
-- Name: idx_usuarios_email; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_usuarios_email ON public.usuarios USING btree (email);


--
-- Name: idx_usuarios_username; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_usuarios_username ON public.usuarios USING btree (username);


--
-- Name: noticias_search_vector_es_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX noticias_search_vector_es_idx ON public.noticias USING gin (search_vector_es);


--
-- Name: noticias_tsv_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX noticias_tsv_idx ON public.noticias USING gin (tsv);


--
-- Name: traducciones_search_composite_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX traducciones_search_composite_idx ON public.traducciones USING btree (lang_to, status) WHERE (search_vector_es IS NOT NULL);


--
-- Name: traducciones_search_vector_es_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX traducciones_search_vector_es_idx ON public.traducciones USING gin (search_vector_es);


--
-- Name: traducciones_to_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX traducciones_to_idx ON public.traducciones USING btree (lang_to);


--
-- Name: jobs jobs_touch_updated_at; Type: TRIGGER; Schema: orchestration; Owner: -
--

CREATE TRIGGER jobs_touch_updated_at BEFORE UPDATE ON orchestration.jobs FOR EACH ROW EXECUTE FUNCTION orchestration.touch_updated_at();


--
-- Name: noticias search_vector_es_update_noticias; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER search_vector_es_update_noticias BEFORE INSERT OR UPDATE ON public.noticias FOR EACH ROW EXECUTE FUNCTION public.noticias_search_vector_es_trigger();


--
-- Name: traducciones search_vector_es_update_traducciones; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER search_vector_es_update_traducciones BEFORE INSERT OR UPDATE ON public.traducciones FOR EACH ROW EXECUTE FUNCTION public.traducciones_search_vector_es_trigger();


--
-- Name: noticias trigger_update_feed_stats; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trigger_update_feed_stats AFTER INSERT OR DELETE ON public.noticias FOR EACH ROW EXECUTE FUNCTION public.update_feed_stats();


--
-- Name: usuarios trigger_update_usuario_timestamp; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trigger_update_usuario_timestamp BEFORE UPDATE ON public.usuarios FOR EACH ROW EXECUTE FUNCTION public.update_usuario_timestamp();


--
-- Name: noticias tsvectorupdate; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER tsvectorupdate BEFORE INSERT OR UPDATE ON public.noticias FOR EACH ROW EXECUTE FUNCTION public.noticias_tsv_trigger();


--
-- Name: event_clusters update_event_clusters_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER update_event_clusters_updated_at BEFORE UPDATE ON public.event_clusters FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();


--
-- Name: noticias update_noticias_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER update_noticias_updated_at BEFORE UPDATE ON public.noticias FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();


--
-- Name: related_state related_state_traduccion_id_fkey; Type: FK CONSTRAINT; Schema: analytics; Owner: -
--

ALTER TABLE ONLY analytics.related_state
    ADD CONSTRAINT related_state_traduccion_id_fkey FOREIGN KEY (traduccion_id) REFERENCES public.traducciones(id) ON DELETE CASCADE;


--
-- Name: entity_cooccurrences entity_cooccurrences_tag1_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entity_cooccurrences
    ADD CONSTRAINT entity_cooccurrences_tag1_id_fkey FOREIGN KEY (tag1_id) REFERENCES public.tags(id) ON DELETE CASCADE;


--
-- Name: entity_cooccurrences entity_cooccurrences_tag2_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entity_cooccurrences
    ADD CONSTRAINT entity_cooccurrences_tag2_id_fkey FOREIGN KEY (tag2_id) REFERENCES public.tags(id) ON DELETE CASCADE;


--
-- Name: eventos_noticias eventos_noticias_evento_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.eventos_noticias
    ADD CONSTRAINT eventos_noticias_evento_id_fkey FOREIGN KEY (evento_id) REFERENCES public.eventos(id) ON DELETE CASCADE;


--
-- Name: eventos_noticias eventos_noticias_noticia_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.eventos_noticias
    ADD CONSTRAINT eventos_noticias_noticia_id_fkey FOREIGN KEY (noticia_id) REFERENCES public.noticias(id) ON DELETE CASCADE;


--
-- Name: eventos_noticias eventos_noticias_traduccion_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.eventos_noticias
    ADD CONSTRAINT eventos_noticias_traduccion_id_fkey FOREIGN KEY (traduccion_id) REFERENCES public.traducciones(id) ON DELETE CASCADE;


--
-- Name: eventos eventos_pais_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.eventos
    ADD CONSTRAINT eventos_pais_id_fkey FOREIGN KEY (pais_id) REFERENCES public.paises(id) ON DELETE SET NULL;


--
-- Name: favoritos favoritos_noticia_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.favoritos
    ADD CONSTRAINT favoritos_noticia_id_fkey FOREIGN KEY (noticia_id) REFERENCES public.noticias(id) ON DELETE CASCADE;


--
-- Name: favoritos favoritos_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.favoritos
    ADD CONSTRAINT favoritos_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: feeds feeds_categoria_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.feeds
    ADD CONSTRAINT feeds_categoria_id_fkey FOREIGN KEY (categoria_id) REFERENCES public.categorias(id) ON DELETE SET NULL;


--
-- Name: feeds feeds_fuente_url_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.feeds
    ADD CONSTRAINT feeds_fuente_url_id_fkey FOREIGN KEY (fuente_url_id) REFERENCES public.fuentes_url(id) ON DELETE SET NULL;


--
-- Name: feeds feeds_pais_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.feeds
    ADD CONSTRAINT feeds_pais_id_fkey FOREIGN KEY (pais_id) REFERENCES public.paises(id) ON DELETE SET NULL;


--
-- Name: feeds_pending feeds_pending_categoria_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.feeds_pending
    ADD CONSTRAINT feeds_pending_categoria_id_fkey FOREIGN KEY (categoria_id) REFERENCES public.categorias(id);


--
-- Name: feeds_pending feeds_pending_detected_country_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.feeds_pending
    ADD CONSTRAINT feeds_pending_detected_country_id_fkey FOREIGN KEY (detected_country_id) REFERENCES public.paises(id);


--
-- Name: feeds_pending feeds_pending_fuente_url_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.feeds_pending
    ADD CONSTRAINT feeds_pending_fuente_url_id_fkey FOREIGN KEY (fuente_url_id) REFERENCES public.fuentes_url(id) ON DELETE CASCADE;


--
-- Name: feeds_pending feeds_pending_pais_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.feeds_pending
    ADD CONSTRAINT feeds_pending_pais_id_fkey FOREIGN KEY (pais_id) REFERENCES public.paises(id);


--
-- Name: feeds_pending feeds_pending_suggested_categoria_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.feeds_pending
    ADD CONSTRAINT feeds_pending_suggested_categoria_id_fkey FOREIGN KEY (suggested_categoria_id) REFERENCES public.categorias(id);


--
-- Name: fuentes_url fuentes_url_categoria_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.fuentes_url
    ADD CONSTRAINT fuentes_url_categoria_id_fkey FOREIGN KEY (categoria_id) REFERENCES public.categorias(id) ON DELETE SET NULL;


--
-- Name: fuentes_url fuentes_url_pais_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.fuentes_url
    ADD CONSTRAINT fuentes_url_pais_id_fkey FOREIGN KEY (pais_id) REFERENCES public.paises(id) ON DELETE SET NULL;


--
-- Name: news_topics news_topics_noticia_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.news_topics
    ADD CONSTRAINT news_topics_noticia_id_fkey FOREIGN KEY (noticia_id) REFERENCES public.noticias(id) ON DELETE CASCADE;


--
-- Name: news_topics news_topics_topic_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.news_topics
    ADD CONSTRAINT news_topics_topic_id_fkey FOREIGN KEY (topic_id) REFERENCES public.topics(id) ON DELETE CASCADE;


--
-- Name: noticia_clusters noticia_clusters_cluster_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.noticia_clusters
    ADD CONSTRAINT noticia_clusters_cluster_id_fkey FOREIGN KEY (cluster_id) REFERENCES public.event_clusters(id) ON DELETE CASCADE;


--
-- Name: noticia_clusters noticia_clusters_noticia_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.noticia_clusters
    ADD CONSTRAINT noticia_clusters_noticia_id_fkey FOREIGN KEY (noticia_id) REFERENCES public.noticias(id) ON DELETE CASCADE;


--
-- Name: noticias noticias_categoria_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.noticias
    ADD CONSTRAINT noticias_categoria_id_fkey FOREIGN KEY (categoria_id) REFERENCES public.categorias(id) ON DELETE SET NULL;


--
-- Name: noticias_enrich_log noticias_enrich_log_noticia_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.noticias_enrich_log
    ADD CONSTRAINT noticias_enrich_log_noticia_id_fkey FOREIGN KEY (noticia_id) REFERENCES public.noticias(id) ON DELETE CASCADE;


--
-- Name: noticias noticias_feed_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.noticias
    ADD CONSTRAINT noticias_feed_id_fkey FOREIGN KEY (feed_id) REFERENCES public.feeds(id) ON DELETE CASCADE;


--
-- Name: noticias noticias_pais_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.noticias
    ADD CONSTRAINT noticias_pais_id_fkey FOREIGN KEY (pais_id) REFERENCES public.paises(id) ON DELETE SET NULL;


--
-- Name: paises paises_continente_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.paises
    ADD CONSTRAINT paises_continente_id_fkey FOREIGN KEY (continente_id) REFERENCES public.continentes(id) ON DELETE SET NULL;


--
-- Name: related_noticias related_noticias_noticia_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.related_noticias
    ADD CONSTRAINT related_noticias_noticia_id_fkey FOREIGN KEY (noticia_id) REFERENCES public.noticias(id) ON DELETE CASCADE;


--
-- Name: related_noticias related_noticias_related_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.related_noticias
    ADD CONSTRAINT related_noticias_related_id_fkey FOREIGN KEY (related_id) REFERENCES public.noticias(id) ON DELETE CASCADE;


--
-- Name: related_noticias related_noticias_related_traduccion_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.related_noticias
    ADD CONSTRAINT related_noticias_related_traduccion_id_fkey FOREIGN KEY (related_traduccion_id) REFERENCES public.traducciones(id) ON DELETE CASCADE;


--
-- Name: related_noticias related_noticias_traduccion_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.related_noticias
    ADD CONSTRAINT related_noticias_traduccion_id_fkey FOREIGN KEY (traduccion_id) REFERENCES public.traducciones(id) ON DELETE CASCADE;


--
-- Name: search_history search_history_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.search_history
    ADD CONSTRAINT search_history_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: tags_noticia tags_noticia_noticia_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tags_noticia
    ADD CONSTRAINT tags_noticia_noticia_id_fkey FOREIGN KEY (noticia_id) REFERENCES public.noticias(id) ON DELETE CASCADE;


--
-- Name: tags_noticia tags_noticia_tag_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tags_noticia
    ADD CONSTRAINT tags_noticia_tag_id_fkey FOREIGN KEY (tag_id) REFERENCES public.tags(id) ON DELETE CASCADE;


--
-- Name: tags_noticia tags_noticia_traduccion_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tags_noticia
    ADD CONSTRAINT tags_noticia_traduccion_id_fkey FOREIGN KEY (traduccion_id) REFERENCES public.traducciones(id) ON DELETE CASCADE;


--
-- Name: traduccion_embeddings traduccion_embeddings_noticia_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.traduccion_embeddings
    ADD CONSTRAINT traduccion_embeddings_noticia_id_fkey FOREIGN KEY (noticia_id) REFERENCES public.noticias(id) ON DELETE CASCADE;


--
-- Name: traduccion_embeddings traduccion_embeddings_traduccion_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.traduccion_embeddings
    ADD CONSTRAINT traduccion_embeddings_traduccion_id_fkey FOREIGN KEY (traduccion_id) REFERENCES public.traducciones(id) ON DELETE CASCADE;


--
-- Name: traducciones traducciones_evento_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.traducciones
    ADD CONSTRAINT traducciones_evento_id_fkey FOREIGN KEY (evento_id) REFERENCES public.eventos(id);


--
-- Name: traducciones traducciones_lang_to_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.traducciones
    ADD CONSTRAINT traducciones_lang_to_fkey FOREIGN KEY (lang_to) REFERENCES public.idiomas_disponibles(codigo);


--
-- Name: traducciones traducciones_noticia_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.traducciones
    ADD CONSTRAINT traducciones_noticia_id_fkey FOREIGN KEY (noticia_id) REFERENCES public.noticias(id) ON DELETE CASCADE;


--
-- Name: traducciones_target traducciones_target_lang_to_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.traducciones_target
    ADD CONSTRAINT traducciones_target_lang_to_fkey FOREIGN KEY (lang_to) REFERENCES public.idiomas_disponibles(codigo);


--
-- Name: traducciones_target traducciones_target_noticia_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.traducciones_target
    ADD CONSTRAINT traducciones_target_noticia_id_fkey FOREIGN KEY (noticia_id) REFERENCES public.noticias(id) ON DELETE CASCADE;


--
-- Name: traducciones traducciones_worker_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.traducciones
    ADD CONSTRAINT traducciones_worker_id_fkey FOREIGN KEY (worker_id) REFERENCES public.remote_workers(id);


--
-- Name: tts_audios tts_audios_approved_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_audios
    ADD CONSTRAINT tts_audios_approved_by_fkey FOREIGN KEY (approved_by) REFERENCES public.users(id) ON DELETE SET NULL;


--
-- Name: tts_audios tts_audios_job_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_audios
    ADD CONSTRAINT tts_audios_job_id_fkey FOREIGN KEY (job_id) REFERENCES public.tts_jobs(id) ON DELETE CASCADE;


--
-- Name: tts_audios tts_audios_script_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_audios
    ADD CONSTRAINT tts_audios_script_id_fkey FOREIGN KEY (script_id) REFERENCES public.tts_scripts(id) ON DELETE CASCADE;


--
-- Name: tts_audios tts_audios_voice_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_audios
    ADD CONSTRAINT tts_audios_voice_id_fkey FOREIGN KEY (voice_id) REFERENCES public.tts_voices(id) ON DELETE SET NULL;


--
-- Name: tts_bulletin_items tts_bulletin_items_audio_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_bulletin_items
    ADD CONSTRAINT tts_bulletin_items_audio_id_fkey FOREIGN KEY (audio_id) REFERENCES public.tts_audios(id) ON DELETE SET NULL;


--
-- Name: tts_bulletin_items tts_bulletin_items_bulletin_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_bulletin_items
    ADD CONSTRAINT tts_bulletin_items_bulletin_id_fkey FOREIGN KEY (bulletin_id) REFERENCES public.tts_bulletins(id) ON DELETE CASCADE;


--
-- Name: tts_bulletin_items tts_bulletin_items_script_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_bulletin_items
    ADD CONSTRAINT tts_bulletin_items_script_id_fkey FOREIGN KEY (script_id) REFERENCES public.tts_scripts(id) ON DELETE CASCADE;


--
-- Name: tts_bulletins tts_bulletins_approved_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_bulletins
    ADD CONSTRAINT tts_bulletins_approved_by_fkey FOREIGN KEY (approved_by) REFERENCES public.users(id) ON DELETE SET NULL;


--
-- Name: tts_bulletins tts_bulletins_created_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_bulletins
    ADD CONSTRAINT tts_bulletins_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.users(id) ON DELETE SET NULL;


--
-- Name: tts_bulletins tts_bulletins_voice_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_bulletins
    ADD CONSTRAINT tts_bulletins_voice_id_fkey FOREIGN KEY (voice_id) REFERENCES public.tts_voices(id) ON DELETE SET NULL;


--
-- Name: tts_jobs tts_jobs_script_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_jobs
    ADD CONSTRAINT tts_jobs_script_id_fkey FOREIGN KEY (script_id) REFERENCES public.tts_scripts(id) ON DELETE CASCADE;


--
-- Name: tts_jobs tts_jobs_voice_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_jobs
    ADD CONSTRAINT tts_jobs_voice_id_fkey FOREIGN KEY (voice_id) REFERENCES public.tts_voices(id) ON DELETE SET NULL;


--
-- Name: tts_scripts tts_scripts_approved_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_scripts
    ADD CONSTRAINT tts_scripts_approved_by_fkey FOREIGN KEY (approved_by) REFERENCES public.users(id) ON DELETE SET NULL;


--
-- Name: tts_scripts tts_scripts_created_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_scripts
    ADD CONSTRAINT tts_scripts_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.users(id) ON DELETE SET NULL;


--
-- Name: tts_scripts tts_scripts_noticia_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_scripts
    ADD CONSTRAINT tts_scripts_noticia_id_fkey FOREIGN KEY (noticia_id) REFERENCES public.noticias(id) ON DELETE CASCADE;


--
-- Name: tts_scripts tts_scripts_translation_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tts_scripts
    ADD CONSTRAINT tts_scripts_translation_id_fkey FOREIGN KEY (translation_id) REFERENCES public.traducciones(id) ON DELETE SET NULL;


--
-- Name: user_favorites user_favorites_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_favorites
    ADD CONSTRAINT user_favorites_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: user_list_items user_list_items_list_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_list_items
    ADD CONSTRAINT user_list_items_list_id_fkey FOREIGN KEY (list_id) REFERENCES public.user_lists(id) ON DELETE CASCADE;


--
-- Name: user_lists user_lists_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_lists
    ADD CONSTRAINT user_lists_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: user_saved_searches user_saved_searches_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_saved_searches
    ADD CONSTRAINT user_saved_searches_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: user_search_tags user_search_tags_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.user_search_tags
    ADD CONSTRAINT user_search_tags_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Metadatos del esquema (una sola fila; sin historial de migraciones)
--

CREATE TABLE app.schema (
    id boolean PRIMARY KEY DEFAULT true CHECK (id),
    version text NOT NULL,
    applied_at timestamp with time zone NOT NULL DEFAULT now(),
    sha256 text
);

COMMENT ON TABLE app.schema IS 'Version y hash del schema.sql aplicado; una sola fila.';

INSERT INTO app.schema (version) VALUES ('1.0.0');


--
-- PostgreSQL database dump complete
--

\unrestrict NImdaowBrjUxhWtvsmFsILvzW5hQoPbGtRbRmDAACl2r0pQIIbNcG3MIljRQbDo

