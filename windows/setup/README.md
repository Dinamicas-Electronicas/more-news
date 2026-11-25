# Instalador nativo (F3)

`rss2-setup.exe` es la ventana de instalación: logo centrado, explicación de
RSS2, lista de los 8 pasos y barra de progreso. No usa PowerShell; ejecuta
`rss2ctl.exe install --progress-json`.

## Compilar

```powershell
.\windows\setup\build.ps1 -OutDir .\dist\windows\setup `
  -Rss2Ctl .\dist\windows\payload-desktop\bin\rss2ctl.exe
```

Genera en `dist\windows\setup\`:

- `rss2-setup.exe` (requiere administrador)
- `rss2ctl.exe`
- `rss2-logo.png`
- `rss2.ico`

## Ejecutar

```powershell
.\rss2-setup.exe --payload .\dist\windows\payload-desktop
.\rss2-setup.exe --payload ... --auto   # arranca la instalación sin pulsar
```

- `--payload` apunta a la carpeta con `bin/`, `pgsql/`, `ai/`, `database/`,
  `webview2/`, `RSS2.exe`, etc.
- Al terminar crea accesos directos (menú Inicio y escritorio) y el registro de
  desinstalación en `HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall\RSS2`.
- El motor instala en `C:\Program Files\RSS2\versions\<versión>` y activa el
  junction `current`.

## Pendiente

La prueba de instalación completa desde la ventana requiere aceptar el UAC
(la UI y `rss2ctl` se ejecutan elevados).
