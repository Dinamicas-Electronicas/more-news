# More News 2.0 — Esquema monolítico, instalador nativo y agente de bandeja

**Estado**: F1 completada (2026-11-24). F2 completada y probada desde cero
(2026-11-25): `more-newsctl install` crea la instalación versionada, PostgreSQL,
esquema, semillas y 12 servicios sin PowerShell. F3 tiene la ventana nativa
compilada y revisada visualmente; falta la prueba de instalación completa desde
la UI (requiere aceptar el UAC).
**Sustituye**: `specs/11-windows-desktop/spec.md` §WIN-05 (migraciones) y la
parte de actualización incremental de §WIN-07. El resto de WIN sigue vigente.

## 1. Objetivo

Simplificar y cerrar la edición Windows con cuatro cambios de fondo:

1. **Una sola estructura de base de datos**: eliminar las 74 migraciones, el
   registro `app.schema_migrations` y los runners `migrate.ps1` /
   `scripts/migrations.sh`. Cada release se instala desde cero con un único
   `database/schema.sql`.
2. **Instalador nativo sin PowerShell**: toda la lógica de instalación,
   verificación, desinstalación y control de servicios pasa a un ejecutable Go
   (`more-newsctl.exe`). La interfaz es una ventana nativa con el logo grande y
   centrado, explicación de la aplicación y una lista de pasos con el paso
   actual y los que quedan.
3. **Reinstalación sin errores de DLL**: instalación versionada en
   `C:\Program Files\MoreNews\versions\<versión>` con un enlace `current`. Nunca se
   sobrescriben archivos de una versión en uso; los procesos huérfanos se
   detectan y se terminan antes de cambiar.
4. **Agente de bandeja**: icono persistente, notificación al cerrar la ventana,
   aviso de nuevas alertas y menú contextual para activar/desactivar IA,
   scraping, embeddings, traducción, ingesta y descubrimiento.

También se conserva y pule lo ya entregado: panel **System** con traducciones,
servicios, configuración de workers y GPU.

### F1 ejecutada (2026-11-24)

- Copia de las migraciones en `archive/2026-11-24-migrations/` (74 SQL +
  `migrate.ps1` + `migrations.sh` + `migrations/`).
- `database/schema.sql` generado de la base con las 74 migraciones aplicadas y
  validado en una base limpia: **56 tablas**, pgvector, `app.schema` 1.0.0.
- `database/seed/core.sql`: 6 continentes, 195 países, 15 categorías,
  12 idiomas y 3 claves de configuración.
- `make check-schema` contra `database/schema.sql`: sin deriva.
- Se retiraron `init-db/`, `migrations/`, `migrate.ps1` y
  `scripts/migrations.sh`; `install.ps1`, nativo, CI, Makefile y docs usan el
  esquema monolítico.
- Commit `efef7ed`.

### F2 ejecutada (2026-11-25)

- `backend/cmd/more-newsctl` compila y funciona en Windows:
  `preflight`, `install --fresh`, `services list/start/stop/restart`, `cleanup`,
  `db reset/apply`, `verify`, `stage` y `uninstall`.
- Probado `install --fresh` desde cero: esquema 1.0.0, sin migraciones,
  56 tablas, 12 topics, 182 tags, 7 flags (3 activas), 195 países,
  1.655 feeds, 12/12 servicios y `/health` 200.
- `windows/build.ps1` compila `bin/more-newsctl.exe`.
- Queda F3: UI nativa, accesos directos y registro de desinstalación.

### F3 ventana nativa (2026-11-25)

- `windows/setup/main.cpp`: ventana Win32/GDI+ de 900×724 con fondo pastel en
  capas, logo centrado a 180 px, bienvenida, los 8 pasos con estado, tarjeta
  explicativa del paso actual y barra de progreso. Doble búfer y
  `WS_CLIPCHILDREN`: sin parpadeos al cambiar de estado.
- `windows/setup/setup.rc` + `setup.manifest` incrustan icono, versión y
  `requireAdministrator`: sin el `.rc` el ejecutable no pedía UAC.
- Ejecuta `more-newsctl.exe install --progress-json` en un proceso hijo, lee los
  eventos JSON y muestra los mensajes del motor dosificados (650 ms) con
  tildes correctas.
- **Un solo ejecutable**: al abrirlo pide UAC y arranca la instalación sin
  pulsar nada; `install --fresh` elimina servicios, app, datos, accesos y
  registro, y reinstala todo.
