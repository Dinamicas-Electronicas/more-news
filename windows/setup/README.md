# Instalador nativo (F3)

`more-news-setup.exe` es la ventana de instalación: logo centrado, fondo en capas
azul/verde pastel, bienvenida, lista de los 8 pasos y una tarjeta que explica
qué está haciendo cada paso, con los mensajes del motor en vivo y la barra de
progreso. No usa PowerShell: ejecuta `more-newsctl.exe install --progress-json` en un
proceso hijo.

El icono, la versión y el manifiesto `requireAdministrator` se incrustan desde
`setup.rc` + `setup.manifest`; sin ese recurso el ejecutable no pide UAC.

## Compilar

```powershell
.\windows\setup\build.ps1 -OutDir .\dist\windows\setup `
  -MoreNewsCtl .\dist\windows\payload-desktop\bin\more-newsctl.exe
```

Genera en `dist\windows\setup\`:

- `more-news-setup.exe` (requiere administrador)
- `more-newsctl.exe`
- `more-news-logo.png`
- `more-news.ico`

## Distribución

El ejecutable busca el payload en `payload\` junto a él:

```
more-news-setup.exe
more-newsctl.exe
more-news-logo.png
more-news.ico
payload\        (bin, pgsql, ai, database, webview2, MoreNews.exe…)
```

`payload` puede ser una carpeta real o un junction (`mklink /J`).

## Ejecutar

```powershell
.\more-news-setup.exe              # un solo ejecutable: desinstala y reinstala solo
```

Al abrirlo pide UAC una vez y **arranca la instalación sin pulsar nada**:
detiene y elimina los servicios, `C:\Program Files\MoreNews`, `C:\ProgramData\MoreNews`,
accesos y registro, y vuelve a instalar todo en `versions\<versión>` con el
junction `current`. No hay scripts ni pasos manuales.

Parámetros opcionales: `--payload DIR`, `--app-dir DIR`, `--data-dir DIR`.

## Instalación online

Si no hay carpeta `payload` junto al ejecutable, el instalador usa por defecto
`https://dl.dinamicaselectronicas.com/1.0.0`:

- descarga `payload-manifest.json`,
- baja cada ZIP con reanudación y verifica su SHA-256,
- los extrae y continúa con la instalación normal.

Se puede cambiar la base con `--online URL` (o el manifiesto completo si la URL
termina en `.json`). Los componentes se piden con `?v=<sha>` y el manifiesto con
`?ts=<epoch>` para que Cloudflare no sirva una versión antigua de caché.

Al terminar crea accesos directos (menú Inicio y escritorio) y la entrada de
desinstalación `HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall\MoreNews`.

## Desinstalar

`more-newsctl.exe uninstall --app-dir "C:\Program Files\MoreNews"` elimina servicios,
aplicación, datos, accesos directos y registro. Si se ejecuta desde la propia
instalación, se copia a `%TEMP%` para poder borrarse a sí mismo.

## Registro de la UI

Los eventos del motor y los errores se guardan en `setup.log`, junto al
instalador. Si falla, la ventana muestra la última línea de error y la ruta del
registro.

## Estado (2026-11-25)

- Instalación real verificada: 12 servicios, `/health`, `app.schema` 1.0.0,
  accesos directos y registro de desinstalación.
- El ejecutable pide UAC (`requireAdministrator`) y necesita credenciales de
  administrador; una sesión estándar no puede elevarse sola.
- `dist\windows\setup` es salida de build y no se versiona. En git están
  `main.cpp`, `build.ps1`, `setup.rc`, `setup.manifest` y este README.
- El instalador online empaquetado (`MoreNews-Setup-Online-*.exe`) es anterior a
  F2/F3: hay que regenerarlo con `windows\build-online.ps1`.
