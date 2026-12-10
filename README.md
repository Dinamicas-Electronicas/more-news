# More News · Las noticias del mundo, en español y en tu ordenador

**More News** reúne las noticias de cientos de medios internacionales, las ordena,
las traduce al español y te deja buscar, seguir temas, recibir avisos y hasta
escuchar un resumen. Todo funciona en tu propio equipo: no depende de una web
de terceros ni de una cuenta en la nube.

> **En una frase:** un lector de noticias que trabaja para ti. Él lee por ti
> cientos de medios, en muchos idiomas, y te deja lo importante en el idioma
> que entiendes.

---

## Índice

- [¿Qué hace More News?](#qué-hace-more-news)
- [¿Por qué existe?](#por-qué-existe)
- [Cómo se lanza en Windows](#cómo-se-lanza-en-windows)
- [Cómo se lanza en Linux (Ubuntu)](#cómo-se-lanza-en-linux-ubuntu)
- [Primeros pasos (5 minutos)](#primeros-pasos-5-minutos)
- [¿Qué necesito?](#qué-necesito)
- [Tus datos y tu privacidad](#tus-datos-y-tu-privacidad)
- [Actualizar y desinstalar](#actualizar-y-desinstalar)
- [Problemas frecuentes](#problemas-frecuentes)
- [Documentación](#documentación)
- [Licencia y autoría](#licencia-y-autoría)

---

## ¿Qué hace More News?

More News se suscribe por ti a los canales de noticias de muchos medios (lo que se
llama **RSS**: una forma que tienen las webs de publicar sus titulares). Cada
poco tiempo visita esos canales, recoge lo nuevo y lo deja preparado para ti.

Con las noticias ya dentro, More News:

- **Traduce al español** las que vienen en otro idioma.
- **Detecta de qué hablan**: personas, organizaciones, lugares y temas.
- **Agrupa lo que va del mismo asunto**, para que no veas veinte veces la misma
  historia.
- **Busca por significado**, no solo por palabras exactas: si buscas «crisis
  energética» también encuentra noticias que hablan de la subida del gas.
- **Avisa cuando algo se dispara**: si un nombre aparece de repente mucho más
  de lo normal, crea una alerta.
- **Te deja guardar** noticias favoritas, listas propias y búsquedas para
  volver a ellas.
- **Prepara un noticiario** con las noticias que elijas y lo convierte en audio
  (función opcional).

Todo se ve en una página web que se abre en tu navegador, o en una ventana
propia de la aplicación, y escucha **solo en tu equipo** (no se publica en
internet).

## ¿Por qué existe?

Leer la actualidad hoy es incómodo: decenas de webs, idiomas distintos,
ventanas emergentes, vídeos que se reproducen solos y algoritmos que deciden
por ti qué es importante. Y si el medio publica en otro idioma, directamente
no lo lees.

More News propone lo contrario:

- **Tú eliges las fuentes** (o empiezas con las que ya vienen incluidas).
- **Tú decides el orden**: lo más reciente, lo más comentado, lo que tú has
  guardado.
- **No hay publicidad ni recomendaciones de una plataforma**: la aplicación es
  tuya y los datos se quedan en tu ordenador.
- **El idioma deja de ser una barrera**: lo que se publica en noruego, chino o
  árabe llega a tu pantalla en español.

Está pensado para periodistas, estudiantes, investigadores, gente curiosa y
cualquiera que quiera enterarse de verdad de lo que pasa, sin depender de lo
que un algoritmo le enseñe.

## Cómo se lanza en Windows

More News para Windows se instala como cualquier programa: con un instalador y un
acceso en el menú de inicio.

1. Descarga el instalador desde la página de *Releases* del repositorio:
   `MoreNews-Desktop-<versión>-x64.msi` (ventana propia) o
   `MoreNews-Core-<versión>-x64.msi` (se abre en el navegador).
2. Haz doble clic en el archivo y sigue el asistente. Windows puede pedir
   permiso de administrador: es normal, porque instala servicios del sistema.
3. Al terminar, abre **More News** desde el menú de inicio (o el acceso del
   escritorio).
4. La primera vez se abre en `http://127.0.0.1:8080`. **El primer usuario que se
   registre será el administrador.**
5. No hace falta configurar nada más: la base de datos, el buscador y los
   procesos de traducción se instalan y arrancan solos.

Si usas la variante `Core`, abre esa dirección en tu navegador. Los datos se
guardan en `C:\ProgramData\MoreNews` y **no se borran** al desinstalar.

La guía detallada de Windows (requisitos, variantes, instalación sin conexión,
reparación y desinstalación) está en
[`docs/WINDOWS.md`](docs/WINDOWS.md).

## Cómo se lanza en Linux (Ubuntu)

More News para Linux se instala con un único archivo `.deb`, como cualquier programa
de Ubuntu.

1. Descarga el paquete desde *Releases*: `more-news-<versión>-amd64.deb`.
2. Instálalo con `apt` (no con `dpkg -i`, para que descargue lo que le falta):

   ```bash
   sudo apt install ./more-news_1.2.0_amd64.deb
   ```

3. Al terminar, abre **More News** desde el menú de aplicaciones o entra en
   `http://127.0.0.1:8080`. Si ese puerto ya está ocupado por otro programa,
   el instalador elige el siguiente libre (8081, 8082…) y lo deja escrito; para
   saber la dirección exacta:

   ```bash
   more-newsctl url
   ```

4. **El primer usuario que se registre será el administrador.**
5. La traducción, el reconocimiento de entidades y la búsqueda semántica son
   opcionales y se instalan aparte (descargan varios GB de modelos):

   ```bash
   sudo more-newsctl ai install
   ```

Los datos se guardan en `/var/lib/more-news` y **no se borran** al desinstalar.
Puedes comprobar el estado en cualquier momento con:

```bash
more-newsctl status
sudo more-newsctl verify
```

La guía detallada de Linux (servicios, puertos, configuración, copias de
seguridad y compilación del paquete) está en [`docs/LINUX.md`](docs/LINUX.md).

## Primeros pasos (5 minutos)

1. **Crea tu cuenta.** La primera cuenta es la de administrador. Elige usuario
   y contraseña; no se envía nada a ningún servidor.
2. **Mira la portada.** Verás las noticias más recientes de todas las fuentes,
   ya traducidas al español cuando haga falta.
3. **Filtra por tema o país** con las categorías y los filtros de la cabecera.
4. **Busca** lo que te interese. Prueba una frase normal, no solo palabras
   sueltas: More News busca por significado.
5. **Añade tus propias fuentes** en *Feeds* si echas de menos algún medio. Con
   la dirección de su canal RSS basta.
6. **Guarda lo que quieras leer después** con el corazón (favoritos) o crea una
   lista.
7. **Revisa las alertas** de vez en cuando: te avisan de temas que se están
   moviendo más de lo habitual.

## ¿Qué necesito?

| | Windows | Linux |
|---|---|---|
| Sistema | Windows 11 de 64 bits | Ubuntu 24.04 o posterior, 64 bits |
| Memoria | 4 GB (8 GB con IA) | 4 GB (8 GB con IA) |
| Disco | ~1 GB sin IA; ~10 GB con IA | ~1 GB sin IA; ~10 GB con IA |
| Conexión | Solo para leer los medios y Wikipedia | Solo para leer los medios y Wikipedia |

La traducción, la búsqueda semántica y el reconocimiento de entidades funcionan
**sin conexión** una vez descargados los modelos. Solo necesitan internet la
lectura de los medios, el scraping de artículos y Wikipedia.

## Tus datos y tu privacidad

- La aplicación escucha únicamente en `127.0.0.1` (tu propio ordenador). Nadie
  de tu red puede entrar.
- No hay registro en ningún servicio externo, ni telemetría, ni publicidad.
- Las noticias, las traducciones, los usuarios, los favoritos y los audios se
  quedan en tu disco.
- Las contraseñas se guardan cifradas (hash) y los secretos se generan
  aleatoriamente al instalar.
- Puedes hacer copias de seguridad y restaurarlas desde la propia aplicación o
  con `more-newsctl db backup` en Linux.

## Actualizar y desinstalar

**Windows:** ejecuta el instalador nuevo encima del anterior. Conserva la base
de datos, los usuarios y la configuración. Para desinstalar, usa *Configuración
→ Aplicaciones → More News*; `C:\ProgramData\MoreNews` se conserva.

**Linux:**

```bash
sudo apt install ./more-news_<versión>_amd64.deb   # actualizar
sudo apt remove more-news                          # desinstalar (conserva datos)
sudo apt purge more-news                           # además borra /etc/more-news
```

Para borrar también las noticias y los modelos (empezar de cero):

```bash
sudo rm -rf /var/lib/more-news && sudo deluser --system morenews
```

## Problemas frecuentes

| Qué ves | Qué puedes hacer |
|---|---|
| La página no abre | Comprueba la dirección con `more-newsctl url` (Linux) o mira si el puerto 8080 está ocupado |
| «El puerto está ocupado» al instalar | Cierra el otro programa o cambia `SERVER_PORT` en `/etc/more-news/more-news.env` y ejecuta `sudo dpkg --configure more-news` |
| No aparecen noticias nuevas | Revisa que el servicio de ingesta esté activo: `more-newsctl status` |
| La traducción no avanza | Es normal al principio: hay una cola larga. Las noticias más recientes se traducen primero |
| Quiero ver los errores | `sudo more-newsctl logs more-news-server -f` (Linux) o los `.log` de `C:\ProgramData\MoreNews\logs` (Windows) |
| He olvidado la contraseña | Restaura una copia de seguridad o recrea la base (perderás usuarios y noticias) |

## Documentación

- [`docs/QUE-ES-MORE-NEWS.md`](docs/QUE-ES-MORE-NEWS.md) — qué hace el programa con más
  detalle, pantalla por pantalla, explicado sin tecnicismos.
- [`docs/LINUX.md`](docs/LINUX.md) — guía técnica de la edición Linux.
- [`docs/WINDOWS.md`](docs/WINDOWS.md) — guía técnica de la edición Windows.
- [`docs/INSTALACION-COMPLETA.md`](docs/INSTALACION-COMPLETA.md) — instalación
  por componentes y modo sin conexión.
- [`docs/INSTALACION-IA.md`](docs/INSTALACION-IA.md) — instalación del paquete
  de IA (idioma, NER, embeddings y traducción) en Windows y Linux.
- [`docs/TTS.md`](docs/TTS.md) — el noticiario por voz.
- [`specs/`](specs/) — documentos de diseño y decisiones técnicas.
- [`rss/README.md`](rss/README.md) — cómo se construye el paquete `.deb`.

## Licencia y autoría

Desarrollado por **Dinámicas Electrónicas**
<dinamicas.electronicas@gmail.com>.

Licencia **MIT**: puedes usar, copiar, modificar y distribuir el programa,
manteniendo el aviso de autoría. Consulta [`LICENSE`](LICENSE).