- **Desinstalador integrado**: `uninstall.exe` con el mismo manifiesto se
  registra en `UninstallString`; se lanza desde Configuración → Aplicaciones.
  Enumera 12 servicios + aplicación, datos, accesos y registro, y los marca en
  verde uno a uno.
- Instalación real verificada (2026-11-25): 12 servicios, `/health`,
  `app.schema` 1.0.0, accesos y registro. `verify` y `db` usan `current\pgsql`.
- Corregido: el botón Cerrar quedaba deshabilitado al completar.

### Arranque de la app de escritorio (2026-11-25)

- `windows/desktop/main.cpp` muestra una pantalla de carga nativa (GDI)
  mientras arranca WebView2: 4 pasos con checks, tiempo transcurrido y barra
  que avanza. Sustituye la ventana en blanco de ~30 s.
- Reintenta el servicio local hasta 120 s en vez de fallar al instante.
- La app permanece oculta (`put_IsVisible(FALSE)`) hasta que la SPA tiene
  contenido en `#root`; entonces se oculta la pantalla de carga.
- `--profile DIR` permite aislar el perfil de WebView2 en pruebas.

### Distribución online (2026-11-25)

- Componentes publicados en Cloudflare R2 (bucket `more-news`, jurisdicción EU) y
  servidos por `https://dl.dinamicaselectronicas.com/1.0.0`.
- `more-newsctl install --online URL` descarga el manifiesto, baja los ZIP con
  reanudación, verifica SHA-256, los extrae en `versions\<v>` y sigue con la
  instalación normal. El instalador sin `payload` usa esa URL por defecto.
- Manifiesto y componentes se piden con `?ts=`/`?v=<sha>` para evitar que
  Cloudflare sirva una versión vieja desde caché.
- La caché de descarga (`ProgramData\MoreNews\cache`) se elimina tras extraer.

### F5 agente de bandeja y tema claro (2026-11-25)

- `MoreNews.exe` añade un icono persistente con `Shell_NotifyIcon` (icono ID 1).
- Cerrar la ventana pide confirmación, oculta la ventana y muestra un globo:
  "La traducción y el procesamiento de noticias están operativos. Pulsa el
  icono para configurar."
- Menú contextual: Abrir More News, Panel System (workers), Alertas,
  Notificaciones, Detener servicios y salir (UAC + `more-newsctl services stop-all`)
  y Salir dejando los servicios.
- `GET /api/agent/alerts` (solo loopback) devuelve `count`, `latest_id` y
  `latest`; el agente sondea cada 60 s y avisa con un globo de las nuevas.
- Alta de primera vez: una sola pantalla para poner la contraseña de
  administrador (usuario `admin`, correo `admin@more-news.local`).
- Tema claro con tonos pastel en Tailwind/CSS; se eliminan las scanlines y se
  fuerza `color-scheme: light`.

## 2. Problemas observados (línea base)

| Evidencia | Problema |
|---|---|
| `init-db/` con 74 archivos numerados + `73-schema-migrations.sql` | Complejidad de migraciones para un producto que instala cada release de cero. |
| `windows/migrate.ps1`, `scripts/migrations.sh`, `make migrate*` | Tres caminos distintos para el mismo esquema; `verify.ps1` depende de contar 74 migraciones. |
| Instalador actual con `install.ps1`, `bootstrap.ps1`, `run-install.ps1` | La instalación depende de PowerShell; aparecen consolas y el progreso no es una lista de pasos clara. |
| Reinstalación sobre una instalación en marcha | `pgsql\lib\libcrypto-3-x64.dll` queda bloqueada por un `postgres.exe` huérfano; Inno muestra “reintentar/ignorar” y el usuario tiene que saltárselo. |
| Página *Information* del Setup | El logo aparece pequeño en la esquina; el usuario pide logo centrado y mucho mayor. |
| No hay agente | Al cerrar la ventana no queda icono ni aviso; no hay notificaciones de alertas ni toggles rápidos. |
| `alertas.status = 'nueva'` ya existe | Se puede contar alertas nuevas sin cambiar el esquema; falta el canal de notificación. |

## 3. Arquitectura objetivo

### 3.1 Esquema monolítico

```
database/
  schema.sql          # estructura completa, única fuente de verdad
  seed/
    core.sql          # países, categorías, idiomas, configuración
    feeds.csv         # semilla de feeds
  schema.version      # versión y SHA-256 del schema.sql (diagnóstico)
```

