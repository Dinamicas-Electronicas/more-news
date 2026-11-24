-- RSS2 — Agregador multilingüe de noticias RSS
-- Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
-- SPDX-License-Identifier: MIT
--
-- F2.2b (SDD 12): marca de "sin resultados" para related.
--
-- El worker usaba "no tener filas en related_noticias" como pendiente. Una
-- traduccion cuyos vecinos estan todos por debajo del umbral nunca inserta
-- filas, asi que se re-escanea en CADA pasada (cada 10-30 s por traduccion).
-- Con muchas noticias sin relacion eso es trabajo constante para nada.
--
-- Se anade una tabla auxiliar de estado (no se toca noticias ni traducciones:
-- un UPDATE alli refresca updated_at y reencola trabajo del scheduler) y la
-- funcion omite durante un tiempo de espera las que ya dieron 0 pares.
-- Pasado el cooldown se reintentan: pueden haber aparecido vecinos nuevos.

BEGIN;

CREATE TABLE IF NOT EXISTS analytics.related_state (
    traduccion_id   integer NOT NULL REFERENCES traducciones(id) ON DELETE CASCADE,
    model           text NOT NULL,
    last_attempt_at timestamptz NOT NULL DEFAULT now(),
    last_pairs      integer NOT NULL DEFAULT 0 CHECK (last_pairs >= 0),
    PRIMARY KEY (traduccion_id, model)
);

COMMENT ON TABLE analytics.related_state IS
    'Ultimo intento de calculo de related por traduccion y modelo. Evita re-escanear en bucle las que no tienen vecinos.';

-- La firma anterior (4 args) queda obsoleta: con la nueva de 5 y valores por
-- defecto en ambas, una llamada sin argumentos seria ambigua.
DROP FUNCTION IF EXISTS analytics.refresh_related_noticias(text, integer, integer, float8);

CREATE OR REPLACE FUNCTION analytics.refresh_related_noticias(
    p_model          text DEFAULT 'sentence-transformers/paraphrase-multilingual-MiniLM-L12-v2',
    p_limit          integer DEFAULT 200,
    p_topk           integer DEFAULT 10,
    p_min_score      float8 DEFAULT 0.0,
    p_empty_cooldown interval DEFAULT interval '7 days'
) RETURNS integer
LANGUAGE plpgsql AS $$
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

COMMENT ON FUNCTION analytics.refresh_related_noticias(text, integer, integer, float8, interval) IS
    'Calcula top-k de noticias relacionadas. Omite durante el cooldown las que ya dieron 0 pares y registra el intento en analytics.related_state.';

COMMIT;
