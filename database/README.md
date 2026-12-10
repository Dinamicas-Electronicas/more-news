# Base de datos — esquema monolítico

`database/schema.sql` es la **única fuente de verdad** del esquema. Sustituye a
las 74 migraciones de `init-db/` y a los runners `migrate.ps1` /
`scripts/migrations.sh` (SDD 13, F1). La copia de las migraciones antiguas está
en `archive/2026-11-24-migrations/`.

## Aplicar en una base vacía

```bash
psql -h 127.0.0.1 -p 55432 -U morenews -d morenews -v ON_ERROR_STOP=1 -f database/schema.sql
psql -h 127.0.0.1 -p 55432 -U morenews -d morenews -v ON_ERROR_STOP=1 -f database/seed/core.sql
```

El instalador Windows (`windows/install.ps1`, y `more-newsctl` en F2) hace exactamente
esto. En Linux, `more-newsctl db apply` aplica `schema.sql` y `seed/core.sql`.

## Reglas

- No hay migraciones incrementales ni `app.schema_migrations`.
- `app.schema` guarda una fila con `version`, `applied_at` y `sha256`.
- Si `app.schema` no existe en una base con datos, el instalador se detiene:
  hay que desinstalar, borrar `C:\ProgramData\MoreNews` y volver a instalar.
- Cualquier cambio de esquema se hace en `schema.sql`; se valida en una base
  limpia y se actualiza `schema.version`/`app.schema`.
- `database/maintenance/` contiene SQL operativo que no forma parte del alta
  (por ejemplo, deduplicación de noticias).
- `database/seed/core.sql` contiene continentes, países, categorías, idiomas y
  la configuración inicial. Los feeds se siembran aparte desde `feeds.csv`.
