# RSS2 en Linux (edición nativa)

**Estado:** instalación y ejecución verificadas en Ubuntu 26.04 (PostgreSQL 18,
pgvector 0.8.1). El paquete está pensado para Ubuntu 24.04 o posterior, x86_64.

Esta edición no usa Docker, Redis ni nginx: PostgreSQL, la API Go con la SPA
embebida y los workers corren como servicios systemd en el propio equipo. La
edición de servidor (Docker + nginx + Redis) sigue existiendo para despliegues
publicados; las dos comparten el mismo código y el mismo frontend.

Para una explicación del producto sin tecnicismos, consulta
[`QUE-ES-RSS2.md`](QUE-ES-RSS2.md).

---

## Qué se instala

| Ruta | Contenido |
|---|---|
| `/usr/lib/rss2/bin/` | `server`, `rss-ingestor`, `scraper`, `discovery`, `topics`, `wiki`, `event-clustering`, `sanitize`, `entityscan` |
| `/usr/lib/rss2/database/` | `schema.sql` (esquema monolítico), `seed/core.sql`, `schema.version` |
| `/usr/lib/rss2/ai/` | código de los workers Python y `requirements-linux.txt` |
| `/usr/lib/rss2/scripts/` | `install-db.sh`, `apply-schema.sh`, `seed-feeds.sh`, `ai-setup.sh`, `postgres-start` |
| `/usr/bin/` | `rss2ctl` (control), `rss2-desktop` (ventana WebKitGTK) |
| `/usr/lib/systemd/system/` | unidades `rss2-*.service` |
| `/etc/rss2/rss2.env` | configuración (contraseña de PostgreSQL y `SECRET_KEY` aleatorias) |
| `/etc/rss2/rss2.url` | URL local, legible por cualquier usuario |
| `/etc/polkit-1/rules.d/49-rss2.rules` | permite al usuario `rss2` gestionar solo sus unidades desde el panel System |
| `/var/lib/rss2/` | `pgdata/` (**no borrar**), `logs/`, `wiki_images/`, `tts_audio/`, `backups/`, `ai/` |

Servicios (`systemctl status 'rss2-*'`):

| Unidad | Qué es |
|---|---|
| `rss2-postgres` | PostgreSQL del sistema con un clúster privado en `127.0.0.1:55432` |
| `rss2-server` | API + SPA embebida + planificador de trabajos SQL |
| `rss2-ingestor` | lectura de los feeds RSS |
| `rss2-scraper` | descarga el contenido completo de las noticias |
| `rss2-discovery` | descubrimiento de feeds |
| `rss2-topics` | clasificación por temas y país |
| `rss2-wiki` | resúmenes e imágenes de Wikipedia |
| `rss2-event-clustering` | agrupación de noticias en eventos |
| `rss2-langdetect` | detección de idioma (pack IA) |
| `rss2-ner` | reconocimiento de entidades (pack IA) |
| `rss2-embeddings` | vectores para búsqueda semántica (pack IA) |
| `rss2-translator` | traducción NLLB, worker 1 (pack IA) |
| `rss2-translator@N` | workers 2..N del traductor (pack IA) |

`related` y `cooccurrences` **no** son servicios: son trabajos SQL que ejecuta
`rss2-server` cuando su feature flag está encendida (viene activada).

## Puertos

| Puerto | Interfaz | Uso |
|---|---|---|
| 8080 (o 8081-8099 si está ocupado) | 127.0.0.1 | API + SPA |
| 55432 (o 55433-55442) | 127.0.0.1 | PostgreSQL |
| 6000 | 127.0.0.1 | embeddings (interno, solo con IA) |
| 18081–18085 | 127.0.0.1 | `/health` de los workers Go |

No se abre ningún puerto en la LAN.

## Instalación

Requisitos: Ubuntu 24.04 o posterior, x86_64, y conexión a internet para que
`apt` descargue `postgresql` y `postgresql-<versión>-pgvector`.

```bash
sudo apt install ./rss2_1.2.0_amd64.deb
```

> Usa siempre `apt install ./fichero.deb`, no `dpkg -i`: apt resuelve las
> dependencias (PostgreSQL y pgvector) y configura el paquete al terminar.

El `postinst`:

