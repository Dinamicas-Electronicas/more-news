# RSS2 para Linux (edición nativa, `.deb`)

Misma aplicación que la edición Docker y que la edición Windows, empaquetada
para Ubuntu sin Docker, sin Redis y sin nginx: PostgreSQL, el API Go con la SPA
embebida y los workers corren como servicios systemd en el propio equipo.

> Guía de usuario de la edición Linux: [`../docs/LINUX.md`](../docs/LINUX.md).
> Explicación del producto sin tecnicismos: [`../docs/QUE-ES-RSS2.md`](../docs/QUE-ES-RSS2.md).

Este directorio (`rss/`) es una edición aparte: **no modifica** el árbol
original. El script de build copia `backend/`, `rss-ingestor-go/`, `frontend/`,
`database/`, `workers/` y `translator/` a `rss/build/` (con un pequeño overlay
propio), compila allí y ensambla el paquete.

- Paquete: `rss2_<versión>_amd64.deb` (Ubuntu 24.04 o posterior, x86_64).
- API y SPA: `http://127.0.0.1:8080` (solo loopback; si ese puerto está
  ocupado, el instalador usa el primero libre entre 8081 y 8099).
- Datos: `/var/lib/rss2` (se conservan al desinstalar).
- Configuración: `/etc/rss2/rss2.env`.

## Qué instala

| Ruta | Contenido |
|---|---|
| `/usr/lib/rss2/bin/` | `server`, `rss-ingestor`, `scraper`, `discovery`, `topics`, `wiki`, `event-clustering`, `sanitize`, `entityscan` |
| `/usr/lib/rss2/database/` | `schema.sql` (esquema monolítico), `seed/core.sql`, `schema.version` |
| `/usr/lib/rss2/ai/` | código de los workers Python y `requirements-linux.txt` (los modelos se bajan aparte) |
| `/usr/lib/rss2/scripts/` | `install-db.sh`, `apply-schema.sh`, `seed-feeds.sh`, `ai-setup.sh`, `postgres-start` |
| `/usr/bin/` | `rss2ctl` (control), `rss2-desktop` (ventana WebKitGTK) |
| `/usr/share/applications/rss2.desktop` | entrada del menú de aplicaciones |
| `/usr/share/metainfo/rss2.metainfo.xml` | ficha de la tienda (App Center / GNOME Software) |
| `/usr/share/icons/hicolor/*/apps/rss2.png` | icono (16–512 px) del menú y de la tienda |
| `/usr/share/doc/rss2/screenshots/` | capturas que usa la ficha de la tienda |
| `/usr/lib/systemd/system/` | unidades `rss2-*.service` |
| `/etc/rss2/rss2.env` | configuración; se genera con contraseña y `SECRET_KEY` aleatorias |
| `/etc/rss2/rss2.url` | URL local escrita por el instalador (legible sin privilegios) |
| `/etc/polkit-1/rules.d/49-rss2.rules` | permite al usuario `rss2` gestionar solo sus unidades desde el panel System |
| `/var/lib/rss2/` | `pgdata/` (**no borrar**), `logs/`, `wiki_images/`, `tts_audio/`, `backups/`, `ai/` |

Servicios (`systemctl status 'rss2-*'`):

| Unidad | Qué es |
|---|---|
| `rss2-postgres` | PostgreSQL del sistema con un clúster privado en `127.0.0.1:55432` |
| `rss2-server` | API + SPA embebida + planificador de trabajos SQL |
| `rss2-ingestor` | ingesta de los feeds RSS |
| `rss2-scraper` | descarga el contenido de las noticias |
| `rss2-discovery` | descubrimiento de feeds |
| `rss2-topics` | clasificación por temas y país |
| `rss2-wiki` | resúmenes e imágenes de Wikipedia |
| `rss2-event-clustering` | agrupación de eventos |
| `rss2-langdetect`, `rss2-ner`, `rss2-embeddings`, `rss2-translator` | pack de IA (se saltan si no está instalado) |
| `rss2-translator@N` | workers 2..N del traductor (instancias de la plantilla) |

