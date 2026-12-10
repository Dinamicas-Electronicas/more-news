# Instalación del paquete de IA (Windows y Linux)

Guía paso a paso para instalar el **pack de IA** de More News: detección de
idioma, reconocimiento de entidades (NER), búsqueda semántica (embeddings) y
traducción automática al español con NLLB-200.

La edición **Linux** descarga el pack con un comando (`more-newsctl ai install`).
La edición **Windows** lo construye e incluye durante el empaquetado
(`windows\build-ai.ps1`); esta guía explica también cómo añadirlo a una
instalación que ya existe.

> El resto de More News funciona sin el pack: ingesta RSS, lectura, búsqueda
> literal, favoritos, alertas y panel de administración. Sin IA no hay
> traducción automática, ni NER, ni búsqueda por significado.

---

## Índice

- [Qué incluye el pack](#qué-incluye-el-pack)
- [Requisitos](#requisitos)
- [Windows](#windows)
  - [Construir el instalador con IA](#construir-el-instalador-con-ia)
  - [Añadir IA a una instalación existente](#añadir-ia-a-una-instalación-existente)
  - [Verificar la instalación](#verificar-la-instalación-windows)
  - [GPU NVIDIA](#gpu-nvidia-en-windows)
- [Linux (Ubuntu)](#linux-ubuntu)
  - [Instalar el pack](#instalar-el-pack)
  - [Estado, desactivar y desinstalar](#estado-desactivar-y-desinstalar)
  - [Verificar la instalación](#verificar-la-instalación-linux)
  - [GPU NVIDIA](#gpu-nvidia-en-linux)
- [Instalación sin conexión](#instalación-sin-conexión)
- [Problemas frecuentes](#problemas-frecuentes)
- [Dónde se guarda cada cosa](#dónde-se-guarda-cada-cosa)
- [Licencias de los modelos](#licencias-de-los-modelos)

---

## Qué incluye el pack

| Componente | Qué aporta | Tamaño aproximado |
|---|---|---|
| `langdetect` | Detecta el idioma de cada noticia | < 1 MB |
| spaCy `es_core_news_lg` + `en_core_web_lg` | NER: personas, lugares y organizaciones | ~1,5 GB |
| `paraphrase-multilingual-MiniLM-L12-v2` | Embeddings para búsqueda semántica | ~470 MB |
| NLLB-200 distilled 600M → CTranslate2 int8 | Traducción al español | ~600-700 MB (más espacio temporal al convertir) |
| Python y librerías (torch CPU, sentence-transformers, CTranslate2…) | Entorno de ejecución de los workers | ~1,5-2 GB |

En total: **~5-6 GB de descarga** y **~6-8 GB en disco**; el pack de IA completo
(incluido TTS, experimental) supera los 10 GB.

En Linux los modelos viven en `/var/lib/more-news/ai/`; en Windows, en
`C:\Program Files\MoreNews\ai\`. No se descargan en cada arranque: los workers
funcionan con `HF_HUB_OFFLINE=1` una vez instalados.

---

## Requisitos

| | Windows | Linux |
|---|---|---|
| Sistema | Windows 11 x64 | Ubuntu 24.04 o posterior, x86_64 |
| Memoria | 8 GB recomendados con IA | 8 GB recomendados con IA |
| Disco libre | ~10 GB (16 GB para compilar el instalador) | ~10 GB |
| Conexión | Sí, para descargar modelos (una vez) | Sí, para descargar modelos (una vez) |
| Permisos | Administrador | `sudo` |

Herramientas para **compilar** el pack en Windows (no en el equipo de destino):

- Go 1.26+, Node 24+ y Git (los comprueba `preparar-entorno.ps1`).
- Visual Studio Build Tools con `VCTools` (algunas ruedas nativas).
- Inno Setup 6 o 7 solo si vas a generar el `.exe` legacy.
- Python no hace falta instalarlo a mano: `build-ai.ps1` usa el Python 3.11
  **embebible** oficial.

Puedes comprobar el entorno con:

```powershell
.\preparar-entorno.ps1              # solo comprueba
.\preparar-entorno.ps1 -Instalar    # instala lo que falte con winget (admin)
```

---

## Windows

El pack de IA se genera dentro del *payload* de la aplicación
(`dist\windows\payload-*\ai\`) y el instalador registra cuatro servicios:

| Servicio | Función |
|---|---|
| `MoreNewsLangdetect` | Detección de idioma |
| `MoreNewsNER` | Reconocimiento de entidades |
| `MoreNewsEmbeddings` | Vectores para búsqueda semántica |
| `MoreNewsTranslator` | Traducción NLLB (CPU por defecto) |

### Construir el instalador con IA

La IA viene **activada por defecto** (`-WithAI` vale `$true`). Basta con:

```powershell
# Núcleo (se abre en el navegador) + IA, sin ventana WebView2
.\windows\build.ps1 -CoreOnly

# Escritorio completo + IA (necesita un runtime WebView2)
.\windows\build.ps1 -WebViewDir "C:\Program Files (x86)\Microsoft\EdgeWebView\Application\<versión>"

# Escritorio + IA + TTS (experimental)
.\windows\build.ps1 -WebViewDir "..." -WithTTS
```

Para construir **solo el pack de IA**, sin frontend, Go ni instalador:

```powershell
# Deja el resultado en dist\windows\payload\ai
.\windows\build-ai.ps1

# Solo dependencias, sin descargar modelos (instalación ligera)
.\windows\build-ai.ps1 -SkipModels

# Otra carpeta de destino
.\windows\build-ai.ps1 -Payload D:\more-news-payload
```

Opciones útiles de `build-ai.ps1`:

| Parámetro | Efecto |
|---|---|
| `-Payload <ruta>` | Carpeta donde crear `ai\` (por defecto `dist\windows\payload`) |
| `-SkipModels` | Instala Python y librerías, pero no descarga modelos |
| `-WithTTS` | Añade MeloTTS, OpenVoice y Chatterbox (experimental, +2-4 GB) |
| `-PythonVersion 3.11.9` | Versión del Python embebible |
| `-TorchVersion 2.15.0` | Versión de torch CPU |

El script descarga el Python embebible, instala `torch` desde el índice CPU,
instala `windows\requirements-win.txt`, copia los workers, descarga los modelos
de spaCy y embeddings, convierte NLLB a CTranslate2 int8 y ejecuta
`windows\verify-ai.py` para comprobar la inferencia **sin conexión**.

> El MSI con IA completa pesa ~2,2-2,6 GB y supera el límite de 2 GiB por
> *asset* de GitHub Releases. Para distribuir la variante con IA usa el
> instalador online por componentes (`windows\build-online.ps1`) o un host
> propio.

### Añadir IA a una instalación existente

Si ya instalaste More News sin IA y quieres añadirla sin reinstalar todo:

1. **Compila el pack en el repositorio** (en un equipo con las herramientas de
   build y conexión):

   ```powershell
   .\windows\build-ai.ps1 -Payload .\dist\windows\payload-ai
   ```

2. **Detén los servicios** (PowerShell como administrador):

   ```powershell
   & "$env:ProgramFiles\MoreNews\bin\more-newsctl.exe" services stop all
   # o: Get-Service 'MoreNews*' | Stop-Service
   ```

3. **Copia la carpeta `ai`** al directorio de la aplicación:

   ```powershell
   Copy-Item .\dist\windows\payload-ai\ai "$env:ProgramFiles\MoreNews\ai" -Recurse -Force
   ```

4. **Registra los servicios de IA** (administrador):

   ```powershell
   & "$env:ProgramFiles\MoreNews\bin\more-newsctl.exe" install --in-place --app-dir "$env:ProgramFiles\MoreNews"
   ```

   La alternativa legacy con Inno Setup es:

   ```powershell
   powershell -ExecutionPolicy Bypass -File "$env:ProgramFiles\MoreNews\install.ps1" -AppDir "$env:ProgramFiles\MoreNews"
   ```

5. **Arranca y comprueba**:

   ```powershell
   & "$env:ProgramFiles\MoreNews\bin\more-newsctl.exe" services start all
   ```

El registro solo crea los servicios de IA si existe `ai\python.exe` y los
modelos requeridos (`nllb-ct2\model.bin`, `nllb-tokenizer\tokenizer_config.json`
y, si no es la variante `TRANSLATION_ONLY`, `embeddings\modules.json`).

### Verificar la instalación (Windows)

```powershell
# Diagnóstico completo de servicios, base, esquema y SPA (admin)
powershell -ExecutionPolicy Bypass -File "$env:ProgramFiles\MoreNews\verify.ps1" -AppDir "$env:ProgramFiles\MoreNews"

# Inferencia real con los modelos locales, sin red
$env:HF_HUB_OFFLINE = "1"
& "$env:ProgramFiles\MoreNews\ai\python.exe" .\windows\verify-ai.py "$env:ProgramFiles\MoreNews\ai\models"
```

`verify-ai.py` debe imprimir:

```
Local inference passed: language detection, NER, embeddings and translation
```

Comprueba también los servicios en `services.msc` o con:

```powershell
Get-Service 'MoreNewsLangdetect','MoreNewsNER','MoreNewsEmbeddings','MoreNewsTranslator'
```

Y en la aplicación, **System → Estado del sistema**: las cuatro tarjetas de IA
deben aparecer como activas, no como «Parado».

### GPU NVIDIA en Windows

Por defecto el traductor usa CPU (`CT2_DEVICE=cpu`, `CT2_COMPUTE_TYPE=int8`).
Para usar una GPU NVIDIA:

1. Publica un ZIP con las DLL de CUDA/cuBLAS/cuDNN en una URL accesible.
2. Define en el entorno del servicio `MoreNewsServer`:
   `MORENEWS_GPU_PACK_URL=https://.../more-news-gpu-pack.zip` y,
   opcionalmente, `MORENEWS_GPU_PACK_SHA256=<sha256>`.
3. En **System → GPU**, pulsa **Preparar GPU**. El backend descarga, verifica el
   hash, extrae en `%ProgramData%\MoreNews\gpu\cuda` y configura el traductor con
   `CT2_DEVICE=cuda` y `CT2_COMPUTE_TYPE=int8_float16`.

La GPU debe ser compatible con CTranslate2 (driver 535+ y 4 GB de VRAM como
mínimo). Si no lo es, el traductor se queda en CPU.

---

## Linux (Ubuntu)

### Instalar el pack

Requisito previo: el paquete `.deb` ya instalado.

```bash
# 1) Instala la aplicación (si aún no está)
sudo apt install ./more-news_<versión>_amd64.deb

# 2) Instala el pack de IA (~6 GB, 20-40 minutos)
sudo more-newsctl ai install

# 3) Comprueba el estado
sudo more-newsctl ai status
```

Qué hace `more-newsctl ai install`:

1. Si el sistema no tiene Python 3.11/3.12 (Ubuntu 26.04 trae 3.14, para el que
   spaCy y CTranslate2 todavía no publican ruedas), descarga un **Python 3.12
   portátil** de python-build-standalone en `/var/lib/more-news/ai/python` y
   verifica su SHA-256. Se puede forzar otra URL con `MORENEWS_PYTHON_URL`.
2. Crea el entorno virtual en `/var/lib/more-news/ai/venv` e instala `torch`
   (CPU), spaCy, sentence-transformers, CTranslate2 y sentencepiece según
   `/usr/lib/more-news/ai/requirements-linux.txt`.
3. Descarga `es_core_news_lg`, `en_core_web_lg`, el modelo de embeddings y
   convierte NLLB-200 distilled a CTranslate2 int8.
4. Activa las unidades systemd `more-news-langdetect`, `more-news-ner`,
   `more-news-embeddings` y `more-news-translator`, y la feature flag
   `sql_translation_scheduler`.

Mientras el pack no esté instalado, esas unidades se saltan por
`ConditionPathExists` y el resto de la aplicación funciona igual.

### Estado, desactivar y desinstalar

```bash
sudo more-newsctl ai status          # qué hay instalado
sudo more-newsctl ai disable         # detiene y desactiva los workers (conserva ficheros)
sudo more-newsctl ai install         # repara/reinstala lo que falte
```

Para volver a activarlos tras `disable`, reinicia los servicios:

```bash
sudo systemctl enable --now more-news-langdetect more-news-ner \
    more-news-embeddings more-news-translator
```

### Verificar la instalación (Linux)

```bash
sudo more-newsctl verify            # servicios, /health, SPA, pgvector, esquema y conteos
sudo more-newsctl ai status
systemctl status more-news-langdetect more-news-ner more-news-embeddings more-news-translator
```

Inferencia real con los modelos locales y sin red:

```bash
sudo -u more-news /var/lib/more-news/ai/venv/bin/python \
  /var/lib/more-news/ai/verify-ai.py /var/lib/more-news/ai/models
```

> Si el script no está en el paquete, usa el del repositorio:
> `windows/verify-ai.py` es portable (solo necesita los modelos y las
> librerías del venv).

### GPU NVIDIA en Linux

```bash
sudo more-newsctl ai install-nvidia     # requiere el pack de IA ya instalado
sudo more-newsctl ai uninstall-nvidia   # vuelve a CPU
```

`install-nvidia` comprueba el driver (`nvidia-smi`), instala `nvidia-cublas-cu12`
y `nvidia-cudnn-cu12` en el venv, elige el mejor `compute_type` que soporte la
tarjeta y hace una **traducción de prueba** antes de tocar nada. Si la GPU es
demasiado antigua (Maxwell o anterior), avisa y deja el traductor en CPU.

Con GPU conviene un solo worker:

```bash
sudo more-newsctl workers 1
```

### Workers del traductor

Cada worker es un proceso con su propia copia de NLLB (~1,9 GB de pico). La
instancia 1 es `more-news-translator.service`; las demás,
`more-news-translator@N.service`.

```bash
sudo more-newsctl workers 3        # 3 workers
sudo more-newsctl workers status   # configurados vs. activos
```

El API no arranca más workers de los que caben en la RAM libre (deja 2 GB de
margen y cuenta ~1,9 GB por worker).

---

## Instalación sin conexión

### Windows

El pack se compila una vez en un equipo con Internet y luego se copia:

1. En el equipo con red: `.\windows\build-ai.ps1 -Payload .\dist\windows\payload-ai`.
2. Copia la carpeta `dist\windows\payload-ai\ai` al equipo destino.
3. Sigue los pasos de [Añadir IA a una instalación existente](#añadir-ia-a-una-instalación-existente).
4. Los workers arrancan con `HF_HUB_OFFLINE=1`: no vuelven a descargar nada.

También puedes usar el instalador online con `-Offline -LocalDir` si tienes el
payload completo por componentes (ver [`INSTALACION-COMPLETA.md`](INSTALACION-COMPLETA.md)).

### Linux

`more-newsctl ai install` necesita Internet para descargar modelos y ruedas. No
hay un modo *offline* oficial. Como alternativa, instala el pack en un equipo
con red y copia `/var/lib/more-news/ai/` completo (venv, modelos y caché HF) al
mismo equipo de destino; después activa los servicios. Respeta permisos
(`more-news:more-news`) y la misma arquitectura (x86_64) y versión de Python.

---

## Problemas frecuentes

| Sintoma | Causa probable | Solución |
|---|---|---|
| En **System → Estado** las cuatro tarjetas de IA están «Parado» | Falta el pack | Linux: `sudo more-newsctl ai install`. Windows: instala/copia `ai\` y ejecuta `install --in-place` |
| `more-newsctl ai install` falla al crear el venv | Python del sistema incompatible | Deja que descargue el Python 3.12 portátil; no borres `/var/lib/more-news/ai/python` a medias |
| `preshed` rompe la carga de spaCy | `preshed 3.0.14` es incompatible | Usa la versión fijada `preshed==3.0.13` del requirements |
| La búsqueda semántica da 500 al principio | El worker de embeddings aún carga el modelo (~3 min) | Espera; no es un fallo de instalación |
| La traducción no avanza | Cola larga o pack a medio instalar | Revisa `more-newsctl ai status` / servicios; las noticias nuevas se traducen primero |
| `build-ai.ps1` falla instalando torch | Sin acceso al índice CPU de PyTorch | Comprueba red/proxy; prueba otra versión con `-TorchVersion` |
| `build-ai.ps1` falla descargando spaCy | Sin salida a GitHub | Comprueba red/proxy; los wheels se descargan de GitHub Releases |
| Windows: faltan DLL al arrancar el traductor | Sin runtime MSVC | Reinstala desde el instalador oficial; copia las DLL de `VC\Redist` si compilas a mano |
| GPU: «no kernel image is available» | GPU demasiado antigua para CTranslate2 | Vuelve a CPU con `ai uninstall-nvidia` |
| Poco disco durante la instalación | Modelos + extracción temporal | Libera ~16 GB; la caché de modelos del build está en `%LOCALAPPDATA%\more-news\cache\hf-build` |

Logs:

- Windows: `C:\ProgramData\MoreNews\logs\` y `bootstrap\MoreNewsBootstrap.*.log`.
- Linux: `journalctl -u more-news-<servicio>` y `/var/lib/more-news/logs/`.

---

## Dónde se guarda cada cosa

### Windows

| Ruta | Contenido |
|---|---|
| `C:\Program Files\MoreNews\ai\python.exe` | Python embebible |
| `C:\Program Files\MoreNews\ai\app\workers\` | Código de los workers |
| `C:\Program Files\MoreNews\ai\translator\` | Traductor NLLB |
| `C:\Program Files\MoreNews\ai\models\embeddings\` | Modelo de embeddings |
| `C:\Program Files\MoreNews\ai\models\nllb-ct2\` | NLLB convertido a CTranslate2 |
| `C:\Program Files\MoreNews\ai\models\nllb-tokenizer\` | Tokenizador NLLB |
| `C:\Program Files\MoreNews\ai\models\hf\` | Caché de Hugging Face |
| `C:\Program Files\MoreNews\ai\TTS_INSTALLED` | Marcador de TTS (si existe) |

### Linux

| Ruta | Contenido |
|---|---|
| `/var/lib/more-news/ai/venv/` | Entorno virtual del pack |
| `/var/lib/more-news/ai/python/` | Python portátil (si hizo falta) |
| `/var/lib/more-news/ai/models/` | spaCy, embeddings y NLLB |
| `/var/lib/more-news/ai/hf-cache/` | Caché de Hugging Face |
| `/usr/lib/more-news/ai/` | Código de workers y `requirements-linux.txt` |
| `/etc/more-news/more-news.env` | Configuración (incluye `TARGET_LANGS`, `CT2_*`) |

---

## Licencias de los modelos

- **NLLB-200 distilled 600M** está bajo **CC BY-NC 4.0**: uso no comercial. Una
  distribución comercial necesita derechos compatibles o un modelo sustituto.
- **spaCy** y **sentence-transformers** usan licencias permisivas (MIT/Apache-2.0);
  consulta cada modelo en Hugging Face.
- El código de More News es **MIT** (ver [`LICENSE`](../LICENSE)).

---

© 2026 Dinámicas Electrónicas · <dinamicas.electronicas@gmail.com> · Licencia MIT
