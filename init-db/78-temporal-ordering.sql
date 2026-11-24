-- RSS2 — Agregador multilingüe de noticias RSS
-- Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
-- SPDX-License-Identifier: MIT
--
-- Columnas temporales que solo existian en migrations/100 y nunca llegaban a
-- una instalacion nueva (init-db no las creaba):
--   * user_saved_searches.last_used / use_count  -> GET /api/saved-searches 500
--   * tags.recent_cnt_* / last_mentioned_at      -> GET /api/entities
--                                                   ?sort_by=last_mentioned 500
-- Idempotente: se puede reaplicar sobre una base que ya las tenga.

BEGIN;

-- La tabla la crea el backend en su initDB(), DESPUES de las migraciones: en
-- una instalacion nueva hay que crearla aqui o los ALTER de abajo fallan con
-- "relation user_saved_searches does not exist". Misma definicion que
-- backend/cmd/server/main.go.
CREATE TABLE IF NOT EXISTS user_saved_searches (
    id SERIAL PRIMARY KEY,
    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    type VARCHAR(20) NOT NULL,
    label VARCHAR(255) NOT NULL,
    params JSONB NOT NULL,
    created_at TIMESTAMP DEFAULT NOW()
);

ALTER TABLE user_saved_searches ADD COLUMN IF NOT EXISTS last_used TIMESTAMP;
ALTER TABLE user_saved_searches ADD COLUMN IF NOT EXISTS use_count INTEGER DEFAULT 0;
CREATE INDEX IF NOT EXISTS idx_saved_searches_last_used ON user_saved_searches(last_used DESC);

ALTER TABLE tags ADD COLUMN IF NOT EXISTS recent_cnt_7d INTEGER DEFAULT 0;
ALTER TABLE tags ADD COLUMN IF NOT EXISTS recent_cnt_30d INTEGER DEFAULT 0;
ALTER TABLE tags ADD COLUMN IF NOT EXISTS last_mentioned_at TIMESTAMP;
CREATE INDEX IF NOT EXISTS idx_tags_last_mentioned ON tags(last_mentioned_at DESC);
CREATE INDEX IF NOT EXISTS idx_tags_recent_cnt_30d ON tags(recent_cnt_30d DESC);

COMMIT;
