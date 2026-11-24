-- RSS2 — Agregador multilingüe de noticias RSS
-- Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
-- SPDX-License-Identifier: MIT
--
-- F1.3 (SDD 12): registro de migraciones aplicadas.
--
-- Motivo (F0-04): init-db/ solo se ejecuta en la PRIMERA inicializacion de
-- data/pgdata, migrations/ no tenia runner y no habia forma de saber que
-- ficheros estaban aplicados ni de detectar que uno se habia editado despues
-- de aplicarlo.
--
-- Uso:
--   make migrate-baseline   # una vez, en una base que ya tiene el esquema
--   make migrate            # aplica lo pendiente y lo registra
--   make migrate-status     # que falta / que cambio
--
-- Idempotente: se puede aplicar en base nueva (via init-db) y en existente.

BEGIN;

CREATE SCHEMA IF NOT EXISTS app;

CREATE TABLE IF NOT EXISTS app.schema_migrations (
    version    text PRIMARY KEY,                -- nombre del fichero sin .sql
    checksum   text NOT NULL,                   -- sha256 completo
    applied_at timestamptz NOT NULL DEFAULT now(),
    applied_by text NOT NULL DEFAULT current_user
);

COMMENT ON TABLE app.schema_migrations IS
    'Migraciones de init-db/ aplicadas. Una migracion ya aplicada NO se edita: se anade otra.';

-- Registra una migración. Si ya estaba con otro checksum, falla con un error
-- claro en vez de dejar el esquema divergir en silencio.
CREATE OR REPLACE FUNCTION app.record_migration(
    p_version  text,
    p_checksum text
) RETURNS text
LANGUAGE plpgsql AS $$
DECLARE
    v_existing text;
BEGIN
    SELECT checksum INTO v_existing
    FROM app.schema_migrations
    WHERE version = p_version;

    IF v_existing IS NULL THEN
        INSERT INTO app.schema_migrations (version, checksum)
        VALUES (p_version, p_checksum);
        RETURN 'recorded';
    END IF;

    IF v_existing <> p_checksum THEN
        RAISE EXCEPTION 'La migracion % ya estaba aplicada con otro checksum', p_version
            USING HINT = 'No edites una migracion aplicada: crea uno nuevo con el siguiente numero.';
    END IF;

    RETURN 'already';
END;
$$;

COMMIT;
