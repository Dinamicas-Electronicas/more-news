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
| `/lib/systemd/system/` | unidades `rss2-*.service` |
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
sudo apt install ./rss2_1.0.8_amd64.deb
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
sudo apt install ./rss2_1.1.0_amd64.deb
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
(sin traducción automática, sin búsqueda semántica y sin NER).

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
`-tags webui`, ensambla el árbol Debian y ejecuta `dpkg-deb --build`.

Salidas en `rss/dist/`: `rss2_<versión>_amd64.deb` y `SHA256SUMS`.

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