`related` y `cooccurrences` no son servicios: son trabajos SQL que ejecuta
`rss2-server` cuando su feature flag está encendida (viene activada).

## Puertos

| Puerto | Interfaz | Uso |
|---|---|---|
| 8080 (o 8081-8099) | 127.0.0.1 | API + SPA |
| 55432 (o 55433-55442) | 127.0.0.1 | PostgreSQL |
| 6000 | 127.0.0.1 | embeddings (interno, solo con IA) |
| 18081–18085 | 127.0.0.1 | `/health` de los workers Go |

No se abre ningún puerto en la LAN.

## Instalación

```bash
sudo apt install ./rss2_1.2.0_amd64.deb
```

`apt` instala las dependencias (`postgresql`, `postgresql-client` y el paquete
`postgresql-<versión>-pgvector` que corresponda) y el `postinst`:

1. crea el usuario de sistema `rss2` y los directorios de datos;
2. genera `/etc/rss2/rss2.env` con contraseña de PostgreSQL y `SECRET_KEY`
   aleatorias (en una actualización conserva las existentes);
3. inicializa el clúster PostgreSQL en `/var/lib/rss2/pgdata` (UTF-8, SCRAM,
   solo `127.0.0.1:55432`);
4. crea el rol y la base `rss`, aplica `schema.sql` + `seed/core.sql`, siembra
   `feeds.csv` (1.655 canales) y activa las feature flags;
5. registra y arranca los servicios; espera a `http://127.0.0.1:8080/health`.

Si el puerto 8080 (o el 55432) ya están ocupados, el instalador elige el
primero libre de su rango, lo escribe en `rss2.env` y deja la URL en
`/etc/rss2/rss2.url` (legible por cualquier usuario; la usa el lanzador del
menú). Para consultarla: `rss2ctl url`.

Si el API no responde, `dpkg` deja el paquete sin configurar y el diagnóstico
queda en `/var/lib/rss2/logs/` y en `journalctl -u rss2-server`.

Abre la aplicación en **RSS2** (menú de aplicaciones) o en
`rss2ctl url`. **El primer usuario que se registre será
administrador.**

### Instalar desde la tienda de Ubuntu

Si abres el `.deb` con la **App Center** (doble clic), Ubuntu lo marca como
*«potencialmente inseguro»*. Ese aviso no se puede quitar editando el paquete:
la tienda lo pone a **cualquier** `.deb` instalado a mano, porque no puede
verificar de dónde viene (no hay repositorio ni firma detrás). El paquete sí
lleva ya la ficha de AppStream (icono, resumen, descripción y capturas), así
que la página de la tienda se ve bien; lo único que falta es la procedencia.

Para que desaparezca el aviso hay que servir el paquete desde un **repositorio
APT firmado** y añadirlo al sistema:

```bash
./rss/build-apt-repo.sh --url https://tu-dominio/rss2/apt   # genera dist/apt
# publica dist/apt/ en esa URL y en el equipo cliente:
sudo install -d -m 0755 /etc/apt/keyrings
sudo install -m 0644 rss2-archive-keyring.gpg /etc/apt/keyrings/
echo "deb [signed-by=/etc/apt/keyrings/rss2-archive-keyring.gpg] \
  https://tu-dominio/rss2/apt stable main" | sudo tee /etc/apt/sources.list.d/rss2.list
sudo apt update && sudo apt install rss2
```

Con el repositorio firmado, `apt` verifica la firma y la App Center reconoce la
procedencia. Las capturas de la ficha (`rss/screenshots/`) se referencian desde
el repositorio del proyecto, que es lo que espera AppStream.

### Comprobar la instalación

```bash
sudo rss2ctl verify     # servicios, /health, SPA, pgvector, esquema, conteos
rss2ctl status          # estado resumido
rss2ctl url             # URL local
rss2ctl credentials     # rutas y datos de acceso (sin secretos)
```

