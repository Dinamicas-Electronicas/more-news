# rss2ctl — motor de instalación y control (F2)

`bin\rss2ctl.exe` es el sustituto Go de `install.ps1`, `migrate.ps1` y
`verify.ps1`. No invoca PowerShell.

## Comandos

```powershell
rss2ctl preflight [--app-dir DIR]
rss2ctl services list
rss2ctl services start|stop|restart RSS2Translator
rss2ctl cleanup [--app-dir DIR] [--dry-run]
rss2ctl db reset --yes [--env-file F] [--schema F] [--seed F]
rss2ctl db apply [--env-file F] [--schema F] [--seed F]
rss2ctl verify [--app-dir DIR] [--json]
rss2ctl stage --payload DIR --version 1.0.0 [--app-dir DIR]
```

- `db reset` borra y recrea la base y aplica `database/schema.sql` +
  `database/seed/core.sql`. Requiere `--yes`.
- `cleanup` termina solo procesos cuya imagen está bajo `--app-dir`
  (`postgres.exe`, `python.exe`, `RSS2.exe`, etc.).
- `stage` copia un payload a `versions\<versión>` y crea el junction `current`.
  Es la base de la instalación versionada que evita los bloqueos de DLL.
- `verify` comprueba `/health`, `app.schema` y cuántos servicios están
  `Running`.

## Pendiente de F2

El comando `install`/`uninstall` completo (initdb, `rss2.env`, servicios WinSW,
accesos directos y registro de desinstalación) se construye sobre estos
comandos. `stage` + `db` + `services` + `cleanup` ya están probados por
separado.
