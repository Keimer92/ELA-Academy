# Release de ELA Academy
#
# Compila Windows (instalador Inno Setup) y Android (APK), calcula los hashes y
# genera `build/release/latest.json`. Con -Upload lo publica en Codeberg usando
# el sistema universal de Compass Go (`--task publish-release`).
#
# Uso:
#   pwsh -File tool/release.ps1                       # compila y genera manifiesto
#   pwsh -File tool/release.ps1 -SkipBuild            # solo empaqueta lo ya compilado
#   pwsh -File tool/release.ps1 -Upload               # además publica el release en Codeberg
#   pwsh -File tool/release.ps1 -MinSupported 1.0.0   # fuerza actualización por debajo
#
# Si compilas desde Compass Go, usa -SkipBuild (y -SkipAndroid si solo hiciste
# Windows): el script empaqueta lo que Compass Go dejó en build\ y lo publica.
#
# Requisitos para -Upload: `compass-go.exe` en el PATH (o en COMPASS_GO_BIN) con
# la sesión de Codeberg iniciada (Menús → Codeberg en Compass Go).

[CmdletBinding()]
param(
    [switch]$SkipBuild,
    [switch]$SkipWindows,
    [switch]$SkipAndroid,
    [switch]$Upload,
    [string]$BaseUrl = 'https://github.com/Keimer92/ELA-Academy/releases/latest/download',
    [string]$MinSupported = '1.0.0'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$outDir = Join-Path $root 'build\release'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

function Get-DerivedBuild([string]$ver) {
    $nums = @($ver -split '[.+-]' | Select-Object -First 3 | ForEach-Object {
        if ($_ -match '^\d+$') { [int]$_ } else { 0 }
    })
    while ($nums.Count -lt 3) { $nums += 0 }
    $d = $nums[0] * 10000 + $nums[1] * 100 + $nums[2]
    if ($d -gt 0) { return $d } else { return 1 }
}

function Get-AppVersion {
    $line = Get-Content (Join-Path $root 'pubspec.yaml') |
        Where-Object { $_ -match '^version:\s*(.+)$' } |
        Select-Object -First 1
    if (-not $line) { throw 'No se encontró "version:" en pubspec.yaml' }
    $spec = ($line -replace '^version:\s*', '').Trim()
    $parts = $spec.Split('+')
    $ver = ($parts[0] -split '[-+]')[0]
    $build = if ($parts.Length -gt 1 -and $parts[1] -match '^\d+$' -and [int]$parts[1] -gt 0) {
        [int]$parts[1]
    } else {
        Get-DerivedBuild $ver
    }
    return [pscustomobject]@{ Name = $ver; Build = $build }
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
        & flutter build windows --release --build-name=$version --build-number=$build
        if ($LASTEXITCODE -ne 0) { throw 'flutter build windows falló' }
    }
    if (-not $SkipAndroid) {
        Write-Host 'Compilando Android...' -ForegroundColor Cyan
        & flutter build apk --release --build-name=$version --build-number=$build
        if ($LASTEXITCODE -ne 0) { throw 'flutter build apk falló' }
    }
}

# ── 2. Instalador de Windows (Inno Setup) ─────────────────────────────────────

$setupPath = $null
if (-not $SkipWindows) {
    # Inno Setup 7 primero, luego 6; si cambia el nombre de la carpeta en una
    # versión futura, se busca cualquier "Inno Setup *".
    $candidates = @(
        (Join-Path $env:ProgramFiles 'Inno Setup 7\ISCC.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 7\ISCC.exe'),
        (Join-Path $env:ProgramFiles 'Inno Setup 6\ISCC.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe')
    )
    $candidates += @(
        Get-ChildItem -Path $env:ProgramFiles, ${env:ProgramFiles(x86)} -Filter 'Inno Setup *' -Directory -ErrorAction SilentlyContinue |
            ForEach-Object { Join-Path $_.FullName 'ISCC.exe' }
    )
    $iscc = $candidates | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1

    if (-not $iscc) {
        throw 'Inno Setup no está instalado (ISCC.exe). Instálalo desde jrsoftware.org/isdl.php'
    }
    Write-Host "Inno Setup: $iscc" -ForegroundColor DarkGray

    # Con -SkipBuild se empaqueta lo que haya en Release. Si falta el bundle
    # (data\flutter_assets) el instalador saldría roto, así que se corta aquí.
    $releaseDir = Join-Path $root 'build\windows\x64\runner\Release'
    if (-not (Test-Path (Join-Path $releaseDir 'data\flutter_assets'))) {
        throw "No hay build de Windows en $releaseDir. Compila primero (Compass Go o 'flutter build windows --release')."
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
# Si ya hay un manifiesto de esta misma versión con la entrada de Linux
# (generada por tool/release_linux.sh), se conserva: este script solo produce
# paquetes de Windows y Android.
if (Test-Path $manifestPath) {
    try {
        $prev = Get-Content $manifestPath -Raw | ConvertFrom-Json
        if ($prev.version -eq $version -and $prev.linux) {
            $manifest.linux = [ordered]@{
                url    = $prev.linux.url
                sha256 = $prev.linux.sha256
                size   = $prev.linux.size
            }
        }
    } catch { }
}
$manifest | ConvertTo-Json -Depth 6 | Set-Content -Path $manifestPath -Encoding utf8
Write-Host "Manifiesto: $manifestPath" -ForegroundColor Green
Get-Content $manifestPath

# ── 5. Publicación en Codeberg (Compass Go) ───────────────────────────────────

if ($Upload) {
    $compass = $env:COMPASS_GO_BIN
    if (-not $compass) {
        $cmd = Get-Command compass-go.exe -ErrorAction SilentlyContinue
        if (-not $cmd) { $cmd = Get-Command compass-go -ErrorAction SilentlyContinue }
        if ($cmd) { $compass = $cmd.Source }
    }
    if (-not $compass -or -not (Test-Path $compass)) {
        throw 'No se encontró compass-go. Instálalo o define COMPASS_GO_BIN con la ruta al ejecutable.'
    }
    Write-Host 'Publicando release en Codeberg con Compass Go...' -ForegroundColor Cyan
    & $compass --task publish-release --path $root
    if ($LASTEXITCODE -ne 0) { throw 'Compass Go falló al publicar el release' }
    Write-Host 'Publicado: https://github.com/Keimer92/ELA-Academy/releases/latest/download/latest.json' -ForegroundColor Green
} else {
    Write-Host 'Sin -Upload: los archivos quedaron en build\release. Publícalos con la card Publicar de Compass Go o con -Upload.' -ForegroundColor Yellow
}
