# Prueba del instalador en una VM Windows 11

Checklist para la primera ejecucion real del paquete. El objetivo de la ronda
1 es **que instale, arranque y sobreviva a un reinicio**; la IA completa se
prueba despues.

## 0. Preparar la VM

- Windows 11 x64, 4 vCPU / 8 GB RAM / 60 GB disco (el build completo pide ~15 GB
  libres y el AI pack ~5 GB).
- Instantanea/snapshot antes de empezar.
- Cuenta administrador.

Herramientas en la VM:

```powershell
winget install --id GoLang.Go -e
winget install --id OpenJS.NodeJS.LTS -e
winget install --id Git.Git -e
winget install --id JRSoftware.InnoSetup -e
winget install --id Microsoft.VisualStudio.2022.BuildTools -e --override "--wait --passive --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"
```

Comprobar: `go version` (1.26+), `node --version` (24+), `iscc /?`.

## 1. Build del nucleo (iteracion rapida, ~10 min)

```powershell
cd C:\more-news
.\windows\build.ps1 -CoreOnly -Version 1.0.0 -WithAI:$false
```

Debe terminar sin errores y dejar:

- `dist\windows\payload-core\bin\server.exe`
- `dist\windows\payload-core\pgsql\share\extension\vector.control`
- `dist\windows\payload-core\pgsql\lib\vector.dll`
- `dist\windows\payload-core\bin\winsw.exe`
- `dist\windows\MoreNews-Setup-Core-1.0.0.exe`

Para validar WIN-03, genera la variante de escritorio con la CAB fija y su
SHA-256 como indica el [README](README.md). En una instantánea limpia:

1. Instala la variante de escritorio y verifica que el acceso directo ejecuta `MoreNews.exe` como usuario normal.
2. Ejecuta `MoreNews.exe --smoke-test` y comprueba que termina con código `0`.
3. Abre More News, inicia sesión, visita un enlace externo y confirma que se abre en el navegador. Cierra More News, ábrelo y comprueba que el perfil conserva la sesión.
4. Descarga un WAV o una copia desde More News. Comprueba que el selector permite confirmar, cancelar y elegir una ruta con espacios y acentos.

## 2. Instalacion limpia

1. Ejecutar el `.exe` como administrador.
2. Al terminar debe abrir `http://127.0.0.1:8080`; si falla, el instalador
   muestra el codigo de error y la ruta de `install.log`.
3. Comprobar servicios (`services.msc`): `MoreNewsPostgres`, `MoreNewsServer`,
   `MoreNewsIngestor` y `More News{Scraper,Discovery,Topics,Wiki,EventClustering}` en
   **Running**. No debe haber ventanas de consola.
4. `verify.ps1`:

```powershell
powershell -File "C:\Program Files\MoreNews\verify.ps1" -AppDir "C:\Program Files\MoreNews"
```

Debe mostrar `NT AUTHORITY\NetworkService` como cuenta de cada servicio (no
`LocalSystem`). Repetirlo **sin elevacion** y comprobar que solo avisa de las
comprobaciones de base de datos omitidas, sin marcarlas como fallo (WIN-06).
Si algún servicio aparece como `LocalSystem`, revisar el aviso en
`%ProgramData%\MoreNews\logs\install.log`.

5. Espacio de la ventana/servicios: `Get-Service More News*` no debe abrir consolas.
   Registrar el primer usuario → debe ser administrador.
6. En `/feeds` debe haber ~1.655 feeds; esperar 5–10 min a las primeras noticias.
7. Probar: portada, búsqueda, abrir una noticia y el panel Admin → Workers
   (debe decir "Instalación nativa" y no ofrecer Start/Stop).
8. Con la red desconectada, abrir la app: debe cargar sin peticiones externas
   (no debe aparecer `fonts.googleapis.com` en la pestaña Red).

## 3. Persistencia

1. Reiniciar Windows.
2. Sin tocar nada, abrir `http://127.0.0.1:8080`: debe responder y los servicios
   deben seguir en Running.
3. Comprobar que las noticias siguen ahí (no se reinicializó la base).

## 4. Actualizacion

1. Construir `-Version 1.1.0`.
2. Instalar encima (sin desinstalar).
3. Comprobar: usuarios/noticias intactos, esquema con `app.schema` correcto y
   servicios arriba.

## 5. Backup / restore

1. Admin → Backup: descarga un `.sql`.
2. Admin → Restaurar con ese `.sql`: responde OK.
3. Si falla, revisar que `pg_dump.exe`/`psql.exe` se resuelven desde
   `pgsql\bin` (`PG_BIN_DIR` en `%ProgramData%\MoreNews\more-news.env`).

## 6. Desinstalacion

1. Desinstalar desde Aplicaciones instaladas.
2. Los servicios `More News*` deben desaparecer.
3. `%ProgramData%\MoreNews` debe seguir existiendo (datos conservados).
4. Reinstalar: los datos deben reutilizarse sin pedir nada.

## 7. AI pack (segunda ronda)

```powershell
powershell -File windows\build.ps1 -Version 1.1.0   # sin -WithAI:$false
```

Comprobar además:

- `MoreNewsLangdetect`, `MoreNewsNER`, `MoreNewsEmbeddings` en Running.
- `MoreNewsTranslator` en Running y `lang` de las noticias nuevas pasando a `es`
  en la base.
- `EMB_HOST`/`TTS_HOST` solo en `127.0.0.1` (`netstat -ano | findstr :6000`).

## 8. Recoger evidencias

Guardar y adjuntar:

```powershell
Copy-Item C:\ProgramData\MoreNews\logs -Destination C:\more-news-logs -Recurse
Get-Service More News* | Format-Table -AutoSize | Out-File C:\more-news-logs\services.txt
Get-Content C:\ProgramData\MoreNews\install-ok.txt
```

## Fallos esperados y donde mirar

| Sintoma | Donde mirar |
|---|---|
| Instalador aborta antes de la ventana final | `%ProgramData%\MoreNews\logs\install.log` |
| Servicio parado | `%ProgramData%\MoreNews\logs\<Servicio>.err.log` |
| `CREATE EXTENSION vector` falla | `pgsql\share\extension\vector.control` y `pgsql\lib\vector.dll` |
| 404/500 al abrir la app | `MoreNewsServer.err.log`; puerto 8080 ocupado |
| Backup 500 | `PG_BIN_DIR` y que exista `pgsql\bin\pg_dump.exe` |
| Sin noticias | feeds en `/feeds`, estado de `MoreNewsIngestor`, `RSS_POKE_INTERVAL_MIN` |
