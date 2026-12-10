# More News Desktop para Windows

> **Actualizado 2026-11-24:** la migración incremental de WIN-05 y la parte de
> actualización de WIN-07 quedan sustituidas por
> [`specs/13-installer-agent-monolith/spec.md`](../13-installer-agent-monolith/spec.md):
> esquema monolítico (`database/schema.sql`), instalador nativo sin PowerShell
> y agente de bandeja.

**Estado** Propuesta de implementación y aceptación · 23 de noviembre de 2026

## 1. Objetivo y alcance

Entregar `MoreNews-Setup-<versión>-x64.exe`. El usuario ejecuta un archivo, autoriza la instalación de Windows y abre More News desde el menú Inicio en una ventana propia. El mismo instalador resuelve todos los requisitos para que la aplicación funcione, incluida la IA local. Una instalación normal debe poder completarse sin terminal, cuentas de terceros, claves de API ni descargas que el usuario tenga que buscar o ejecutar aparte.

La primera plataforma de aceptación es Windows 11 x64 mantenido, con CPU y almacenamiento local. Windows 10 y ARM64 requieren su propia validación antes de figurar como compatibles. El producto continúa usando Go, React, PostgreSQL y los workers existentes. «Nativa» exige una ventana y un ciclo de vida Windows, con todos los procesos ejecutándose directamente en Windows. Se conserva la interfaz React dentro de la aplicación.

| Área | Paridad exigida |
|---|---|
| Ingesta y gestión | RSS/Atom, semilla, altas e importación de feeds, normalización y deduplicación de URL, fechas UTC, eliminación con confirmación y estadísticas coherentes |
| Procesamiento | Detección de idioma, traducción a español en CPU, NER, embeddings, temas, descubrimiento, scraper, Wikipedia, noticias relacionadas, coocurrencias y clustering |
| Producto | Portada, filtros, búsqueda textual y semántica con originales en español, entidades, alertas, favoritos, listas, búsquedas guardadas, usuarios y administración |
| Noticiario | Crear, editar, aprobar, generar, escuchar y exportar boletines; voces, muestras y motores soportados por la versión base, con pruebas por motor |
| Operación | Arranque con Windows, diagnóstico, copia y restauración, actualización, reparación y desinstalación con conservación de datos |

Los perfiles de monitorización y GPU, los workers remotos y las suscripciones móviles se conservan en la edición servidor. El escritorio funciona con CPU y administración local. Cualquier opción de servidor que aparezca en la UI debe reflejar su disponibilidad real. Los feeds, Wikipedia y el scraping requieren acceso a sus fuentes web. La búsqueda del corpus local, traducción, embeddings y generación de audio se aceptan con Internet desconectado una vez aprovisionada la instalación.

## 2. Línea base y brechas

Integración inicial sobre `307afdc`. Archivo fuente `more-news-src.zip`, SHA-256 `2BB91EA2DA88A33443F389AC1EDD2D5FEE11012917E6D7F9866FFDFAAAB818A5`.

La implementación incluye el host Win32 y el empaquetado de WebView2 fijo en `windows/desktop`. El build de escritorio requiere una CAB x64 y su SHA-256 como entradas de publicación. El workflow prepara una prueba de arranque de la ventana. La compilación, la prueba de arranque y la aceptación de WIN-03 quedan pendientes de ejecución en Windows con el toolchain y la CAB configurados.

