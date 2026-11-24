-- RSS2 — Agregador multilingüe de noticias RSS
-- Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
-- SPDX-License-Identifier: MIT
--
-- F2.1 (SDD 12): recálculo de coocurrencias en SQL.
--
-- Sustituye la lógica de backend/cmd/cooccurrences (que ya existe como
-- funcion `refresh_all_entity_cooccurrences()` desde la migracion 55), pero
-- corrige su problema: hacia TRUNCATE + INSERT en dos sentencias, de modo que
-- entre ambas la tabla se veia VACIA (F0-11). TRUNCATE ademas toma
-- ACCESS EXCLUSIVE durante todo el recalculado.
--
-- Esta version usa DELETE + INSERT dentro de una funcion (una transaccion):
-- los lectores siguen viendo el snapshot anterior hasta el COMMIT y no se
-- bloquean. Se expone en el esquema analytics para el nuevo circuito.
--
-- No se activa sola: la llama el planificador SQL del backend solo si la flag
-- `sql_cooccurrences` esta encendida (ver backend/internal/sqljobs).

BEGIN;

CREATE SCHEMA IF NOT EXISTS analytics;

CREATE OR REPLACE FUNCTION analytics.refresh_entity_cooccurrences(
    p_days      integer DEFAULT 30,
    p_min_count integer DEFAULT 3
) RETURNS integer
LANGUAGE plpgsql AS $$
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

COMMENT ON FUNCTION analytics.refresh_entity_cooccurrences(integer, integer) IS
    'Recalcula entity_cooccurrences (ultimos N dias). DELETE+INSERT atomico: no deja la tabla vacia ni bloquea lectores.';

COMMIT;
