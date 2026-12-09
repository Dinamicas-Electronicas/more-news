# Qué es RSS2 (explicado con calma)

Este documento cuenta, sin entrar en detalles de programación, qué hace RSS2,
qué ocurre desde que un medio publica una noticia hasta que la ves en pantalla,
y qué puedes hacer en cada parte de la aplicación. Si solo quieres instalarlo,
el [`README`](../README.md) es más corto.

---

## 1. La idea en dos minutos

Un medio de comunicación publica sus noticias en un «canal» (RSS) al que
cualquiera puede suscribirse. RSS2 se suscribe a muchísimos canales a la vez,
recoge lo que publican y lo organiza en una sola aplicación.

El problema es que esos canales están en decenas de idiomas y producen más
noticias de las que una persona puede leer. RSS2 hace el trabajo pesado:

1. **Recoge** las noticias nuevas.
2. **Averigua en qué idioma están**.
3. **Las traduce al español** si hace falta.
4. **Entiende de qué hablan**: qué personas, organizaciones, lugares y temas
   aparecen.
5. **Las agrupa y relaciona** con otras noticias parecidas.
6. **Te las ofrece** ordenadas, con búsqueda, avisos y la opción de escucharlas.

Todo ocurre en tu ordenador. No hay una empresa en medio decidiendo qué ves.

---

## 2. El problema, con un poco más de detalle

Antes de RSS2, seguir la actualidad de verdad implica:

- Abrir diez o veinte webs cada mañana.
- Aceptar que lo que publica un medio en noruego, chino o árabe no lo vas a
  leer.
- Aguantar anuncios, ventanas que se mueven y vídeos que se reproducen solos.
- Depender de un algoritmo que decide qué es «importante» para ti, muchas veces
  para que pases más tiempo en una aplicación.

RSS2 no intenta sustituir a los medios: los lee por ti y te da el control. Tú
decides qué fuentes entran, qué temas te interesan y qué quieres guardar.

---

## 3. El recorrido de una noticia

Cuando un medio publica algo, esto es lo que ocurre dentro de RSS2:

### 3.1 Se recoge la noticia

RSS2 consulta cada canal cada pocos minutos. Si hay una noticia nueva, la
guarda con su título, resumen, enlace, fecha e imagen. Las fechas se normalizan
a hora universal (UTC) para que el orden sea correcto aunque el medio esté en
otro huso horario.

También limpia enlaces repetidos: la misma noticia con `https://www.medio.com/a`
y `http://medio.com/a` es la misma, y no se guarda dos veces.

### 3.2 Se descarga el artículo completo

Muchos canales solo publican un titular y un resumen. RSS2 visita la página de
la noticia y guarda el texto completo (si el medio lo permite), para que puedas
leerla sin salir de la aplicación.

### 3.3 Se detecta el idioma

Un pequeño detector mira el texto y decide si está en español, inglés, chino,
árabe, noruego… Esto es necesario para no traducir lo que ya está en español y
para saber desde qué idioma traducir.

### 3.4 Se traduce al español

Las noticias que no están en español entran en una cola de traducción. Un
modelo de traducción (NLLB, de Meta) las pasa al español. La cola prioriza las
noticias **más recientes**, así que lo que acaba de salir se traduce antes que
el archivo histórico.

La traducción es local: no se envía el texto a ningún servicio externo.

### 3.5 Se extraen personas, organizaciones y lugares

Un modelo de lenguaje (spaCy) lee la noticia y marca las entidades: «Pedro
Sánchez», «Naciones Unidas», «Ucrania», «el Banco Central Europeo». Con eso
RSS2 puede construir la página de cada entidad y avisarte cuando aparece mucho.

### 3.6 Se clasifica por tema y país

RSS2 asigna la noticia a categorías (Política, Economía, Tecnología, Deportes…)
y, cuando puede deducirlo, a un país. Eso alimenta los filtros de la portada.

### 3.7 Se calculan relaciones y vectores

Cada noticia se convierte en un «vector»: una representación matemática de su
significado. Dos noticias que hablan de lo mismo quedan cerca aunque usen
palabras distintas. Gracias a eso:

- Se muestran noticias relacionadas al final de cada artículo.
- La búsqueda puede encontrar por significado, no solo por coincidencia exacta
  de palabras.

