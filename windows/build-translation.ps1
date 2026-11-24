# SPDX-License-Identifier: MIT
param(
    [Parameter(Mandatory)][string]$Output,
    [Parameter(Mandatory)][string]$PythonArchive,
    [Parameter(Mandatory)][string]$BuildPython,
    [Parameter(Mandatory)][string]$ModelDirectory
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$repo = Split-Path -Parent $PSScriptRoot
$root = (Resolve-Path -LiteralPath (New-Item -ItemType Directory -Path $Output).FullName).Path
$python = Join-Path $root 'python.exe'
$dependencies = Join-Path $root 'Lib\site-packages'
Expand-Archive -LiteralPath $PythonArchive -DestinationPath $root
$pth = @(Get-ChildItem -LiteralPath $root -Filter 'python*._pth')
if ($pth.Count -ne 1) { throw 'Se necesita el ZIP oficial de Python embebido x64.' }
Set-Content -LiteralPath $pth[0].FullName -Encoding ascii -Value @(
    ($pth[0].BaseName + '.zip'), '.', 'Lib\site-packages', 'import site'
)
& $BuildPython -m pip install --disable-pip-version-check --target $dependencies `
    'psycopg2-binary==2.9.10' 'langdetect==1.0.9' 'numpy==1.26.4' `
    'transformers==5.23.0' 'sentencepiece==0.2.3' 'ctranslate2==4.9.1'
if ($LASTEXITCODE -ne 0) { throw 'No se pudieron preparar las dependencias de traducción.' }

$appWorkers = Join-Path $root 'app\workers'
$translator = Join-Path $root 'translator'
$models = Join-Path $root 'models'
New-Item -ItemType Directory -Path $appWorkers, $translator, $models | Out-Null
Copy-Item -LiteralPath (Join-Path $repo 'workers\langdetect_worker.py') -Destination $appWorkers
Copy-Item -LiteralPath (Join-Path $repo 'translator\workers') -Destination $translator -Recurse
foreach ($model in @('nllb-ct2', 'nllb-tokenizer')) {
    Copy-Item -LiteralPath (Join-Path $ModelDirectory $model) -Destination $models -Recurse
}
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'run-worker.py') -Destination $root

$env:HF_HUB_OFFLINE = '1'
$env:USE_TORCH = '0'
$env:CT2_MODEL_PATH = Join-Path $models 'nllb-ct2'
$env:CT2_TOKENIZER_PATH = Join-Path $models 'nllb-tokenizer'
& $python -c "import sys; sys.path.insert(0,sys.argv[1]); from workers import ctranslator_worker as worker; from langdetect import detect; assert detect('Esta noticia explica la economia de Madrid.') == 'es'; original='The city council approved a new housing plan.'; translated=worker.translate_texts('en','es',[original])[0]; assert translated and translated != original; print(translated)" $translator
if ($LASTEXITCODE -ne 0) { throw 'El traductor no pudo traducir con los modelos locales.' }
Set-Content -LiteralPath (Join-Path $root 'TRANSLATION_ONLY') -Value '1' -Encoding ascii