| Evidencia | Hallazgo | Trabajo requerido |
|---|---|---|
| `more-news-src.zip` → `windows/build.ps1`, `installer.iss`, `install.ps1` | Ya contiene Inno Setup, WinSW, PostgreSQL portable y compilación de pgvector. El intento local con `-WithTTS` llegó al build de React y falló por falta de `npm`. | Integrar el código del ZIP en una rama de trabajo y repetir el build en un runner Windows equipado. Registrar revisión y huella del ZIP. |
| ZIP → `backend/internal/webui`, `backend/internal/cache`, `backend/internal/sqljobs` | SPA embebida, caché en memoria y trabajos SQL son la base de la edición Windows. | Revisar la diferencia con `master`, reutilizar esta implementación de SPA y mantener el comportamiento Compose. Portar cambios funcionales con trazabilidad. |
| ZIP → `windows/installer.iss`, `.github/workflows/windows.yml` | El acceso abre una URL en el navegador y CI deja TTS desactivado por defecto. | Crear el ejecutable de escritorio, habilitar la variante completa y comprobar el artefacto de extremo a extremo. |
| ZIP → `windows/build-ai.ps1`, `install.ps1`, requisitos Python | El empaquetado instala paquetes y algunos modelos. El servicio de voz apunta a rutas bajo `ProgramData`. Importar un paquete Python no demuestra que sus pesos y recursos estén disponibles allí. | Inventariar ruedas, DLL, pesos, diccionarios y cachés de cada motor. Empaquetar y resolver rutas explícitas. Probar inferencia real por motor con red bloqueada. |
| ZIP → `migrate.ps1`, `seed-feeds.ps1`, `verify.ps1` | Hay registro de migraciones, siembra y diagnósticos. Falta evidencia de instalación limpia, reinicio y actualización en equipo de destino. | Probar esquema, restauración, cambios de versión y recuperación de fallos en VM limpia. Comparar el esquema aplicado con el declarado. |

## 3. Arquitectura y dependencias