### 3.8 Se generan alertas

RSS2 compara cuántas veces aparece una entidad en una hora con lo habitual en
esa misma entidad. Si un nombre aparece mucho más de lo normal, crea una
**alerta**. Así te enteras de un tema que está empezando a moverse sin tener
que estar mirando.

### 3.9 Todo queda listo

A partir de aquí puedes leer, buscar, filtrar, guardar y escuchar. La noticia
sigue actualizándose: si llega la traducción o se detectan más entidades, la
ficha se completa sola.

---

## 4. Las pantallas, una a una

La aplicación tiene una barra lateral con las secciones principales. Estas son
las más importantes.

### Portada

Es la vista de inicio. Muestra las noticias más recientes de todas las fuentes,
con filtros por categoría, país, idioma de origen y fecha. Cada tarjeta enseña
el titular traducido, el medio, la fecha y una imagen si el medio la publica.

### Noticias

El listado completo con paginación y filtros. Desde aquí se abre la ficha de
cada noticia, con el texto, el enlace al medio original, las noticias
relacionadas, las entidades mencionadas y los botones de favorito y listas.

### Buscar

La búsqueda tiene dos modos:

- **Textual**: busca las palabras que escribes en títulos y textos.
- **Semántica**: busca por significado. Si escribes «subida del gas», encuentra
  también noticias que hablan de «crisis energética» sin usar esas palabras.

Puedes guardar una búsqueda para repetirla más tarde con un clic.

### Populares y entidades

«Populares» muestra las personas, organizaciones y temas que más aparecen en el
corpus. Al entrar en una entidad ves su evolución en el tiempo, las noticias que
la mencionan y un gráfico de actividad. Es la forma más rápida de seguir un
tema sin tener que crear filtros a mano.

### Análisis

Vistas de conjunto: qué temas dominan, cómo evoluciona la actividad, qué
noticias se están agrupando en un mismo acontecimiento.

### Alertas

Lista de avisos generados automáticamente cuando una entidad se dispara. Cada
alerta enlaza a las noticias de esa hora concreta, que es lo que hizo saltar el
aviso. Puedes marcarlas como leídas o descartarlas.

### Feeds (fuentes)

Aquí se gestionan los canales. Puedes:

- Ver los que vienen incluidos (más de 1.600, organizados por país y tema).
- Añadir uno nuevo con su dirección RSS.
- Activarlo o desactivarlo sin borrarlo.
- Importar y exportar la lista completa.
- Buscar por nombre, descripción o dirección.
- Marcar un canal como «ya traducido» si publica directamente en español.
- Borrar canales (con confirmación, porque borra también sus noticias).

### Favoritos y listas

- **Favoritos**: un corazón en cada noticia. Es tu marcador rápido.
- **Listas**: agrupaciones con nombre («Para el lunes», «Investigación»,
  «Tecnología») para organizar lecturas.
- **Sugerencias**: RSS2 propone noticias parecidas a lo que guardas.

### Noticiario (voz)

Permite crear un boletín hablado:

1. Buscas las noticias que quieres incluir.
2. RSS2 prepara un guion ordenado.
3. Lo revisas y lo ajustas.
4. Se genera el audio con una voz.
5. Puedes escucharlo o descargarlo.

Esta función es opcional y no está incluida en todas las ediciones (ver
[`TTS.md`](TTS.md)).

### System (administración)

Solo para administradores. Muestra:

- Cuántas traducciones hay pendientes, hechas y con error, y a qué ritmo van.
- El uso de CPU, memoria y disco.
- El estado de cada servicio (API, ingesta, scraper, descubrimiento, temas,
  Wikipedia, agrupación de eventos, traducción, entidades, embeddings).
- Botones para parar, arrancar o reiniciar cada servicio.
- Configuración del traductor y detección de GPU.

### Usuarios y cuenta

- La primera cuenta que se crea es la de administrador.
- El administrador puede crear más usuarios, promoverlos o quitarlos.
- Cada usuario tiene su cuenta, sus favoritos y sus listas.

---

## 5. Conceptos que conviene conocer

### ¿Qué es RSS?

RSS es un formato muy sencillo que usan los medios para publicar sus novedades.
Es como una lista de correo, pero en un archivo que cualquier programa puede
leer. Al «suscribirte» a un canal RSS no das tus datos a nadie: solo guardas su
dirección.