### Actualizar / reparar

Instala el `.deb` nuevo encima: se conservan `pgdata`, configuración, usuarios,
noticias, traducciones y audios. Los servicios se reinician con los binarios
nuevos.

```bash
sudo apt install ./rss2_1.2.0_amd64.deb
```

Si el `schema.version` del paquete no coincide con el de la base, `postinst`
avisa y **conserva** los datos: cada release instala el esquema desde cero, así
que para adoptar un esquema nuevo hay que recrear la base (`rss2ctl db reset`,
perdiendo noticias y usuarios) o restaurar una copia.

## Configuración

`/etc/rss2/rss2.env` (root:rss2, 0640). Tras editarlo:

```bash
sudo systemctl restart rss2-server rss2-ingestor rss2-scraper rss2-discovery \
    rss2-topics rss2-wiki rss2-event-clustering
```

Variables destacadas: `SERVER_HOST=127.0.0.1`, `SERVER_PORT`, `DB_*`,
`DATABASE_URL`, `SECRET_KEY`, `RSS2_DATA_DIR`, `TARGET_LANGS`, `LOG_LEVEL`.
`REDIS_URL` vacío desactiva Redis: la caché es en memoria, como en Windows.

## Pack de IA (opcional)

Detección de idioma, NER, embeddings y traducción NLLB **no se incluyen** en el
paquete: son varios GB de modelos y no todos los equipos los necesitan. Se
instalan una sola vez, con red:

```bash
sudo rss2ctl ai install                # venv + torch CPU + spaCy + embeddings + NLLB
sudo rss2ctl ai status
sudo rss2ctl ai disable                # detiene y desactiva los workers (conserva ficheros)
```

Son unos 6 GB de descarga y 20-40 minutos. Si el sistema no tiene Python
3.11/3.12 (Ubuntu 26.04 trae 3.14, sin ruedas de spaCy/CTranslate2), el
instalador descarga un **Python 3.12 portátil** de python-build-standalone en
`/var/lib/rss2/ai/python` y verifica su SHA-256. También acepta `RSS2_PYTHON_URL`
para usar una copia propia.

El pack vive en `/var/lib/rss2/ai` (`venv/`, `models/`). Mientras no exista, las
unidades `rss2-langdetect`, `rss2-ner`, `rss2-embeddings` y `rss2-translator` se
saltan por `ConditionPathExists` y el resto de la aplicación funciona igual
(sin traducción automática, sin búsqueda semántica y sin NER). En el panel
**System → Estado del sistema** esas cuatro aparecen como «Parado» y la
cabecera avisa de que falta el pack; no es un fallo.

### Worker NVIDIA (GPU)

El traductor puede correr en una GPU NVIDIA en vez de en CPU:

```bash
sudo rss2ctl ai install-nvidia     # requiere el pack de IA ya instalado
sudo rss2ctl ai uninstall-nvidia   # vuelve a CPU sin desinstalar nada
```

Qué hace `install-nvidia`:

1. Comprueba el driver con `nvidia-smi` (si no está, indica cómo instalarlo).
2. Rechaza GPUs Maxwell o anteriores (compute < 6.0): los kernels de
   CTranslate2 4.x no existen para ellas.
3. Instala `nvidia-cublas-cu12` y `nvidia-cudnn-cu12` **en el venv** (~2 GB):
   CTranslate2 no enlaza CUDA, las carga en tiempo de ejecución, así que no
   hace falta instalar el toolkit de CUDA en el sistema.
4. Elige el mejor `compute_type` que soporte la tarjeta
   (`int8_float16` → `float16` → `int8` → `float32`) y **hace una traducción de
   prueba real** con el modelo. Si falla, no toca nada y el traductor sigue en
   CPU.
