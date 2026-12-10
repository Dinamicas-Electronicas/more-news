# More News en Linux (edición nativa)

**Estado:** instalación y ejecución verificadas en Ubuntu 26.04 (PostgreSQL 18,
pgvector 0.8.1). El paquete está pensado para Ubuntu 24.04 o posterior, x86_64.

Esta edición no usa servicios externos: PostgreSQL, la API Go con la SPA
embebida y los workers corren como servicios systemd en el propio equipo.
Comparte el mismo código y el mismo frontend que la edición Windows.

Para una explicación del producto sin tecnicismos, consulta
[`QUE-ES-MORE-NEWS.md`](QUE-ES-MORE-NEWS.md).

---

## Qué se instala

| Ruta | Contenido |
|---|---|
| `/usr/lib/more-news/bin/` | `server`, `rss-ingestor`, `scraper`, `discovery`, `topics`, `wiki`, `event-clustering`, `sanitize`, `entityscan` |
| `/usr/lib/more-news/database/` | `schema.sql` (esquema monolítico), `seed/core.sql`, `schema.version` |
| `/usr/lib/more-news/ai/` | código de los workers Python y `requirements-linux.txt` |
| `/usr/lib/more-news/scripts/` | `install-db.sh`, `apply-schema.sh`, `seed-feeds.sh`, `ai-setup.sh`, `postgres-start` |
| `/usr/bin/` | `more-newsctl` (control), `more-news-desktop` (ventana WebKitGTK) |
| `/usr/lib/systemd/system/` | unidades `more-news-*.service` |
| `/etc/more-news/more-news.env` | configuración (contraseña de PostgreSQL y `SECRET_KEY` aleatorias) |
| `/etc/more-news/more-news.url` | URL local, legible por cualquier usuario |
| `/etc/polkit-1/rules.d/49-more-news.rules` | permite al usuario `more-news` gestionar solo sus unidades desde el panel System |
| `/var/lib/more-news/` | `pgdata/` (**no borrar**), `logs/`, `wiki_images/`, `tts_audio/`, `backups/`, `ai/` |

Servicios (`systemctl status 'more-news-*'`):

| Unidad | Qué es |
|---|---|
| `more-news-postgres` | PostgreSQL del sistema con un clúster privado en `127.0.0.1:55432` |
| `more-news-server` | API + SPA embebida + planificador de trabajos SQL |
| `more-news-ingestor` | lectura de los feeds RSS |
| `more-news-scraper` | descarga el contenido completo de las noticias |
| `more-news-discovery` | descubrimiento de feeds |
| `more-news-topics` | clasificación por temas y país |
| `more-news-wiki` | resúmenes e imágenes de Wikipedia |
| `more-news-event-clustering` | agrupación de noticias en eventos |
| `more-news-langdetect` | detección de idioma (pack IA) |
| `more-news-ner` | reconocimiento de entidades (pack IA) |
| `more-news-embeddings` | vectores para búsqueda semántica (pack IA) |
| `more-news-translator` | traducción NLLB, worker 1 (pack IA) |
| `more-news-translator@N` | workers 2..N del traductor (pack IA) |

`related` y `cooccurrences` **no** son servicios: son trabajos SQL que ejecuta
`more-news-server` cuando su feature flag está encendida (viene activada).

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
sudo apt install ./more-news_1.2.0_amd64.deb
```

> Usa siempre `apt install ./fichero.deb`, no `dpkg -i`: apt resuelve las
> dependencias (PostgreSQL y pgvector) y configura el paquete al terminar.

El `postinst`:

1. crea el usuario de sistema `more-news` y los directorios de datos;
2. genera `/etc/more-news/more-news.env` con contraseña de PostgreSQL y `SECRET_KEY`
   aleatorias (en una actualización conserva las existentes);
3. elige el primer puerto libre si 8080/55432 están ocupados y lo escribe en la
   configuración (la URL queda en `/etc/more-news/more-news.url`);
4. inicializa el clúster PostgreSQL en `/var/lib/more-news/pgdata` (UTF-8, SCRAM,
   solo `127.0.0.1`);
5. crea el rol y la base `morenews`, aplica `schema.sql` + `seed/core.sql`, siembra
   `feeds.csv` y activa las feature flags;
6. registra y arranca los servicios; espera a `http://127.0.0.1:<puerto>/health`.

Si el API no responde, `dpkg` deja el paquete sin configurar y el diagnóstico
queda en `/var/lib/more-news/logs/` y en `journalctl -u more-news-server`.

Abre **More News** en el menú de aplicaciones o en la URL que indique `more-newsctl url`.
El primer usuario que se registre será administrador.

### Comprobar la instalación

```bash
more-newsctl status        # estado de servicios + API (sin sudo)
more-newsctl url           # URL local
sudo more-newsctl verify   # servicios, /health, SPA, pgvector, esquema y conteos
```

### Actualizar

```bash
sudo apt install ./more-news_<versión>_amd64.deb
```