- `schema.sql` se genera del esquema real actual con `pg_dump --schema-only`
  (sin `app.schema_migrations`) más `CREATE EXTENSION vector`, propietarios,
  comentarios, funciones, triggers, índices y vistas. Se valida aplicándolo a
  una base vacía y comparando con `check-schema`.
- Se crea una tabla mínima `app.schema` de **una fila** con `version`,
  `applied_at` y `sha256`. No guarda historial ni checksums por archivo; solo
  sirve para diagnóstico y para rechazar una base de otra versión.
- El instalador **siempre** parte de cero: para el servicio PostgreSQL, crea
  una base nueva `morenews`, aplica `schema.sql` y `seed/`. Si ya existe una base,
  el instalador pide confirmación para borrarla; el valor por defecto es
  borrar (política “cada release de cero”).
- Se eliminan `init-db/*.sql`, `windows/migrate.ps1`, `scripts/migrations.sh`,
  `make migrate`, `make migrate-status`, `make migrate-baseline` y las
  referencias a `app.schema_migrations`.
- nativo: el entrypoint aplica `schema.sql` + `seed/` en un volumen vacío. No
  hay runner incremental.
- Desarrollo: cualquier cambio de esquema se hace en `schema.sql`; se reinicia
  la base de desarrollo. `make check-schema` compara la base viva con
  `schema.sql`.
- La importación de datos de una instalación anterior deja de ser parte del
  instalador. Si se necesita, es un flujo aparte de `pg_dump`/`pg_restore`
  lógico, nunca copiando `PGDATA`.

### 3.2 Instalador nativo (sin PowerShell)

Dos ejecutables, ambos compilados en el build:

| Pieza | Responsabilidad |
|---|---|
| `more-news-setup.exe` (C++/Win32 + GDI+) | Ventana de instalación: logo, explicación, selección de componentes, lista de pasos, progreso, errores y enlaces al log. |
| `more-newsctl.exe` (Go) | Motor: comprobaciones, descarga, SHA-256, extracción, limpieza de procesos, base de datos, servicios, accesos directos, registro de desinstalación, verificación y desinstalación. |

- La UI lanza `more-newsctl.exe --progress-json` (extraído a `%TEMP%` o embebido) y
  lee eventos JSON por `stdout`/tubería: `{step, state, message, bytes, total,
  percent, log}`.
- **Cero `powershell.exe`** en instalación, desinstalación, control de
  servicios, agente y verificación. `more-newsctl` usa la API de Windows (SCM,
  Toolhelp32, Registry, IShellLink, WinHTTP) y `psql.exe` solo para aplicar
  `schema.sql` y sembrar.
- El control de servicios del panel System ya usa SCM desde Go; se reutiliza en
  `more-newsctl` y en el agente.
- Se elimina Inno Setup del camino de producción. El registro en *Aplicaciones
  instaladas*, los accesos directos y el desinstalador los crea `more-newsctl` /
  `more-news-setup`. Inno puede quedarse solo como herramienta histórica de build,
  no se distribuye.
- El instalador conserva las variantes online (manifiesto + SHA-256) y offline
  (payload embebido). La UI muestra tamaños de descarga e instalados.

### 3.3 Instalación versionada y bloqueo de DLL

```
C:\Program Files\MoreNews\
  current\                  -> junction a versions\1.2.3
  versions\1.2.2\           (en uso hasta el cambio)
  versions\1.2.3\           (nueva)
```

- Los servicios apuntan a `current\bin\...`; al instalar se detienen, se crea
  la versión nueva, se cambia el junction y se arrancan.