| Componente | Contrato del instalador |
|---|---|
| Ventana | `MoreNews.exe`, host Win32 x64 con WebView2. Abre la SPA embebida en el servidor de Go. WebView2 Fixed Version va en el paquete de la aplicación, con su loader y ACL según la documentación de Microsoft. El equipo de More News actualiza ese runtime junto con la app. [Distribución de WebView2](https://learn.microsoft.com/microsoft-edge/webview2/concepts/distribution) |
| API y UI | El backend Go sirve React y la API en un mismo origen de loopback. Los assets están embebidos. La app resuelve su endpoint de una configuración de instalación de solo lectura para su usuario y solo arranca contra el servicio esperado. |
| Servicios | PostgreSQL se registra en el gestor de servicios de Windows. WinSW administra Go y Python. Dependencias explícitas para PostgreSQL, API y workers, reinicio con espera progresiva y logs rotados. Cada servicio usa una identidad con permisos limitados a sus rutas. |
| Base | PostgreSQL 16 x64 privado, pgvector compilado para el binario distribuido, `psql`, `pg_dump`, `pg_restore`, DLL de runtime y componentes ICU requeridos. La instalación valida `CREATE EXTENSION vector` y un índice y consulta vectoriales antes de habilitar la app. |
| Cola y caché | PostgreSQL conserva el estado persistente de los trabajos. La caché en memoria puede perderse al reiniciar. Revisar todos los llamadores de Redis y verificar que las rutas de borrado, invalidación, colas y TTS admiten operación local sin servicio Redis ni intentos de resolver nombres de Compose. |
| IA y audio | Python embebido x64, ruedas y librerías nativas versionadas, runtimes redistribuibles y modelos fijados. Traductor, detección de idioma, NER, embeddings y motores TTS se ejecutan en CPU. Un manifiesto asigna recursos a cada capacidad y el proceso verifica rutas antes de declarar disponibilidad. |
| Compilación | Go, Node, npm, MSVC y el compilador de Inno Setup viven en el runner de publicación. Los runtimes y binarios requeridos en destino se incluyen o se aprovisionan desde el mismo Setup. |

**Entrega de modelos.** Se prefiere un EXE completo que instale sin conexión, si el artefacto firmado cabe y se puede distribuir. Se mide con el conjunto completo, incluidos pesos de voz. Si supera el límite del formato, el mismo `Setup.exe` aprovisiona los paquetes de modelos durante la instalación desde un origen de publicación controlado. Informa del tamaño, permite reintentos y reanudación, verifica firma del manifiesto y SHA-256, y mantiene el estado de instalación incompleta hasta tener todos los componentes exigidos. No se ejecutan instaladores auxiliares a mano ni se descarga código o modelos al pulsar por primera vez Traducir o Generar audio. Las compilaciones de prueba del núcleo se etiquetan como internas. [Límites de Inno Setup](https://jrsoftware.org/files/is6-whatsnew.htm) · [Comportamiento de DiskSpanning](https://jrsoftware.org/inno-setup/documentation/topic_setup_diskspanning.htm)

**Redistribución.** Antes de publicar, inventariar versión, procedencia, hash y permiso de redistribución de cada runtime, rueda, fuente, diccionario y peso. Meta declara NLLB-200 distilled 600M bajo CC BY-NC 4.0. Una edición comercial exige derechos compatibles o un modelo sustituto con pruebas de cobertura y calidad español, incluido el efecto sobre consumidores de traducciones ya existentes. No se da por resuelta la licencia de los pesos a partir de la licencia del código. [Ficha de NLLB](https://huggingface.co/facebook/nllb-200-distilled-600M)

## 4. Contratos de instalación y funcionamiento

| ID | Requisito verificable |
|---|---|
| WIN-01 | Un EXE firmado inicia el asistente. En Windows limpio comprueba arquitectura, espacio para descarga/extracción/datos y permisos antes de modificar el sistema. Incluye registro de desinstalación y acceso a More News. |
| WIN-02 | Los binarios y modelos de solo lectura están versionados en `Program Files`. Base, configuración de máquina, voces de usuario, audio y copias residen en `ProgramData` privado. Preferencias y perfil WebView2 viven en el perfil de usuario. El directorio de la app no se añade al PATH global. |
| WIN-03 | Se abre una ventana propia sin administración elevada. Puede arrancar, cerrarse y reabrirse sin detener la ingesta. Solo permite navegación interna en el origen de More News y abre enlaces externos en el navegador. Descargas de audio se guardan con el selector de Windows. La SPA conserva sesión, rutas e historial. |
| WIN-04 | PostgreSQL, la API, embeddings y TTS escuchan solo en loopback. La UI conserva autenticación. Validación de Host/Origin y sesión protege frente a orígenes web y procesos locales. Los servicios internos con capacidad de mutación o acceso a datos exigen credenciales locales, además de loopback. Secretos aleatorios, ACL ajustadas y logs sin contraseñas ni texto privado. La cuenta administradora inicial se aprovisiona localmente con un mecanismo de un solo uso. |
| WIN-05 | Se instala el esquema en orden, con exclusión mutua, registro de versión y checksum, incluidos los cambios necesarios de la edición Windows. Registrar cada migración cuando termina. Deriva o fallo de una migración se informa antes de arrancar workers. Nunca inicializar encima de una base existente. Sembrar feeds idempotentemente y respetar feeds borrados por el usuario en upgrades. |
| WIN-06 | Setup distingue arranque, migración y aprovisionamiento de modelos. Solo declara éxito cuando pasan la comprobación funcional de PostgreSQL, la API/SPA y los componentes instalados. La aplicación muestra estado y causa de fallo de los servicios. Diagnóstico y reparación usan el instalador o la propia app. Puertos ocupados se detectan sin detener procesos ajenos. |
| WIN-07 | Actualización serializada. Validar paquete y espacio, detener solo servicios propios, respaldar y verificar datos antes de migrar. Cambiar al paquete nuevo tras comprobar salud. Si falla y el esquema cambió, restaurar copia y binarios compatibles como una unidad con servicios parados. Interrupciones se reanudan desde estado persistido. Desinstalar conserva datos por defecto y elimina servicios y binarios propios. |
| WIN-08 | Instalación vacía soportada. Importación opcional de una copia lógica More News y sus archivos asociados mediante un flujo en la aplicación, con validación de versión, integridad y espacio, restauración en destino aislado y activación tras verificarla. No copiar directamente `PGDATA` de Linux. Preservar datos derivados, audios y voces cuando estén en la copia, o enumerar los archivos ausentes al usuario. |
| WIN-09 | Mantener semántica de More News para recuentos filtrados, originales en español, deduplicación y permisos. Los modelos locales completan inferencia sin descargas implícitas. La configuración de CPU limita paralelismo y presupuesto de memoria. El primer corpus y hardware de aceptación se usan para medir arranque, RAM, disco, cola y duración de TTS antes de anunciar mínimos. |

## 5. Plan SDD y criterios de salida

Escribir la prueba indicada antes del cambio de cada fase. Los artefactos de ejecución fijan versión, hash, entorno, resultados y logs sanitizados.

| Fase | Cambio revisable | Salida exigida |
|---|---|---|
| P0 · Línea base | Comparar el ZIP con `master`, fijar revisión y matriz de capacidades y licencias, dejar reproducible el build Windows. | Compilan los módulos y frontend en runner x64. Go, Node, MSVC e Inno se usan en build. Inventario de runtimes, modelos y servicios revisado. |
| P1 · Núcleo | Integrar Setup, SPA, PostgreSQL, pgvector, servicios, semilla y seguridad local. | En VM limpia sin herramientas de desarrollo, instalación y diagnóstico pasan. Ingesta determinista, búsqueda textual, consulta vectorial, administración, autenticación y reinicio pasan. WIN-01, 02, 04, 05, 06. |
| P2 · Escritorio | Crear la ventana Win32, integrar runtime privado, navegación, activación y descargas. | Windows limpio sin apoyarse en WebView2 global. Apertura de ventana, inicio de sesión, enlaces, exportación WAV y segundo arranque pasan. WIN-03. |
| P3 · IA completa | Cerrar los recursos y licencias, resolver tamaño de distribución y habilitar traducción, NER, embeddings y TTS en el mismo Setup. | Con salida a Internet bloqueada tras instalar, traducir fixture multilingüe, reconocer entidades, producir y buscar vectores y crear un WAV por motor. Probar descarga cortada y paquete alterado si se sirve desde Setup. WIN-06, 09. |
| P4 · Ciclo de vida | Integrar actualización, reparación, copia, importación y desinstalación. | Actualizar N→N+1 con corpus, usuarios y WAV; interrumpir durante la copia y simular fallo de migración. Verificar consistencia tras recuperación. Importar copia de Linux, reiniciar y reinstalar conservando datos. WIN-07, 08. |
| P5 · Publicación | Firmar Setup y ejecutables propios, publicar checksum, inventario de componentes y evidencia de VM. | Ejecutar la prueba de aceptación con el mismo artefacto que se distribuye. La variante completa queda bloqueada ante cualquier requisito obligatorio fallido. |

### Casos de aceptación transversales

- **VM limpia:** cuenta estándar con elevación puntual, ruta con espacios, usuario con caracteres acentuados y Windows en español. Instalar con instalación previa de PostgreSQL ajena y con puertos reservados. Comprobar que More News funciona y respeta esa instancia.
- **Paridad de corpus:** desde feeds de prueba locales, comprobar fechas UTC, duplicados, filtros paginados, artículos traducidos y originales en español, alertas, enriquecimiento, favoritos y búsqueda. Crear un boletín, aprobarlo y comparar formato, duración y permisos del WAV.
- **Fallo controlado:** desconectar la red durante el aprovisionamiento, corromper un paquete de prueba, agotar espacio, tumbar un worker, interrumpir una migración y simular reinicio. Comprobar estados, reintentos, mensajes y conservación de datos.
- **Seguridad local:** comprobar puertos desde otro equipo y desde contextos locales sin sesión, validar el bloqueo de navegación y de contenido activo en titulares/artículos, revisar ACL de archivos y confirmar que diagnóstico/exportación no exponen secretos.
- **Actualización:** comprobar que se conservan noticias, usuarios, traducciones, embeddings, favoritos, feeds, voces y audio. Repetir con reinstalación y restauración. Registrar tiempo y espacio requerido con una copia representativa.

### Decisiones pendientes de evidencia

- Medir el artefacto completo y elegir el modo de entrega de modelos según el límite real de distribución. Mantener el contrato de un único EXE para el usuario en ambos casos.
- Acordar los derechos de los modelos para la edición que se vaya a distribuir y resolver sustituciones antes de la publicación. Registrar paridad de traducción y voz por separado.
- Fijar mínimos de CPU, RAM y almacenamiento a partir de la VM y un equipo real. La capacidad de un solo PC se valida con su carga objetivo y con control de backlog, sin extrapolar la producción Linux.