1. crea el usuario de sistema `rss2` y los directorios de datos;
2. genera `/etc/rss2/rss2.env` con contraseña de PostgreSQL y `SECRET_KEY`
   aleatorias (en una actualización conserva las existentes);
3. elige el primer puerto libre si 8080/55432 están ocupados y lo escribe en la
   configuración (la URL queda en `/etc/rss2/rss2.url`);
4. inicializa el clúster PostgreSQL en `/var/lib/rss2/pgdata` (UTF-8, SCRAM,
   solo `127.0.0.1`);
5. crea el rol y la base `rss`, aplica `schema.sql` + `seed/core.sql`, siembra
   `feeds.csv` y activa las feature flags;
6. registra y arranca los servicios; espera a `http://127.0.0.1:<puerto>/health`.

Si el API no responde, `dpkg` deja el paquete sin configurar y el diagnóstico
queda en `/var/lib/rss2/logs/` y en `journalctl -u rss2-server`.

Abre **RSS2** en el menú de aplicaciones o en la URL que indique `rss2ctl url`.
El primer usuario que se registre será administrador.

### Comprobar la instalación

```bash
rss2ctl status        # estado de servicios + API (sin sudo)
rss2ctl url           # URL local
sudo rss2ctl verify   # servicios, /health, SPA, pgvector, esquema y conteos
```

### Actualizar

```bash
sudo apt install ./rss2_<versión>_amd64.deb
```

Se conservan `pgdata`, configuración, usuarios, noticias, traducciones y
audios; los servicios se reinician con los binarios nuevos. Si el
`schema.version` del paquete no coincide con el de la base, `postinst` avisa y
**conserva** los datos: el esquema se aplica solo sobre una base vacía, así que
adoptar un esquema nuevo exige recrear la base (`rss2ctl db reset`) o restaurar
una copia.

## Configuración

`/etc/rss2/rss2.env` (root:rss2, 0640). Tras editarlo:

```bash
sudo systemctl restart rss2-server rss2-ingestor rss2-scraper rss2-discovery \
    rss2-topics rss2-wiki rss2-event-clustering
```

Variables destacadas:

| Variable | Para qué |
|---|---|
| `SERVER_HOST=127.0.0.1` | solo loopback (no publicar en la LAN) |
| `SERVER_PORT` | puerto del API/SPA |
| `DB_*`, `DATABASE_URL`, `PG_PASS` | conexión a PostgreSQL |
| `SECRET_KEY` | firma de sesiones (obligatoria) |
| `RSS2_DATA_DIR` | raíz de datos |
| `TARGET_LANGS=es` | idioma de destino de la traducción |
| `LOG_LEVEL` | `info`, `warn`, `debug` |
| `REDIS_URL=` | vacío desactiva Redis (caché en memoria) |

## Pack de IA (opcional)

Detección de idioma, NER, embeddings y traducción NLLB **no se incluyen** en el
paquete: son varios GB de modelos y no todos los equipos los necesitan.

```bash
sudo rss2ctl ai install     # ~6 GB, 20-40 minutos
sudo rss2ctl ai status
sudo rss2ctl ai disable     # detiene y desactiva los workers (conserva ficheros)
```

Qué hace el instalador:

1. Si el sistema no tiene Python 3.11/3.12 (Ubuntu 26.04 trae 3.14, para el que
   spaCy y CTranslate2 aún no publican ruedas), descarga un **Python 3.12
   portátil** de python-build-standalone en `/var/lib/rss2/ai/python` y verifica
   su SHA-256. Se puede forzar otra URL con `RSS2_PYTHON_URL`.
2. Crea el entorno virtual en `/var/lib/rss2/ai/venv` e instala torch (CPU),
   spaCy, sentence-transformers, CTranslate2 y sentencepiece.
3. Descarga los modelos de spaCy (`es_core_news_lg`, `en_core_web_lg`), el de
   embeddings y convierte NLLB-200 distilled a CTranslate2 int8.
4. Activa las unidades y la feature flag `sql_translation_scheduler`.

Mientras no esté instalado, las unidades de IA se saltan por
`ConditionPathExists` y el resto de la aplicación funciona igual (sin
traducción automática, sin búsqueda semántica ni NER). En **System → Estado del
sistema** esas cuatro aparecen como «Parado» y una banda avisa de que falta el
pack; no es un fallo.

### Worker NVIDIA (GPU)