- Nunca se reemplaza un archivo de una versión en ejecución. Si un
  `postgres.exe`, `python.exe`, `MoreNews.exe` o `msedgewebview2.exe` con ruta bajo
  `versions\` sigue vivo, `more-newsctl` lo enumera por ruta de imagen y lo termina;
  después reintenta el cambio. Si el bloqueo persiste, la versión anterior se
  elimina al siguiente arranque (no hay diálogo de “ignorar”).
- La desinstalación detiene servicios, termina procesos con ruta bajo
  `C:\Program Files\MoreNews`, elimina todas las versiones y el junction.
- El desinstalador pregunta si borrar datos; por política de release, el
  instalador normal borra `C:\ProgramData\MoreNews` y crea una base nueva.

### 3.4 Interfaz de instalación y pasos

Ventana de ~900×620, tema claro/oscuro, logo centrado de 320–360 px:

1. **Bienvenida y requisitos** — logo grande centrado, qué es More News, cómo
   funciona (ingesta → idioma/NER/embeddings → traducción → topics/clustering →
   búsqueda/alertas), requisitos y qué se va a instalar.
2. **Componentes** — IA base, traductor, TTS (si está), tamaños de descarga e
   instalados, espacio necesario.
3. **Descarga** — archivo actual, tamaño, descargado, velocidad, porcentaje y
   SHA-256; total restante.
4. **Verificación y extracción** — archivo y progreso.
5. **Base de datos** — creación, `schema.sql`, semilla.
6. **Servicios** — registro y arranque de los 12 servicios.
7. **Verificación** — `/health`, PostgreSQL, smoke de la ventana.
8. **Fin** — abrir More News, ver log, finalizar.

Cada paso tiene estado **pendiente / en curso / hecho / error**; barra global;
texto “Paso X de 8”; tiempo/bytes restantes; botón Cancelar que revierte la
versión nueva sin tocar la anterior. El logo debe verse centrado y grande en
la bienvenida y en el fin, no en una esquina.

### 3.5 Agente de bandeja

`MoreNews.exe` incorpora un agente Win32:

- **Icono persistente** con `Shell_NotifyIcon` (icono de la app).
- **Cerrar la ventana** (`WM_CLOSE`) oculta la ventana y muestra una
  notificación: “La traducción y el procesamiento de noticias están operativos.
  Pulsa aquí para configurar.” El clic abre el panel **System**.
- **Nuevas alertas**: sondeo cada 60 s de `alerts_unread` (`alertas.status =
  'nueva'`). Si aumenta, notificación en la esquina inferior derecha con el
  título de la alerta; el clic abre `/alertas`. Se puede silenciar desde el
  menú.
- **Menú contextual** (botón derecho):
  - Abrir More News
  - System (estado, traducciones, GPU)
  - ———
  - IA (activar/desactivar el grupo completo)
  - Scraping
  - Embeddings
  - Traducción
  - Ingesta RSS
  - Descubrimiento
  - ———
  - Notificaciones (activar/desactivar)
  - Detener servicios y salir
  - Salir (deja los servicios funcionando)
- Los elementos muestran marca de verificación según el estado real de los
  servicios/config. Cada toggle llama a la API local del agente y esta usa SCM;
  no requiere elevación porque el servidor ya tiene `RP/WP` sobre los servicios.
- El agente sigue vivo al cerrar la ventana; solo desaparece con **Salir** o
  **Detener servicios y salir**.

### 3.6 API local del agente

En el backend Go, solo loopback:

```
GET  /api/agent/status
POST /api/agent/feature        { "feature": "ai|scraper|embeddings|translator|ingest|discovery", "enabled": true }
GET  /api/agent/alerts?since=<id>
```

- Token local de 32 bytes en `C:\ProgramData\MoreNews\agent.token`, ACL de lectura
  para Usuarios; cabecera `X-MoreNews-Agent`. Se genera en la instalación y se pasa
  al servicio del API.
- `status` devuelve `healthy`, `alerts_unread`, `translations_pending`,
  `features` y `services`.
- `feature` arranca/para los servicios del grupo con SCM y actualiza
  `config`. Grupos:
  - `ai`: langdetect, NER, embeddings, traductor, topics, wiki, clustering.
  - `scraper`: MoreNewsScraper.
  - `embeddings`: MoreNewsEmbeddings.
  - `translator`: MoreNewsTranslator.
  - `ingest`: MoreNewsIngestor.
  - `discovery`: MoreNewsDiscovery.
- `MoreNewsPostgres` y `MoreNewsServer` nunca se pueden parar desde el agente.
- Errores devuelven `{error, message, status}` y el agente muestra un globo o
  abre el log.

### 3.7 Panel System (base ya entregada)

Se conserva y se conecta al agente:

- traducciones pendientes/hechas/error y ritmo de 5 min;
- CPU, RAM y disco;
- los 12 servicios con parar/iniciar/reiniciar;
- configuración de workers CPU/GPU (escribe `CT2_DEVICE`,
  `CT2_COMPUTE_TYPE`, `CT2_INTER_THREADS` y reinicia el traductor);
- GPU: detección `nvidia-smi`, compatibilidad (535+, 4 GB), preparación del pack
  CUDA (`MORENEWS_GPU_PACK_URL`, SHA opcional, extracción en
  `%ProgramData%\MoreNews\gpu\cuda`).

## 4. Requisitos verificables

### 4.1 Esquema monolítico

| ID | Requisito |
|---|---|
| MON-01 | Existe un único `database/schema.sql`; no hay archivos `init-db/[0-9]*.sql` ni `app.schema_migrations`. |
| MON-02 | Una base vacía + `schema.sql` + `seed/` produce el mismo esquema que la instalación actual (comparación de tablas, columnas, índices, triggers, funciones y extensiones). |
| MON-03 | El instalador no ejecuta migraciones: crea la base, aplica el esquema y siembra. Si hay datos, borra y recrea por defecto. |
| MON-04 | `check-schema` compara la base viva con `schema.sql` y falla ante cualquier deriva. |
| MON-05 | nativo y Windows usan el mismo `schema.sql`; no queda ningún runner incremental. |

### 4.2 Instalador

| ID | Requisito |
|---|---|
| INS-01 | La instalación completa no inicia ningún `powershell.exe` ni muestra consolas. |
| INS-02 | La ventana muestra el logo centrado y grande (320–360 px) y el texto de qué hace y cómo funciona More News. |
| INS-03 | Hay una lista de 8 pasos con estado, paso actual, pasos restantes y barra global. |
| INS-04 | La descarga muestra archivo, tamaño, descargado, velocidad, porcentaje y SHA-256. |
| INS-05 | Reinstalar sobre una instalación en marcha con `libcrypto-3-x64.dll` bloqueada termina sin diálogo de reintentar/ignorar. |
| INS-06 | La instalación es versionada (`versions\<v>` + `current`); la versión anterior no se sobrescribe. |
| INS-07 | Cancelar deja la instalación anterior intacta y elimina la versión nueva a medias. |
| INS-08 | El instalador crea accesos directos con el icono, registro de desinstalación y `agent.token`; no usa Inno en producción. |
| INS-09 | Online y offline comparten UI, pasos y verificación; el offline no necesita red. |
| INS-10 | Un fallo muestra el paso, la causa y la ruta del log, y permite reintentar. |

### 4.3 Agente

| ID | Requisito |
|---|---|
| AGT-01 | Al cerrar la ventana queda un icono de bandeja y los servicios siguen funcionando. |
| AGT-02 | La primera vez que se cierra la ventana aparece la notificación “traducción y procesamiento operativos; pulsa para configurar”, que abre System. |
| AGT-03 | Una alerta nueva (`status='nueva'`) genera una notificación en la esquina inferior derecha; el clic abre `/alertas`. |
| AGT-04 | El menú contextual permite abrir MoreNews/System, activar/desactivar IA, scraping, embeddings, traducción, ingesta y descubrimiento, silenciar notificaciones y salir. |
| AGT-05 | Los toggles reflejan el estado real y no requieren UAC; Postgres y API están protegidos. |
| AGT-06 | El agente no usa PowerShell y no bloquea el cierre de sesión. |
| AGT-07 | “Salir” deja los servicios; “Detener servicios y salir” los para. |
| AGT-08 | La API del agente solo escucha en loopback y exige el token local. |

### 4.4 Operación y release

| ID | Requisito |
|---|---|
| OPS-01 | Desinstalar elimina servicios, versiones, accesos y registro; los datos se borran por defecto en el flujo de release. |
| OPS-02 | La instalación limpia deja 12 servicios `Running`, `/health` 200, `MoreNews.exe --smoke-test` 0 y el panel System operativo. |
| OPS-03 | El build produce un único `MoreNews-Setup-<v>.exe` firmable, con logo e icono; el binario de la app lleva el icono. |

## 5. Diseño técnico

### 5.1 Generación del esquema

```powershell
# Desde una base con el esquema actual (74 migraciones ya aplicadas)
pg_dump --schema-only --no-owner --no-privileges --exclude-table=app.schema_migrations rss > database/schema.sql
# Añadir cabecera, CREATE EXTENSION vector, app.schema y semillas separadas
psql -f database/schema.sql <base vacía>
psql -f database/seed/core.sql <base vacía>
```

Se revisan a mano las diferencias de `pg_dump` (propietarios, `search_path`,
comentarios, extensiones). `schema.version` contiene `version` y `sha256`; el
instalador lo compara con la base y, si no coincide, recrea.

### 5.2 `more-newsctl` (Go)

Comandos internos:

```
more-newsctl preflight --json
more-newsctl install --components ai,translator --source <url|dir> --progress-json
more-newsctl db reset --schema database/schema.sql --seed database/seed
more-newsctl services start|stop|restart <name>
more-newsctl verify --json
more-newsctl uninstall [--keep-data]
more-newsctl agent-token
```

- `preflight`: Windows x64, admin, espacio, puertos, versiones, GPU.
- `install`: descarga/verifica/extrae, crea la versión, cambia `current`,
  servicios, DB, accesos, registro, verificación.
- `process cleanup`: Toolhelp32 + `QueryFullProcessImageName`; termina solo
  procesos con ruta bajo `versions\` o `current\`; espera y reintenta.
- Progreso JSON por línea; la UI lo traduce a pasos.
- Logs en `%ProgramData%\MoreNews\logs\setup-<timestamp>.log`.

### 5.3 UI nativa

- C++/Win32, GDI+ para el logo (`more-news-logo.png`/BMP), sin WebView2 para evitar
  dependencia en el instalador.
- Recursos en `windows/assets`: `more-news.ico`, `more-news-logo.png`,
  `wizard-large.bmp` (se reemplaza por el render grande centrado).
- Componentes: casillas con tamaños; botón Instalar; barra; lista de pasos.
- La UI puede cancelar matando `more-newsctl` y limpiando la versión nueva.
- El instalador se firma con el mismo certificado que la app cuando exista.

### 5.4 Agente en `MoreNews.exe`

- `NOTIFYICONDATAW` + icono del exe; `WM_APP` para el callback.
- `WM_CLOSE`: `ShowWindow(SW_HIDE)` + globo (una vez por sesión).
- `SetTimer` para alertas (60 s) y para el estado (30 s).
- Menú con `CreatePopupMenu`/`TrackPopupMenu`; marcas con `MF_CHECKED`.
- Llamadas WinHTTP a `/api/agent`; el token se lee de
  `C:\ProgramData\MoreNews\agent.token` (ACL Usuarios:R).
- El clic en el globo abre `http://127.0.0.1:8080/admin/workers` o `/alertas`
  según el tipo; el agente navega la WebView existente o la muestra.