5. Escribe un drop-in de systemd
   (`/etc/systemd/system/rss2-translator.service.d/nvidia.conf` y el de la
   plantilla `rss2-translator@.service.d/`) con `CT2_DEVICE=cuda`,
   `CT2_COMPUTE_TYPE`, `LD_LIBRARY_PATH` y un `MAX_SEQ_PER_CALL` acorde a la
   VRAM (4 secuencias hasta 8 GB, 8 hasta 12 GB, 16 por encima; el KV cache en
   GPU crece con la VRAM), y reinicia las instancias que estén activas.

Con GPU lo normal es **un solo worker**: cada instancia carga su copia del
modelo en la VRAM. Si hay más de una, el comando avisa:
`sudo rss2ctl workers 1`.

### Workers del traductor

Cada worker es un proceso independiente con su propia copia de NLLB en memoria
(~1,9 GB de pico con `MAX_SEQ_PER_CALL=8`). La instancia 1 es
`rss2-translator.service` y las siguientes son instancias de
`rss2-translator@N.service` (plantilla `rss2-translator@.service`).

Se ajustan de tres formas, todas equivalentes (el número se guarda en
`config.translator_workers`):

- **Panel System → Estado del sistema**: botones − / + y la tabla *Workers del
  traductor en tiempo real*, que enseña cuántas instancias hay, el ritmo de cada
  una y el de la cola.
- **CLI**: `sudo rss2ctl workers 3` (o `sudo rss2ctl workers status`).
- **systemd**: `sudo systemctl start rss2-translator@2`.

`rss2-server` reconcilia cada 30 s el número de instancias con la configuración,
así que el ajuste sobrevive a reinicios sin `systemctl enable` por instancia.
El API nunca arranca más workers de los que caben en la RAM libre (lee
`/proc/meminfo`, deja 2 GB de margen y reserva 1,9 GB por worker), y avisa
cuando recorta.

### Rendimiento de la traducción

NLLB en CPU es el cuello de botella: con la configuración por defecto (2 hilos)
el traductor procesa unas pocas noticias por minuto, mientras el ingestor añade
mucho más. La cola prioriza las noticias **más recientes** (`ORDER BY n.fecha
DESC`), así que lo nuevo se traduce primero y el histórico puede tardar días.

En un equipo de 8 núcleos se puede subir el paralelismo sin tocar el paquete:

```bash
sudo systemctl edit rss2-translator
# añade:
# [Service]
# Environment=CT2_INTRA_THREADS=4
# Environment=CT2_INTER_THREADS=2
sudo systemctl restart rss2-translator
```

Cada hilo extra consume CPU y memoria (el KV cache de CTranslate2 crece con
`MAX_SEQ_PER_CALL`, fijado en 8 ≈ 1,8 GiB de pico). En portátiles conviene
dejarlo en 2.

`TRANSLATOR_BATCH` (24 por defecto) es cuántas noticias procesa un worker antes
de apuntar su métrica en `translation_stats`, que es lo que alimenta la tabla
en tiempo real del panel. Lotes grandes (128) tardaban ~10 minutos en reportar y
en el panel parecía que no había ningún worker trabajando; con 24 reporta cada
~30-60 s. Se puede subir por instancia con `systemctl edit rss2-translator`.

## Copias de seguridad, restauración y reset

```bash
sudo rss2ctl db backup                       # /var/lib/rss2/backups/rss2-<fecha>.dump
sudo rss2ctl db backup /ruta/copia.dump
sudo rss2ctl db restore /ruta/copia.dump     # pg_restore --clean
sudo rss2ctl db reset --yes                  # BORRA noticias y usuarios; recrea el esquema
sudo rss2ctl db apply                        # repara esquema/semillas si faltan
```

La copia es lógica (`pg_dump -Fc`): sirve entre instalaciones Linux, Windows y
Docker compatibles. Nunca copies `PGDATA` entre sistemas.

## Mantenimiento

Las utilidades leen la configuración del entorno, no de un fichero junto al
binario:

```bash
sudo -u rss2 sh -c '. /etc/rss2/rss2.env; exec /usr/lib/rss2/bin/sanitize'
sudo -u rss2 sh -c '. /etc/rss2/rss2.env; exec /usr/lib/rss2/bin/sanitize -apply -requeue'
sudo -u rss2 sh -c '. /etc/rss2/rss2.env; exec /usr/lib/rss2/bin/entityscan'
sudo -u rss2 sh -c '. /etc/rss2/rss2.env; exec /usr/lib/rss2/bin/entityscan -apply'
```

## Desinstalar

```bash
sudo apt remove rss2      # para los servicios; conserva /var/lib/rss2 y /etc/rss2
sudo apt purge rss2       # además borra /etc/rss2; los datos siguen en /var/lib/rss2
```

Para empezar de cero:

```bash
sudo rm -rf /var/lib/rss2
sudo deluser --system rss2
```

Igual que en Windows, la desinstalación **nunca** borra la base de datos.

## Construir el paquete

Requisitos del equipo de build: `bash`, `tar`, `curl`, `dpkg-deb` y `python3`.
Go y Node **no** hacen falta instalados: si no están en `PATH`, el script
descarga las versiones fijadas en `rss/.toolchain/` y verifica su SHA-256.

```bash
./rss/build-deb.sh                    # paquete completo
./rss/build-deb.sh --clean            # borra rss/build y rss/dist antes
./rss/build-deb.sh --no-frontend      # reutiliza rss/build/frontend/dist
./rss/build-deb.sh --version 1.2.3
```

Pasos: compila el frontend con Vite, copia las fuentes a `rss/build/src`,
incrusta la SPA, aplica el overlay de Linux, compila los binarios con
`-tags webui`, genera el icono y la **ficha AppStream** (con la versión real;
si `appstreamcli` está instalado, la valida), ensambla el árbol Debian y
ejecuta `dpkg-deb --build`.

Salidas en `rss/dist/`: `rss2_<versión>_amd64.deb` y `SHA256SUMS`.

### Repositorio APT firmado

Para que la App Center deje de marcar el paquete como «potencialmente
inseguro», sírvelo desde un repositorio firmado:

```bash
./rss/build-apt-repo.sh                       # firma con tu clave GPG
./rss/build-apt-repo.sh --key 0xABCD --url https://tu-dominio/rss2/apt
./rss/build-apt-repo.sh --unsigned            # sin firma (la tienda seguirá avisando)
```

Genera `rss/dist/apt/` con `pool/`, `dists/stable/{Release,InRelease,Release.gpg}`,
la clave pública y un `rss2.list` con las instrucciones para el cliente.

### Ficha y capturas de la tienda

- `rss/debian/rss2.metainfo.xml.in` es la ficha (AppStream): resumen,
  descripción, categorías y capturas. `build-deb.sh` sustituye `@VERSION@` y
  `@DATE@` y la instala en `/usr/share/metainfo/`.
- `rss/screenshots/*.png` son las capturas reales del producto (1600×900) que
  referencia la ficha. Se regeneran con `rss/tools/screenshots.mjs`:
  `python3 frontend/tools/preview-server.py` sirve el `dist/` y hace proxy al
  API, y el script entra con un usuario demo y captura Overview, el mapa, el
  buscador y System Status.
- El icono sale de `windows/assets/rss2-logo.png` a 16–512 px (hicolor y
  pixmaps) en `make_icons`.

### Prueba de humo sin root

`rss/tests/smoke-test.sh` extrae el `.deb`, levanta un PostgreSQL desechable en
un directorio temporal, aplica el esquema y las semillas del propio paquete,
arranca el `server` y el ingestor y comprueba `/health`, la SPA embebida,
`/api/stats` y la inserción de una noticia de un feed local. No toca `/etc`,
`/var/lib` ni los servicios del sistema.

```bash
./rss/tests/smoke-test.sh              # usa el .deb más reciente de rss/dist

# si pgvector no está instalado en el sistema, se le indica su raíz extraída:
apt-get download postgresql-18-pgvector
dpkg-deb -x postgresql-18-pgvector_*.deb /tmp/pgvector
PGVECTOR_ROOT=/tmp/pgvector ./rss/tests/smoke-test.sh
```

