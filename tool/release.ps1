# Release de ELA Academy
#
# Compila Windows (instalador Inno Setup) y Android (APK), calcula los hashes y
# genera `build/release/latest.json`. Con -Upload lo publica en Cloudflare R2.
#
# Uso:
#   pwsh -File tool/release.ps1                       # compila y genera manifiesto
#   pwsh -File tool/release.ps1 -SkipBuild            # solo empaqueta lo ya compilado
#   pwsh -File tool/release.ps1 -Upload               # además sube a R2
#   pwsh -File tool/release.ps1 -MinSupported 1.0.0   # fuerza actualización por debajo
#
# Requisitos para -Upload: `npx wrangler` autenticado y el bucket creado.

[CmdletBinding()]
param(
    [switch]$SkipBuild,
    [switch]$SkipWindows,
    [switch]$SkipAndroid,
    [switch]$Upload,
    [string]$Bucket = 'ela-updates',
    [string]$BaseUrl = 'https://ela-academy-flutter.pedroluisnfc.workers.dev/updates',
    [string]$MinSupported = '1.0.0'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$outDir = Join-Path $root 'build\release'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

function Get-AppVersion {
    $line = Get-Content (Join-Path $root 'pubspec.yaml') |
        Where-Object { $_ -match '^version:\s*(.+)$' } |
        Select-Object -First 1
    if (-not $line) { throw 'No se encontró "version:" en pubspec.yaml' }
    $spec = ($line -replace '^version:\s*', '').Trim()
    $parts = $spec.Split('+')
    $build = if ($parts.Length -gt 1) { [int]$parts[1] } else { 1 }
    return [pscustomobject]@{ Name = $parts[0]; Build = $build }
}

function Get-ChangelogNotes([string]$version) {
    $file = Join-Path $root 'CHANGELOG.md'
    if (-not (Test-Path $file)) { return @() }
    $notes = @()
    $inside = $false
    foreach ($line in Get-Content $file) {
        if (-not $inside) {
            if ($line -match "^##\s*\[?$([regex]::Escape($version))") { $inside = $true }
            continue
        }
        if ($line -match '^##\s') { break }
        if ($line -match '^\s*[-*]\s+(.+)$') { $notes += $Matches[1].Trim() }
    }
    return $notes
}

function Get-Sha256([string]$path) {
    return (Get-FileHash -Algorithm SHA256 -Path $path).Hash.ToLower()
}

$app = Get-AppVersion
$version = $app.Name
$build = $app.Build
Write-Host "Version $version (build $build)" -ForegroundColor Cyan

# ── 1. Compilación ────────────────────────────────────────────────────────────

if (-not $SkipBuild) {
    if (-not $SkipWindows) {
        Write-Host 'Compilando Windows...' -ForegroundColor Cyan
        & flutter build windows --release
        if ($LASTEXITCODE -ne 0) { throw 'flutter build windows falló' }
    }
    if (-not $SkipAndroid) {
        Write-Host 'Compilando Android...' -ForegroundColor Cyan
        & flutter build apk --release
        if ($LASTEXITCODE -ne 0) { throw 'flutter build apk falló' }
    }
}

# ── 2. Instalador de Windows (Inno Setup) ─────────────────────────────────────

$setupPath = $null
if (-not $SkipWindows) {
    $iscc = @(
        (Join-Path $env:ProgramFiles 'Inno Setup 6\ISCC.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe')
    ) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1

    if (-not $iscc) {
        throw 'Inno Setup 6 no está instalado (ISCC.exe). Instálalo desde jrsoftware.org/isdl.php'
    }

    Write-Host 'Generando instalador...' -ForegroundColor Cyan
    & $iscc "/DAppVersion=$version" (Join-Path $root 'installer\ela_academy.iss')
    if ($LASTEXITCODE -ne 0) { throw 'ISCC falló' }

    $built = Join-Path $root "build\installer\ELA-Academy-$version-setup.exe"
    if (-not (Test-Path $built)) { throw "No se generó el instalador: $built" }
    $setupPath = Join-Path $outDir (Split-Path $built -Leaf)
    Copy-Item $built $setupPath -Force
}

# ── 3. APK de Android ─────────────────────────────────────────────────────────

$apkPath = $null
if (-not $SkipAndroid) {
    $apk = Join-Path $root 'build\app\outputs\flutter-apk\app-release.apk'
    if (-not (Test-Path $apk)) { throw "No se encontró el APK: $apk" }
    $apkPath = Join-Path $outDir "ELA-Academy-$version.apk"
    Copy-Item $apk $apkPath -Force
}

# ── 4. Manifiesto ─────────────────────────────────────────────────────────────

$manifest = [ordered]@{
    version       = $version
    build         = $build
    min_supported = $MinSupported
    released_at   = (Get-Date -Format 'yyyy-MM-dd')
    notes         = @(Get-ChangelogNotes $version)
}

if ($setupPath) {
    $manifest.windows = [ordered]@{
        url    = "$BaseUrl/$(Split-Path $setupPath -Leaf)"
        sha256 = Get-Sha256 $setupPath
        size   = (Get-Item $setupPath).Length
    }
}
if ($apkPath) {
    $manifest.android = [ordered]@{
        url          = "$BaseUrl/$(Split-Path $apkPath -Leaf)"
        sha256       = Get-Sha256 $apkPath
        size         = (Get-Item $apkPath).Length
        version_code = $build
    }
}

$manifestPath = Join-Path $outDir 'latest.json'
$manifest | ConvertTo-Json -Depth 6 | Set-Content -Path $manifestPath -Encoding utf8
Write-Host "Manifiesto: $manifestPath" -ForegroundColor Green
Get-Content $manifestPath

# ── 5. Publicación en R2 ──────────────────────────────────────────────────────

if ($Upload) {
    Write-Host "Subiendo a R2 (bucket $Bucket)..." -ForegroundColor Cyan
    foreach ($file in @($setupPath, $apkPath, $manifestPath)) {
        if (-not $file) { continue }
        $key = "$Bucket/$(Split-Path $file -Leaf)"
        & npx wrangler r2 object put $key --file $file --remote
        if ($LASTEXITCODE -ne 0) { throw "wrangler falló al subir $file" }
    }
    Write-Host 'Publicado.' -ForegroundColor Green
} else {
    Write-Host 'Sin -Upload: los archivos quedaron en build\release para subirlos a mano.' -ForegroundColor Yellow
}
