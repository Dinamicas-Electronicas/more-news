-- RSS2 — Agregador multilingüe de noticias RSS
-- Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
-- SPDX-License-Identifier: MIT
--
-- F2.3 (SDD 12): planificacion de traducciones en SQL.
--
-- Reproduce workers/translation_scheduler.py:
--   - ruta rapida: noticias con created_at dentro de la ventana;
--   - ruta de catch-up: noticias con updated_at dentro de la ventana (red de
--     seguridad para lo que langdetect etiqueta despues);
--   - un INSERT ... SELECT por idioma activo (LIMIT POR IDIOMA, igual que el
--     worker) y registro en traducciones_target;
--   - requeue de 'done' incompletas.
--
-- No sustituye al worker todavia: se ejecuta desde internal/sqljobs solo si
-- `sql_translation_scheduler` esta encendida. El worker y esta funcion no deben
-- estar activos a la vez sobre los mismos datos (el INSERT es idempotente, pero
-- se duplicaria el trabajo).

BEGIN;

CREATE OR REPLACE FUNCTION analytics.enqueue_translation_batch(
    p_window_col text DEFAULT 'created_at',
    p_window     interval DEFAULT interval '60 minutes',
    p_limit      integer DEFAULT 2000,
    p_langs      text[] DEFAULT NULL
) RETURNS TABLE (lang text, created integer)
LANGUAGE plpgsql AS $$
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
$$;

COMMENT ON FUNCTION analytics.enqueue_translation_batch(text, interval, integer, text[]) IS
    'Crea trabajos de traduccion para noticias de la ventana indicada, un INSERT por idioma activo con LIMIT por idioma (paridad con translation_scheduler.py).';

-- Requeue de traducciones 'done' incompletas (el translator solo toma
-- 'pending'; sin esto quedan atascadas para siempre).
CREATE OR REPLACE FUNCTION analytics.requeue_incomplete_translations(
    p_langs text[] DEFAULT NULL
) RETURNS integer
LANGUAGE plpgsql AS $$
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

COMMENT ON FUNCTION analytics.requeue_incomplete_translations(text[]) IS
    'Devuelve a pending las traducciones done incompletas (no las recoge nadie mas).';

COMMIT;
