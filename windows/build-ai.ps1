# More News — construye el "AI pack" para Windows (Python embeddable + modelos).
#
#   powershell -ExecutionPolicy Bypass -File windows\build-ai.ps1
#   ... -WithTTS                      # anade MeloTTS/Chatterbox/OpenVoice
#   ... -SkipModels                   # solo dependencias (instalacion ligera)
#
# Se ejecuta desde windows\build.ps1. Tamaño tipico:
#   base (langdetect+NER+embeddings) ~1,5-2 GB
#   traductor NLLB                    ~2,4 GB
#   TTS                               ~2-4 GB
#
# Requisitos: Visual C++ Build Tools (algunas ruedas), 10+ GB libres.

param(
    [string]$PythonVersion = "3.11.9",
    # Los workers no usan torchaudio; se instala solo torch desde el indice CPU.
    [string]$TorchVersion = "2.15.0",
    [string]$Payload = "",
    [switch]$WithTTS,
    [switch]$SkipModels
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

$Root = Resolve-Path (Join-Path $PSScriptRoot "..")
if (-not $Payload) { $Payload = Join-Path $Root "dist\windows\payload" }

$AiDir   = Join-Path $Payload "ai"
$Py       = Join-Path $AiDir "python.exe"
$Work     = Join-Path $Root "dist\windows\work"
$Models   = Join-Path $AiDir "models"

function Step([string]$m) { Write-Host "`n== $m" -ForegroundColor Cyan }

New-Item -ItemType Directory -Force -Path $AiDir, $Work, $Models | Out-Null

# --- 1) Python embeddable -----------------------------------------------------
if (-not (Test-Path $Py)) {
    Step "Instalando Python $PythonVersion embeddable"
    $zip = Join-Path $Work "python-$PythonVersion-embed-amd64.zip"
    if (-not (Test-Path $zip)) {
        Invoke-WebRequest -UseBasicParsing `
            -Uri "https://www.python.org/ftp/python/$PythonVersion/python-$PythonVersion-embed-amd64.zip" `
            -OutFile $zip
    }
    Expand-Archive -Path $zip -DestinationPath $AiDir -Force

    # El zip embeddable no incluye site-packages ni pip.
    $pth = Get-ChildItem $AiDir -Filter "python*._pth" | Select-Object -First 1
    if ($pth) {
        @"
python$($PythonVersion.Split('.')[0])$($PythonVersion.Split('.')[1]).zip
.
Lib\site-packages
import site
"@ | Set-Content -Path $pth.FullName -Encoding ascii
    }

}

& $Py -c "import importlib.util, sys; sys.exit(importlib.util.find_spec('pip') is None)"
if ($LASTEXITCODE -ne 0) {
    $getPip = Join-Path $Work "get-pip.py"
    if (-not (Test-Path $getPip)) {
        Invoke-WebRequest -UseBasicParsing -Uri "https://bootstrap.pypa.io/get-pip.py" -OutFile $getPip
    }
    & $Py $getPip
    if ($LASTEXITCODE -ne 0) { throw "get-pip fallo" }
}

Step "Actualizando pip"
& $Py -m pip install --upgrade pip
if ($LASTEXITCODE -ne 0) { throw "pip upgrade fallo" }

# --- 2) dependencias base -----------------------------------------------------
Step "Instalando torch CPU $TorchVersion"
& $Py -m pip install --index-url https://download.pytorch.org/whl/cpu "torch==$TorchVersion+cpu"
if ($LASTEXITCODE -ne 0) { throw "torch $TorchVersion CPU fallo" }

Step "Instalando dependencias del AI pack"
& $Py -m pip install -r (Join-Path $PSScriptRoot "requirements-win.txt")
if ($LASTEXITCODE -ne 0) { throw "requirements-win fallo" }

# --- 3) codigo de los workers --------------------------------------------------
Step "Copiando workers"
$AiApp = Join-Path $AiDir "app"
New-Item -ItemType Directory -Force -Path $AiApp | Out-Null
$workerSource = Join-Path $Root 'workers'
$workerTarget = Join-Path $AiApp 'workers'
New-Item -ItemType Directory -Path $workerTarget -Force | Out-Null
Get-ChildItem -LiteralPath $workerSource -Exclude '__pycache__', 'tests' |
    Copy-Item -Destination $workerTarget -Recurse -Force
Copy-Item (Join-Path $Root "entity_config.json") (Join-Path $AiApp "entity_config.json")
Copy-Item (Join-Path $PSScriptRoot 'run-worker.py') $AiDir -Force

$AiTr = Join-Path $AiDir "translator"
if (Test-Path $AiTr) { Remove-Item $AiTr -Recurse -Force }
New-Item -ItemType Directory -Force -Path $AiTr | Out-Null
Copy-Item (Join-Path $Root "translator\workers") (Join-Path $AiTr "workers") -Recurse

# --- 4) modelos ----------------------------------------------------------------
if (-not $SkipModels) {
    Step "Descargando modelos spaCy (NER)"
    foreach ($model in @('es_core_news_lg', 'en_core_web_lg')) {
        $version = '3.8.0'
        $wheelName = "$model-$version-py3-none-any.whl"
        $wheel = Join-Path $Work $wheelName
        if (-not (Test-Path -LiteralPath $wheel)) {
            $source = "https://github.com/explosion/spacy-models/releases/download/$model-$version/$wheelName"
            & curl.exe --fail --location --retry 3 --silent --show-error --output "$wheel.part" $source
            if ($LASTEXITCODE -ne 0) { throw "No se pudo descargar $model" }
            Move-Item -LiteralPath "$wheel.part" -Destination $wheel
        }
        & $Py -m pip install --no-deps $wheel
        if ($LASTEXITCODE -ne 0) { throw "No se pudo instalar $model" }
    }

    Step "Descargando modelo de embeddings"
    # La cache de Hugging Face no debe vivir en OneDrive: la sincronizacion
    # puede dejar el snapshot a medias y el modelo no carga. Se usa una ruta
    # local y se descarga el snapshot completo antes de instanciarlo.
    $env:HF_HOME = Join-Path $env:LOCALAPPDATA 'more-news\cache\hf-build'
    $env:HF_HUB_DISABLE_SYMLINKS_WARNING = '1'
    & $Py -c "import sys; from huggingface_hub import snapshot_download; from sentence_transformers import SentenceTransformer; p = snapshot_download(sys.argv[2], cache_dir=sys.argv[3]); SentenceTransformer(p, device='cpu').save_pretrained(sys.argv[1])" (Join-Path $Models 'embeddings') 'sentence-transformers/paraphrase-multilingual-MiniLM-L12-v2' $env:HF_HOME
    if ($LASTEXITCODE -ne 0) { throw "modelo de embeddings fallo" }

    Step "Convirtiendo NLLB a CTranslate2 (~2,4 GB)"
    $env:CT2_MODEL_PATH = Join-Path $Models "nllb-ct2"
    $env:UNIVERSAL_MODEL = "facebook/nllb-200-distilled-600M"
    $env:CT2_COMPUTE_TYPE = "int8"
    $previousPath = $env:Path
    try {
        $env:Path = "$(Join-Path $AiDir 'Scripts');$previousPath"
        & $Py (Join-Path $AiDir 'run-worker.py') translator workers.prepare_model
        if ($LASTEXITCODE -ne 0) { throw "prepare_model fallo" }
    } finally {
        $env:Path = $previousPath
    }
    & $Py -c "import sys; from transformers import AutoTokenizer; AutoTokenizer.from_pretrained(sys.argv[1]).save_pretrained(sys.argv[2])" $env:UNIVERSAL_MODEL (Join-Path $Models 'nllb-tokenizer')
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo empaquetar el tokenizador NLLB' }

    Step "Verificando inferencia con los modelos locales"
    $previousOffline = $env:HF_HUB_OFFLINE
    try {
        $env:HF_HUB_OFFLINE = '1'
        & $Py (Join-Path $PSScriptRoot 'verify-ai.py') $Models
        if ($LASTEXITCODE -ne 0) { throw 'No funcionan todos los modelos locales' }
    } finally {
        $env:HF_HUB_OFFLINE = $previousOffline
    }
}

# --- 5) TTS opcional -----------------------------------------------------------
if ($WithTTS) {
    if ($SkipModels) { throw 'WithTTS requiere empaquetar los modelos.' }
    Step "Instalando TTS (experimental)"
    $ttsMarker = Join-Path $AiDir "TTS_INSTALLED"
    if (Test-Path -LiteralPath $ttsMarker) { Remove-Item -LiteralPath $ttsMarker -Force }
    & $Py -m pip install "git+https://github.com/myshell-ai/MeloTTS.git"
    if ($LASTEXITCODE -ne 0) { throw "No se pudo instalar MeloTTS" }
    # `unidic` completo rompe el segmentador.
    & $Py -m pip uninstall -y unidic
    if ($LASTEXITCODE -ne 0) { throw "No se pudo desinstalar unidic" }
    & $Py -m pip install --no-deps "git+https://github.com/myshell-ai/OpenVoice.git"
    if ($LASTEXITCODE -ne 0) { throw "No se pudo instalar OpenVoice" }
    & $Py -m pip install --no-deps "git+https://github.com/resemble-ai/chatterbox.git"
    if ($LASTEXITCODE -ne 0) { throw "No se pudo instalar Chatterbox" }
    & $Py -m pip install -r (Join-Path $PSScriptRoot 'requirements-win.txt') `
        -r (Join-Path $PSScriptRoot 'requirements-tts-win.txt')
    if ($LASTEXITCODE -ne 0) { throw "No se pudieron instalar las dependencias de TTS" }
    & $Py -c "import MeCab; MeCab.Tagger(); import melo.api, openvoice.api; from chatterbox.mtl_tts import ChatterboxMultilingualTTS"
    if ($LASTEXITCODE -ne 0) { throw "No se pudieron cargar todos los motores TTS" }

    Step "Preparando los pesos y datos locales de TTS"
    $git = (Get-Command git.exe -CommandType Application | Select-Object -First 1).Source
    $bash = Join-Path (Split-Path -Parent (Split-Path -Parent $git)) 'bin\bash.exe'
    if (-not (Test-Path -LiteralPath $bash)) { throw 'No se encontro Git Bash para preparar los pesos de TTS.' }
    $env:MORENEWS_TTS_MODELS_DIR = $Models.Replace('\', '/')
    $env:MORENEWS_TTS_NATIVE_BUILD = '1'
    $env:HF_HOME = Join-Path $Models 'hf'
    $env:NLTK_DATA = Join-Path $Models 'nltk'
    Push-Location $Root
    try {
        & $bash ./scripts/prepare_tts_models.sh
        if ($LASTEXITCODE -ne 0) { throw 'No se pudieron obtener los pesos de Chatterbox y OpenVoice.' }
    } finally {
        Pop-Location
    }
    & $Py -c "import os, sys, nltk; sys.exit(not all(nltk.download(name, download_dir=os.environ['NLTK_DATA'], quiet=True, raise_on_error=True) for name in ('averaged_perceptron_tagger', 'averaged_perceptron_tagger_eng', 'cmudict')))"
    if ($LASTEXITCODE -ne 0) { throw 'No se pudieron empaquetar los datos NLTK.' }
    & $Py -c "import sys; from huggingface_hub import hf_hub_download; hf_hub_download(repo_id='ResembleAI/chatterbox', filename='Cangjie5_TC.json', cache_dir=sys.argv[1]); from melo.api import TTS; TTS(language='ES', device='cpu')" (Join-Path $Models 'chatterbox')
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo preparar la cache de los motores de voz.' }

    Step "Verificando que los tres motores de voz generan WAV localmente"
    $previousOffline = $env:HF_HUB_OFFLINE
    try {
        $env:HF_HUB_OFFLINE = '1'
        $env:TTS_DEVICE = 'cpu'
        $env:TTS_CHATTERBOX_MODEL_DIR = Join-Path $Models 'chatterbox'
        $env:TTS_OPENVOICE_MODEL_DIR = Join-Path $Models 'openvoice'
        $env:TTS_TMP_DIR = Join-Path $Work 'tts-smoke'
        New-Item -ItemType Directory -Path $env:TTS_TMP_DIR -Force | Out-Null
        & $Py (Join-Path $PSScriptRoot 'verify-tts.py') $workerTarget
        if ($LASTEXITCODE -ne 0) { throw 'Al menos un motor TTS no pudo generar audio local.' }
    } finally {
        $env:HF_HUB_OFFLINE = $previousOffline
    }
    Set-Content -Path $ttsMarker -Value "1" -Encoding ascii
}

Step "AI pack listo en $AiDir"
& $Py -c "import sys; print(sys.version)"