Se conservan `pgdata`, configuración, usuarios, noticias, traducciones y
audios; los servicios se reinician con los binarios nuevos. Si el
`schema.version` del paquete no coincide con el de la base, `postinst` avisa y
**conserva** los datos: el esquema se aplica solo sobre una base vacía, así que
adoptar un esquema nuevo exige recrear la base (`more-newsctl db reset`) o restaurar
una copia.

## Configuración

`/etc/more-news/more-news.env` (root:morenews, 0640). Tras editarlo:

```bash
sudo systemctl restart more-news-server more-news-ingestor more-news-scraper more-news-discovery \
    more-news-topics more-news-wiki more-news-event-clustering
```

Variables destacadas:

| Variable | Para qué |
|---|---|
| `SERVER_HOST=127.0.0.1` | solo loopback (no publicar en la LAN) |
| `SERVER_PORT` | puerto del API/SPA |
| `DB_*`, `DATABASE_URL`, `PG_PASS` | conexión a PostgreSQL |
| `SECRET_KEY` | firma de sesiones (obligatoria) |
| `MORENEWS_DATA_DIR` | raíz de datos |
| `TARGET_LANGS=es` | idioma de destino de la traducción |
| `LOG_LEVEL` | `info`, `warn`, `debug` |
| `REDIS_URL=` | vacío desactiva Redis (caché en memoria) |

## Pack de IA (opcional)

Detección de idioma, NER, embeddings y traducción NLLB **no se incluyen** en el
paquete: son varios GB de modelos y no todos los equipos los necesitan.

> Guía detallada (requisitos, verificación, GPU y equivalencias en Windows):
> [`INSTALACION-IA.md`](INSTALACION-IA.md).

```bash
sudo more-newsctl ai install     # ~6 GB, 20-40 minutos
sudo more-newsctl ai status
sudo more-newsctl ai disable     # detiene y desactiva los workers (conserva ficheros)
```

Qué hace el instalador:

1. Si el sistema no tiene Python 3.11/3.12 (Ubuntu 26.04 trae 3.14, para el que
   spaCy y CTranslate2 aún no publican ruedas), descarga un **Python 3.12
   portátil** de python-build-standalone en `/var/lib/more-news/ai/python` y verifica
   su SHA-256. Se puede forzar otra URL con `MORENEWS_PYTHON_URL`.
2. Crea el entorno virtual en `/var/lib/more-news/ai/venv` e instala torch (CPU),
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
sudo more-newsctl ai install-nvidia     # traductor en la GPU (necesita el pack IA)
sudo more-newsctl ai uninstall-nvidia   # vuelve a CPU
```

El comando comprueba el driver (`nvidia-smi`), instala cuBLAS y cuDNN en el
venv, elige el mejor `compute_type` que soporte la tarjeta y **hace una
traducción de prueba** con el modelo antes de tocar nada. Si la GPU no vale
(Maxwell o anterior, sin kernels de CTranslate2) avisa y deja el traductor en
CPU. Con GPU conviene un solo worker: `sudo more-newsctl workers 1`.

### Workers del traductor

Cada worker es un proceso con su propia copia de NLLB (~1,9 GB de pico). La
instancia 1 es `more-news-translator.service`; las demás son
`more-news-translator@N.service`. Se ajustan desde el panel (**System → Estado del
sistema**, botones − / + y la tabla en tiempo real), desde la consola:

```bash
sudo more-newsctl workers 3        # 3 workers
sudo more-newsctl workers status   # configurados vs. activos
```

o directamente con systemd (`sudo systemctl start more-news-translator@2`).
`more-news-server` reconcilia el número cada 30 s, así que el ajuste sobrevive a
reinicios. El API no arranca más de los que caben en la RAM libre (deja 2 GB de
margen y cuenta 1,9 GB por worker) y avisa cuando recorta.

### Rendimiento de la traducción

NLLB en CPU es el cuello de botella. Con la configuración por defecto (2 hilos)
el traductor procesa unas pocas noticias por minuto, mientras el ingestor añade
muchas más. La cola prioriza las noticias **más recientes**, así que lo nuevo se
traduce primero y el histórico puede tardar días.

En un equipo de 8 núcleos se puede subir el paralelismo sin tocar el paquete:

```bash
sudo systemctl edit more-news-translator
# [Service]
# Environment=CT2_INTRA_THREADS=4
# Environment=CT2_INTER_THREADS=2
sudo systemctl restart more-news-translator
```

Cada hilo extra consume CPU y memoria (el KV cache de CTranslate2 crece con
`MAX_SEQ_PER_CALL`, fijado en 8 ≈ 1,8 GiB de pico). En portátiles conviene
dejarlo en 2.

`TRANSLATOR_BATCH` (24 por defecto) es el número de noticias por lote: cada
worker escribe su métrica en `translation_stats` al cerrar un lote, así que
marca cada cuánto se refresca la tabla en tiempo real del panel (~30-60 s).

## Copias de seguridad, restauración y reset

```bash
sudo more-newsctl db backup                       # /var/lib/more-news/backups/more-news-<fecha>.dump
sudo more-newsctl db backup /ruta/copia.dump
sudo more-newsctl db restore /ruta/copia.dump     # pg_restore --clean
sudo more-newsctl db reset --yes                  # BORRA noticias y usuarios; recrea el esquema
sudo more-newsctl db apply                        # repara esquema/semillas si faltan
```

La copia es lógica (`pg_dump -Fc`) y sirve entre instalaciones compatibles. No
copies `PGDATA` entre sistemas.

También existen copias desde la propia aplicación (panel de administración).

## Mantenimiento

Las utilidades leen la configuración del entorno:

```bash
sudo -u morenews sh -c '. /etc/more-news/more-news.env; exec /usr/lib/more-news/bin/sanitize'
sudo -u morenews sh -c '. /etc/more-news/more-news.env; exec /usr/lib/more-news/bin/sanitize -apply -requeue'
sudo -u morenews sh -c '. /etc/more-news/more-news.env; exec /usr/lib/more-news/bin/entityscan'
sudo -u morenews sh -c '. /etc/more-news/more-news.env; exec /usr/lib/more-news/bin/entityscan -apply'
```

Logs:

```bash
more-newsctl logs more-news-server          # últimas 200 líneas
more-newsctl logs more-news-scraper -f      # seguir en vivo
journalctl -u more-news-postgres -n 100
```

## Desinstalar

```bash
sudo apt remove more-news      # para los servicios; conserva /var/lib/more-news y /etc/more-news
sudo apt purge more-news       # además borra /etc/more-news; los datos siguen en /var/lib/more-news
```

Para empezar de cero (borra noticias, usuarios, modelos y configuración):

```bash
sudo more-newsctl purge        # pide confirmación escribiendo BORRAR
sudo apt remove more-news
```

También se puede hacer a mano:

```bash
sudo rm -rf /var/lib/more-news /etc/more-news
sudo deluser --system morenews
```

Igual que en Windows, la desinstalación **nunca** borra la base de datos por su
cuenta.

## Construir el paquete

El paquete se construye desde `rss/` sin tocar el árbol original: el script
copia las fuentes a `rss/build/`, compila el frontend y los binarios Go con la
SPA embebida y ensambla el `.deb`.

```bash
./rss/build-deb.sh                # rss/dist/more-news_<versión>_amd64.deb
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