### 5.5 Feature toggles

- `config` guarda el estado deseado (`feature_ai`, `feature_scraper`, ...).
- `more-newsctl`/API aplican el estado a los servicios; al arrancar, reconcilian.
- El panel System y el menú del agente muestran el estado efectivo (servicio
  `Running`), no solo el deseado.

## 6. Fases de implementación

| Fase | Trabajo | Entregable | Estimación |
|---|---|---|---|
| F0 | Aprobar esta spec y congelar la línea base (instalación actual 12/12) | Spec aprobada | 0,5 día |
| F1 | Generar `database/schema.sql`, `seed/`, `app.schema`; borrar migraciones y runners; adaptar nativo/Windows/check-schema/verify | Base creada desde un solo archivo | 1–2 días |
| F2 | `more-newsctl.exe`: preflight, download, extract, DB, servicios, verify, uninstall | ✅ instalación desde cero probada | 3–4 días |
| F3 | UI nativa: logo centrado/grande, explicación, 8 pasos, componentes, progreso, cancelar | ✅ Instalación real verificada; tarjeta de paso y Cerrar corregidos | 2-3 días |
| F4 | Instalación versionada + limpieza de procesos + reintentos (DLL) | Reinstalación sin diálogos de DLL | 1–2 días |
| F5 | Agente de bandeja + API `/api/agent` + token + notificaciones + menú | Icono, globos y toggles | 3–4 días |
| F6 | Pruebas de aceptación en VM limpia y sobre instalación en marcha | Evidencia y logs | 1–2 días |
| F7 | Documentación, build, firma y release | Instalador final | 0,5 día |