### ¿Qué significa «traducido»?

En RSS2, una noticia está «traducida» cuando su texto ya está disponible en
español, bien porque el medio publica en español, bien porque el traductor la
ha convertido. No es lo mismo que «tener una fila en la tabla de
traducciones»: las noticias que ya nacen en español no necesitan traducción y
también cuentan como listas.

### ¿Por qué las noticias nuevas se traducen antes que las viejas?

Porque la cola ordena por fecha descendente. Tiene sentido: lo que acaba de
pasar es lo que más te interesa. El archivo histórico se traduce poco a poco y,
en un equipo modesto, puede tardar días. Es una limitación física del modelo de
traducción en CPU, no un fallo.

### ¿Qué es la búsqueda semántica?

Es buscar por lo que quieres decir, no por las palabras exactas. Cada noticia se
convierte en un vector; tu búsqueda también. Las noticias cuyo vector está más
cerca del tuyo son las que aparecen. Por eso encuentra sinónimos y formas
distintas de contar lo mismo.

### ¿Qué es una alerta?

Un aviso automático cuando una entidad (una persona, un lugar, una
organización) aparece mucho más de lo habitual en una hora. No es una noticia
elegida a mano: es una señal estadística de que algo se está moviendo.

---

## 6. Las tres formas de usar RSS2

| Edición | Para quién | Cómo se instala |
|---|---|---|
| **Windows nativa** | Uso normal en un PC con Windows 11 | Instalador `.msi` |
| **Linux nativa** | Uso normal en Ubuntu | Paquete `.deb` |
| **Servidor (Docker)** | Publicarlo en un servidor para varias personas | `docker compose` |

Las tres comparten el mismo código y la misma interfaz. Las ediciones nativas
no usan Docker: la base de datos y los procesos corren directamente en el
equipo. La edición de servidor es la que se usa para una instalación
multi-usuario publicada en internet.

Documentación técnica de cada una:

- [`WINDOWS.md`](WINDOWS.md)
- [`LINUX.md`](LINUX.md)
- [`INSTALACION-COMPLETA.md`](INSTALACION-COMPLETA.md)
- [`../specs/00-architecture`](../specs/00-architecture)

---

## 7. Lo que RSS2 no hace

Para que no haya sorpresas:

- **No publica nada**: es un lector, no un medio.
- **No inventa noticias ni resúmenes**: recoge lo que otros publican y, como
  mucho, lo traduce y lo agrupa.
- **No vende tus datos**: no hay cuentas externas ni telemetría.
- **No garantiza leer todos los medios**: algunos bloquean la descarga del
  artículo completo o cambian su canal sin avisar. En ese caso se queda el
  titular y el resumen que sí publican.
- **No traduce instantáneamente todo el archivo**: en CPU, un equipo doméstico
  tarda en vaciar una cola grande.
- **El noticiario por voz no está en todas las ediciones**: en Linux no se
  incluye; en Windows es opcional.

---

## 8. Glosario

| Término | Qué es |
|---|---|
| **Feed / canal** | La dirección desde la que un medio publica sus noticias |
| **RSS / Atom** | Los dos formatos habituales de esos canales |
| **Ingesta** | El proceso de leer los canales y guardar lo nuevo |
| **Scraper** | El proceso que visita la web de la noticia para bajar el texto completo |
| **NER** | Reconocimiento de nombres de personas, organizaciones y lugares |
| **Embedding / vector** | Representación numérica del significado de un texto |
| **Entidad** | Una persona, organización, lugar o tema concreto |
| **Alerta** | Aviso de actividad anormal de una entidad |
| **Noticiario** | Boletín hablado creado a partir de noticias |
| **Servicio** | Un proceso que corre en segundo plano (ingesta, traducción, API…) |
| **Puerto** | La «puerta» por la que habla un programa en tu equipo (`8080`, `55432`…) |

---

¿Te has quedado con ganas de más? La guía técnica de tu sistema
([Windows](WINDOWS.md) o [Linux](LINUX.md)) explica rutas, servicios y
comandos. Y si quieres ver cómo está hecho por dentro, en
[`../specs/`](../specs/) están los documentos de diseño.
