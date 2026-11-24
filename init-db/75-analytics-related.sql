-- RSS2 — Agregador multilingüe de noticias RSS
-- Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
-- SPDX-License-Identifier: MIT
--
-- F2.2 (SDD 12): cálculo de related_noticias en SQL.
--
-- El worker backend/cmd/related ya hacia el scoring en SQL
-- (find_related_translations) y luego un INSERT por fila desde Go. Aqui se
-- hace todo en una sola sentencia: seleccionar las traducciones pendientes,
-- buscar sus top-k con pgvector e insertar de golpe.
--
-- Semantica preservada del worker:
--   - solo traducciones lang_to='es', status='done' y con embedding_vector;
--   - solo las que NO tienen ninguna fila en related_noticias (el worker
--     tampoco actualiza las ya calculadas);
--   - top-k con score > min_score y sin incluirse a si misma;
--   - ON CONFLICT actualiza el score si la fila ya existia.
--
-- No se activa sola: la llama internal/sqljobs solo si `sql_related` esta ON,
-- y el worker sigue activo hasta comparar resultados.

BEGIN;

-- Version canonica de la funcion que el worker creaba al arrancar
-- (backend/cmd/related/main.go:126). Mismo cuerpo a proposito: si cambia una,
-- debe cambiar la otra; el worker hace CREATE OR REPLACE con esta definicion.
CREATE OR REPLACE FUNCTION find_related_translations(
    query_embedding vector(384),
    match_count     int DEFAULT 10,
    match_threshold float DEFAULT 0.0,
    exclude_id      int DEFAULT NULL
) RETURNS TABLE (
    traduccion_id int,
    score         float
) AS $$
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
$$ LANGUAGE plpgsql STABLE;

CREATE SCHEMA IF NOT EXISTS analytics;

CREATE OR REPLACE FUNCTION analytics.refresh_related_noticias(
    p_model     text DEFAULT 'sentence-transformers/paraphrase-multilingual-MiniLM-L12-v2',
    p_limit     integer DEFAULT 200,
    p_topk      integer DEFAULT 10,
    p_min_score float8 DEFAULT 0.0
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
    )
    INSERT INTO related_noticias (traduccion_id, related_traduccion_id, score)
    SELECT traduccion_id, related_id, score
    FROM pairs
    ON CONFLICT (traduccion_id, related_traduccion_id)
    DO UPDATE SET score = EXCLUDED.score;

    GET DIAGNOSTICS v_count = ROW_COUNT;
    RETURN v_count;
END;
$$;

COMMENT ON FUNCTION analytics.refresh_related_noticias(text, integer, integer, float8) IS
    'Calcula top-k de noticias relacionadas para traducciones pendientes (una sentencia). Preserva la semantica del worker related.';

COMMIT;