## 7. Criterios de aceptación

1. **Esquema**: `database/schema.sql` aplica en una base vacía; `check-schema`
   sin deriva; no existe `app.schema_migrations`; no hay `migrate.ps1` ni
   `scripts/migrations.sh`.
2. **Instalación limpia**: en Windows 11 x64, sin herramientas de desarrollo,
   el instalador muestra logo centrado, explicación y 8 pasos; termina con 12
   servicios, `/health` 200, `--smoke-test` 0 y System operativo.
3. **Sin PowerShell**: durante la instalación, verificación, desinstalación y
   uso del agente no se inicia `powershell.exe` (comprobado con Process
   Monitor/ETW).
4. **Reinstalación**: con la app abierta, servicios en marcha y
   `libcrypto-3-x64.dll` bloqueada, la reinstalación termina sin diálogo y deja
   la versión nueva activa.
5. **Cancelación**: cancelar en descarga/extracción/DB deja la versión anterior
   intacta y sin servicios nuevos.
6. **Bandeja**: cerrar la ventana deja el icono; aparece el globo; System abre
   al pulsar; una alerta nueva genera globo; el menú activa/desactiva IA,
   scraping, embeddings, traducción, ingesta y descubrimiento sin UAC.
7. **Datos**: la instalación normal crea base nueva; la desinstalación borra
   datos por defecto; no quedan servicios ni archivos.
