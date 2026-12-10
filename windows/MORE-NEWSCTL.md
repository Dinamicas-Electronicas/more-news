# more-newsctl — motor de instalación y control (F2)

`bin\more-newsctl.exe` es el sustituto Go de `install.ps1`, `migrate.ps1` y
`verify.ps1`. No invoca PowerShell.

## Comandos

```powershell
more-newsctl preflight [--app-dir DIR]
more-newsctl install --payload DIR [--version V] [--fresh] [--app-dir DIR] [--data-dir DIR]
more-newsctl install --in-place [--app-dir DIR] [--data-dir DIR]   # payload ya instalado (MSI)
more-newsctl services list
more-newsctl services start|stop|restart NOMBRE
more-newsctl cleanup [--app-dir DIR] [--dry-run]
more-newsctl db reset --yes [--env-file F] [--schema F] [--seed F]
more-newsctl db apply [--env-file F] [--schema F] [--seed F]
more-newsctl verify [--app-dir DIR] [--json]
more-newsctl stage --payload DIR --version 1.0.0 [--app-dir DIR]
more-newsctl uninstall [--keep-data] [--keep-app] [--app-dir DIR]
```

- `install --in-place` usa la aplicación ya presente en `--app-dir` (la que
  instala el MSI); no copia el payload ni crea el junction `current`. Conserva
  la contraseña de PostgreSQL y `SECRET_KEY` de `more-news.env` si ya existen.
  El MSI no lo ejecuta: lo lanza el servicio `MoreNewsBootstrap` en el primer
  arranque y, al terminar, lo deja en Manual.
- `uninstall --keep-app` detiene y elimina los servicios pero no borra el
  directorio de la aplicación (lo elimina el MSI); con `--keep-data` conserva
  `C:\ProgramData\MoreNews`.
- `install --fresh` borra datos previos, copia el payload a
  `versions\<versión>`, activa el junction `current`, genera `more-news.env`,
  inicializa PostgreSQL, aplica `database/schema.sql` + semilla, siembra
  `feeds.csv`, registra los servicios WinSW y espera `/health`.
- `db reset` borra y recrea la base y aplica el esquema monolítico. Requiere
  `--yes`.
- `cleanup` termina solo procesos cuya imagen está bajo `--app-dir`
  (`postgres.exe`, `python.exe`, `MoreNews.exe`, etc.).
- `stage` copia un payload a `versions\<versión>` y crea el junction `current`.
- `verify` comprueba `/health`, `app.schema` y cuántos servicios están
  `Running`.

## Probado (2026-11-25)

`more-newsctl install --fresh` completó una instalación desde cero sin PowerShell:

- esquema **1.0.0**, 56 tablas, sin `app.schema_migrations`;
- 12 topics, 182 tags, 7 feature flags (3 activas), 195 países;
- 1.655 feeds, 12/12 servicios `Running`, `/health` 200;
- `more-newsctl verify`: esquema 1.0.0 y 12 servicios.

F3 añadirá la UI nativa, los accesos directos y el registro de desinstalación.