```bash
sudo rss2ctl ai install-nvidia     # traductor en la GPU (necesita el pack IA)
sudo rss2ctl ai uninstall-nvidia   # vuelve a CPU
```

El comando comprueba el driver (`nvidia-smi`), instala cuBLAS y cuDNN en el
venv, elige el mejor `compute_type` que soporte la tarjeta y **hace una
traducción de prueba** con el modelo antes de tocar nada. Si la GPU no vale
(Maxwell o anterior, sin kernels de CTranslate2) avisa y deja el traductor en
CPU. Con GPU conviene un solo worker: `sudo rss2ctl workers 1`.

### Workers del traductor

Cada worker es un proceso con su propia copia de NLLB (~1,9 GB de pico). La
instancia 1 es `rss2-translator.service`; las demás son
`rss2-translator@N.service`. Se ajustan desde el panel (**System → Estado del
sistema**, botones − / + y la tabla en tiempo real), desde la consola:

```bash
sudo rss2ctl workers 3        # 3 workers
sudo rss2ctl workers status   # configurados vs. activos
```

o directamente con systemd (`sudo systemctl start rss2-translator@2`).
`rss2-server` reconcilia el número cada 30 s, así que el ajuste sobrevive a
reinicios. El API no arranca más de los que caben en la RAM libre (deja 2 GB de
margen y cuenta 1,9 GB por worker) y avisa cuando recorta.

### Rendimiento de la traducción

NLLB en CPU es el cuello de botella. Con la configuración por defecto (2 hilos)
el traductor procesa unas pocas noticias por minuto, mientras el ingestor añade
muchas más. La cola prioriza las noticias **más recientes**, así que lo nuevo se
traduce primero y el histórico puede tardar días.

En un equipo de 8 núcleos se puede subir el paralelismo sin tocar el paquete:

```bash
sudo systemctl edit rss2-translator
# [Service]
# Environment=CT2_INTRA_THREADS=4
# Environment=CT2_INTER_THREADS=2
sudo systemctl restart rss2-translator
```

Cada hilo extra consume CPU y memoria (el KV cache de CTranslate2 crece con
`MAX_SEQ_PER_CALL`, fijado en 8 ≈ 1,8 GiB de pico). En portátiles conviene
dejarlo en 2.

`TRANSLATOR_BATCH` (24 por defecto) es el número de noticias por lote: cada
worker escribe su métrica en `translation_stats` al cerrar un lote, así que
marca cada cuánto se refresca la tabla en tiempo real del panel (~30-60 s).

## Copias de seguridad, restauración y reset

```bash
sudo rss2ctl db backup                       # /var/lib/rss2/backups/rss2-<fecha>.dump
sudo rss2ctl db backup /ruta/copia.dump
sudo rss2ctl db restore /ruta/copia.dump     # pg_restore --clean
sudo rss2ctl db reset --yes                  # BORRA noticias y usuarios; recrea el esquema
sudo rss2ctl db apply                        # repara esquema/semillas si faltan
```

La copia es lógica (`pg_dump -Fc`) y sirve entre instalaciones compatibles. No
copies `PGDATA` entre sistemas.

También existen copias desde la propia aplicación (panel de administración).

## Mantenimiento

Las utilidades leen la configuración del entorno:

```bash
sudo -u rss2 sh -c '. /etc/rss2/rss2.env; exec /usr/lib/rss2/bin/sanitize'
sudo -u rss2 sh -c '. /etc/rss2/rss2.env; exec /usr/lib/rss2/bin/sanitize -apply -requeue'
sudo -u rss2 sh -c '. /etc/rss2/rss2.env; exec /usr/lib/rss2/bin/entityscan'
sudo -u rss2 sh -c '. /etc/rss2/rss2.env; exec /usr/lib/rss2/bin/entityscan -apply'
```

Logs:

```bash
rss2ctl logs rss2-server          # últimas 200 líneas
rss2ctl logs rss2-scraper -f      # seguir en vivo
journalctl -u rss2-postgres -n 100
```

## Desinstalar

```bash
sudo apt remove rss2      # para los servicios; conserva /var/lib/rss2 y /etc/rss2
sudo apt purge rss2       # además borra /etc/rss2; los datos siguen en /var/lib/rss2
```

Para empezar de cero (borra noticias, usuarios, modelos y configuración):

