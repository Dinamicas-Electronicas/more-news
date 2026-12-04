# rss2ctl — motor de instalación y control (F2)

`bin\rss2ctl.exe` es el sustituto Go de `install.ps1`, `migrate.ps1` y
`verify.ps1`. No invoca PowerShell.

## Comandos

```powershell
rss2ctl preflight [--app-dir DIR]
rss2ctl install --payload DIR [--version V] [--fresh] [--app-dir DIR] [--data-dir DIR]
rss2ctl install --in-place [--app-dir DIR] [--data-dir DIR]   # payload ya instalado (MSI)
rss2ctl services list
rss2ctl services start|stop|restart NOMBRE
rss2ctl cleanup [--app-dir DIR] [--dry-run]
rss2ctl db reset --yes [--env-file F] [--schema F] [--seed F]
rss2ctl db apply [--env-file F] [--schema F] [--seed F]
rss2ctl verify [--app-dir DIR] [--json]
rss2ctl stage --payload DIR --version 1.0.0 [--app-dir DIR]
rss2ctl uninstall [--keep-data] [--keep-app] [--app-dir DIR]
```

- `install --in-place` usa la aplicación ya presente en `--app-dir` (la que
  instala el MSI); no copia el payload ni crea el junction `current`. Conserva
  la contraseña de PostgreSQL y `SECRET_KEY` de `rss2.env` si ya existen.
  El MSI no lo ejecuta: lo lanza el servicio `RSS2Bootstrap` en el primer
  arranque y, al terminar, lo deja en Manual.
- `uninstall --keep-app` detiene y elimina los servicios pero no borra el
  directorio de la aplicación (lo elimina el MSI); con `--keep-data` conserva
  `C:\ProgramData\RSS2`.
- `install --fresh` borra datos previos, copia el payload a
  `versions\<versión>`, activa el junction `current`, genera `rss2.env`,
  inicializa PostgreSQL, aplica `database/schema.sql` + semilla, siembra
  `feeds.csv`, registra los servicios WinSW y espera `/health`.
- `db reset` borra y recrea la base y aplica el esquema monolítico. Requiere
  `--yes`.
- `cleanup` termina solo procesos cuya imagen está bajo `--app-dir`
  (`postgres.exe`, `python.exe`, `RSS2.exe`, etc.).
- `stage` copia un payload a `versions\<versión>` y crea el junction `current`.
- `verify` comprueba `/health`, `app.schema` y cuántos servicios están
  `Running`.

## Probado (2026-11-25)

`rss2ctl install --fresh` completó una instalación desde cero sin PowerShell:

- esquema **1.0.0**, 56 tablas, sin `app.schema_migrations`;
- 12 topics, 182 tags, 7 feature flags (3 activas), 195 países;
- 1.655 feeds, 12/12 servicios `Running`, `/health` 200;
- `rss2ctl verify`: esquema 1.0.0 y 12 servicios.

F3 añadirá la UI nativa, los accesos directos y el registro de desinstalación.