Detalle del empaquetado de Linux en
[`../rss/README.md`](../rss/README.md).

## Diferencias con la edición Windows

| | Windows | Linux |
|---|---|---|
| PostgreSQL | portable en `Program Files` | paquete del sistema, clúster privado |
| Caché | en memoria | en memoria |
| SPA | embebida (`-tags webui`) | embebida (`-tags webui`) |
| Servicios | WinSW | systemd |
| Ventana | WebView2 | WebKitGTK (o navegador) |
| Datos | `%ProgramData%\MoreNews` | `/var/lib/more-news` |

## Problemas frecuentes

| Síntoma | Diagnóstico |
|---|---|
| `more-news-postgres` no arranca | `journalctl -u more-news-postgres -n 100`; `ls -l /var/lib/more-news/pgdata` |
| `more-news-server` en bucle | `journalctl -u more-news-server -n 100`; suele ser `SECRET_KEY` vacío o la base caída |
| `/health` no responde | `more-newsctl verify`; mira la URL real con `more-newsctl url` |
| La SPA carga en blanco | Borra la caché del navegador; el binario sirve `index.html` para rutas de React Router |
| Error al aplicar el esquema | `/var/lib/more-news/logs/schema.log`; casi siempre falta `pgvector` |
| Quiero ver los logs de un worker | `sudo more-newsctl logs more-news-scraper -f` |
| Detección de idioma, NER, embeddings y traductor en «Parado» | Falta el pack de IA: `sudo more-newsctl ai install` |
| La App Center dice «potencialmente inseguro» | Es el aviso para cualquier `.deb` instalado a mano; publica el paquete en un repositorio APT firmado (`rss/build-apt-repo.sh`) |
| Tras actualizar no arranca | `sudo dpkg --configure -a` y revisa `journalctl -u more-news-server` |
| Falta pgvector | `sudo apt install postgresql-$(ls /usr/lib/postgresql \| sort -V \| tail -1)-pgvector` |

## Límites conocidos

- **TTS / noticiario por voz**: no se empaqueta (MeloTTS/Chatterbox/OpenVoice
  necesitan toolchain nativo y varios GB). Los endpoints `/api/tts/*` informan
  de que el servicio no está disponible; el resto de la aplicación funciona.
- **Modelos de IA**: no van dentro del `.deb`; se descargan con
  `more-newsctl ai install`. NLLB-200 distilled está bajo CC BY-NC 4.0: una
  distribución comercial necesita derechos compatibles o un modelo sustituto.
- **Arquitectura**: `amd64`. Para ARM64 hay que compilar con
  `ARCH=arm64 ./rss/build-deb.sh` y ajustar el nombre del paquete.
- **Un solo equipo**: la caché es en memoria, no hay `remote-worker` ni
  réplicas; para monitorización se puede apuntar un Prometheus externo al API.
- **Un solo release por base**: `schema.sql` se aplica solo sobre una base
  vacía. Un cambio de esquema requiere recrear la base o restaurar una copia.