```bash
sudo rm -rf /var/lib/rss2
sudo deluser --system rss2
```

Igual que en Windows, la desinstalación **nunca** borra la base de datos por su
cuenta.

## Construir el paquete

El paquete se construye desde `rss/` sin tocar el árbol original: el script
copia las fuentes a `rss/build/`, compila el frontend y los binarios Go con la
SPA embebida y ensambla el `.deb`.

```bash
./rss/build-deb.sh                # rss/dist/rss2_<versión>_amd64.deb
./rss/build-deb.sh --clean        # borra rss/build y rss/dist antes
./rss/build-deb.sh --no-frontend  # reutiliza rss/build/frontend/dist
```

Go y Node no hacen falta instalados: si no están en `PATH`, el script descarga
las versiones fijadas en `rss/.toolchain/` y verifica su SHA-256.

Prueba de humo sin root (extrae el `.deb`, levanta un PostgreSQL desechable,
aplica el esquema del paquete y arranca server + ingestor):

```bash
./rss/tests/smoke-test.sh
# si pgvector no está instalado en el sistema:
PGVECTOR_ROOT=/tmp/pgvector ./rss/tests/smoke-test.sh
```

Detalle del empaquetado y del overlay de Linux en
[`../rss/README.md`](../rss/README.md).

## Diferencias con las otras ediciones

| | Docker | Windows | Linux |
|---|---|---|---|
| PostgreSQL | contenedor | portable en `Program Files` | paquete del sistema, clúster privado |
| Caché | Redis | en memoria | en memoria |
| SPA | nginx | embebida (`-tags webui`) | embebida (`-tags webui`) |
| Servicios | compose | WinSW | systemd |
| Ventana | navegador | WebView2 | WebKitGTK (o navegador) |
| Datos | `./data` | `%ProgramData%\RSS2` | `/var/lib/rss2` |

## Problemas frecuentes

| Síntoma | Diagnóstico |
|---|---|
| `rss2-postgres` no arranca | `journalctl -u rss2-postgres -n 100`; `ls -l /var/lib/rss2/pgdata` |
| `rss2-server` en bucle | `journalctl -u rss2-server -n 100`; suele ser `SECRET_KEY` vacío o la base caída |
| `/health` no responde | `rss2ctl verify`; mira la URL real con `rss2ctl url` |
| La SPA carga en blanco | Borra la caché del navegador; el binario sirve `index.html` para rutas de React Router |
| Error al aplicar el esquema | `/var/lib/rss2/logs/schema.log`; casi siempre falta `pgvector` |
| Quiero ver los logs de un worker | `sudo rss2ctl logs rss2-scraper -f` |
| Detección de idioma, NER, embeddings y traductor en «Parado» | Falta el pack de IA: `sudo rss2ctl ai install` |
| La App Center dice «potencialmente inseguro» | Es el aviso para cualquier `.deb` instalado a mano; publica el paquete en un repositorio APT firmado (`rss/build-apt-repo.sh`) |
| Tras actualizar no arranca | `sudo dpkg --configure -a` y revisa `journalctl -u rss2-server` |
| Falta pgvector | `sudo apt install postgresql-$(ls /usr/lib/postgresql \| sort -V \| tail -1)-pgvector` |

## Límites conocidos

- **TTS / noticiario por voz**: no se empaqueta (MeloTTS/Chatterbox/OpenVoice
  necesitan toolchain nativo y varios GB). Los endpoints `/api/tts/*` informan
  de que el servicio no está disponible; el resto de la aplicación funciona.
- **Modelos de IA**: no van dentro del `.deb`; se descargan con
  `rss2ctl ai install`. NLLB-200 distilled está bajo CC BY-NC 4.0: una
  distribución comercial necesita derechos compatibles o un modelo sustituto.
- **Arquitectura**: `amd64`. Para ARM64 hay que compilar con
  `ARCH=arm64 ./rss/build-deb.sh` y ajustar el nombre del paquete.
- **Un solo equipo**: la caché es en memoria, no hay `remote-worker` ni
  réplicas; los perfiles de monitorización siguen siendo de la edición Docker.
- **Un solo release por base**: `schema.sql` se aplica solo sobre una base
  vacía. Un cambio de esquema requiere recrear la base o restaurar una copia.