Requiere los binarios de servidor de PostgreSQL (`apt install postgresql`).

### Overlay de la edición Linux

`rss/overlay/` se copia encima de las fuentes compiladas:

- `backend/internal/handlers/service_other.go`: sustituye el stub de Docker por
  control real de unidades systemd (el panel **System** puede arrancar, parar y
  reiniciar los servicios, como en Windows con el SCM).
- `backend/internal/handlers/system_host_linux.go`: RAM y disco de
  `/proc/meminfo` y `statfs` en el panel System.
- `build-deb.sh` engancha `fillHostHardware()` en `getHardware()` y **falla**
  si el punto de anclaje no existe exactamente una vez (para no producir un
  panel con ceros en silencio si upstream cambia).

## Diferencias con las otras ediciones

| | Docker | Windows | Esta edición |
|---|---|---|---|
| PostgreSQL | contenedor | portable en `Program Files` | paquete del sistema, clúster privado |
| Caché | Redis | en memoria | en memoria |
| SPA | nginx | embebida (`-tags webui`) | embebida (`-tags webui`) |
| Servicios | compose | WinSW | systemd |
| WebView | navegador | WebView2 | WebKitGTK (o navegador) |
| Datos | `./data` | `%ProgramData%\RSS2` | `/var/lib/rss2` |

## Límites conocidos

- **TTS / Noticiario por voz**: no se empaqueta (MeloTTS/Chatterbox/OpenVoice
  necesitan toolchain nativo y varios GB). Los endpoints `/api/tts/*` responden
  que el servicio no está disponible; el resto de la aplicación funciona.
- **Modelos de IA**: no van dentro del `.deb`; se descargan con
  `rss2ctl ai install`. La traducción NLLB-200 distilled está bajo CC BY-NC
  4.0: una distribución comercial necesita derechos compatibles o un modelo
  sustituto.
- **Arquitectura**: `amd64`. Para ARM64 hay que compilar con
  `ARCH=arm64 ./rss/build-deb.sh` y ajustar el nombre del paquete.
- **Un solo equipo**: la caché es en memoria, no hay `remote-worker` ni
  réplicas; los perfiles de monitorización siguen siendo de la edición Docker.
- **pgvector**: la extensión la aporta la distribución y debe coincidir con la
  versión mayor de PostgreSQL. Si `rss2ctl verify` la marca como ausente:
  `sudo apt install postgresql-$(ls /usr/lib/postgresql | sort -V | tail -1)-pgvector`.

## Problemas frecuentes

| Síntoma | Diagnóstico |
|---|---|
| `rss2-postgres` no arranca | `journalctl -u rss2-postgres -n 100`; `ls -l /var/lib/rss2/pgdata` |
| `rss2-server` en bucle | `journalctl -u rss2-server -n 100`; suele ser `SECRET_KEY` vacío o la base caída |
| `/health` no responde | `rss2ctl verify`; mira el puerto real con `rss2ctl url` |
| La SPA carga en blanco | Borra la caché del navegador; el binario sirve `index.html` para rutas de React Router |
| Error al aplicar el esquema | `/var/lib/rss2/logs/schema.log`; casi siempre falta `pgvector` |
| Quiero ver los logs de un worker | `sudo rss2ctl logs rss2-scraper -f` |
| Detección de idioma, NER, embeddings y traductor en «Parado» | Falta el pack de IA: `sudo rss2ctl ai install` (las unidades se saltan por `ConditionPathExists`) |
| La App Center dice «potencialmente inseguro» | Es el aviso que pone a cualquier `.deb` instalado a mano; publica el paquete en un repositorio APT firmado (`rss/build-apt-repo.sh`) |
| El panel dice que caben menos workers de los configurados | El límite lo pone la RAM libre (1,9 GB por worker); se recorta solo y se avisa |