8. **GPU**: sin GPU el panel lo indica y el traductor sigue en CPU; con GPU
   compatible se ofrece el pack y el cambio a CUDA tras reiniciar el traductor.
9. **Release**: un solo `MoreNews-Setup-<v>.exe` con icono/logo, hash y log de
   aceptación.

## 8. Riesgos y decisiones abiertas

| Tema | Riesgo | Decisión propuesta |
|---|---|---|
| UI del instalador | C++/Win32 es más trabajo que Inno | Aceptar: es la única forma de tener logo centrado/grande y pasos sin depender de WebView2/PowerShell |
| Inno | Se pierde su desinstalador probado | Implementar registro/desinstalador en `more-newsctl` y probar en VM; mantener Inno solo como herramienta de transición |
| Esquema monolítico | Perder historial de cambios | `schema.sql` versionado en git; `app.schema` con hash; sin upgrades incrementales por política |
| Datos | El usuario puede querer conservarlos | Preguntar en el instalador; por defecto borrar; backup lógico opcional |
| Alertas | Frecuencia de sondeo y duplicados | Sondeo 60 s, `alerts_unread`, deduplicar por id y silenciar |
| Token del agente | ACL de ProgramData | Crear en la instalación con `Users:R`; rotar al reinstalar |
| Toggles IA | Parar el grupo puede dejar el traductor sin dependencias | Aplicar orden: parar traductor/embeddings/NER/langdetect/topics/wiki/clustering; arrancar al revés |
| GPU | El pack CUDA no está publicado | Mantener el mecanismo y documentar URL/SHA; sin pack, CPU |

## 9. Mapa de cambios

| Ruta | Cambio |
|---|---|
| `database/schema.sql`, `database/seed/` | Nuevo esquema único y semillas |
| `init-db/` | Se elimina (o se archiva fuera del build) |
| `windows/migrate.ps1`, `scripts/migrations.sh` | Se eliminan; `make migrate*` desaparece |
| `windows/install.ps1`, `bootstrap.ps1`, `run-install.ps1`, `seed-feeds.ps1`, `verify.ps1` | Se sustituyen por `more-newsctl` |
| `windows/installer.iss`, `installer-online.iss` | Se retiran del flujo de producción |
| `windows/setup/` | Nuevo `more-news-setup.exe` (UI) y recursos |
| `windows/desktop/main.cpp` | Icono de bandeja, globos, menú, cierre a bandeja |
| `backend/internal/handlers/agent.go` | API `/api/agent` y token |
| `backend/internal/handlers/system.go` | Base del panel System/GPU |
| `frontend/src/pages/AdminWorkers.tsx` | Panel System actual |
| `windows/assets/` | Logo, icono, cabeceras, textos de instalación |
| `docs/WINDOWS.md`, `README.md`, `AGENTS.md` | Nueva arquitectura y comandos |

## 10. Orden recomendado de ejecución

1. **F1** (esquema monolítico) primero: reduce el alcance de todo lo demás y
   permite que `more-newsctl` haga `db reset` sin runners.
2. **F2** (motor) antes que la UI: se prueba por CLI y luego se conecta la
   ventana.
3. **F3/F4** (UI + versionado) juntos: el versionado elimina el error de DLL
   que bloquea las reinstalaciones.
4. **F5** (agente) sobre la app ya estable.
5. **F6** con el mismo artefacto que se publica; incluir la reinstalación sobre
   la app en marcha como caso obligatorio.
