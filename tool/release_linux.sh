#!/usr/bin/env bash
# Release de ELA Academy para Linux y Android (desde Linux)
#
# Compila el bundle de Linux y/o el APK de Android, los empaqueta, calcula sus
# hashes y actualiza build/release/latest.json conservando las demás entradas
# (p. ej. `windows` generada por tool/release.ps1). Con --upload lo publica en
# Codeberg mediante el sistema universal de Compass Go (`--task publish-release`).
#
# Uso:
#   tool/release_linux.sh                        # compila Linux y Android y genera manifiesto
#   tool/release_linux.sh --skip-build           # solo empaqueta lo ya compilado
#   tool/release_linux.sh --skip-android         # solo Linux
#   tool/release_linux.sh --skip-linux           # solo Android
#   tool/release_linux.sh --upload               # además publica el release en Codeberg
#   tool/release_linux.sh --min-supported 1.0.0  # fuerza actualización por debajo
#
# Requisitos para --upload: el binario `compass-go` en el PATH (o en
# ~/.local/bin, o en COMPASS_GO_BIN) con la sesión de Codeberg iniciada
# (Menús → Codeberg en Compass Go).

set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
OUT="$ROOT/build/release"
BASE_URL="${BASE_URL:-https://github.com/Keimer92/ELA-Academy/releases/latest/download}"
MIN_SUPPORTED="1.0.0"
SKIP_BUILD=0
SKIP_LINUX=0
SKIP_ANDROID=0
UPLOAD=0

while [ $# -gt 0 ]; do
  case "$1" in
    --skip-build) SKIP_BUILD=1 ;;
    --skip-linux) SKIP_LINUX=1 ;;
    --skip-android) SKIP_ANDROID=1 ;;
    --upload) UPLOAD=1 ;;
    --min-supported) MIN_SUPPORTED="$2"; shift ;;
    --base-url) BASE_URL="$2"; shift ;;
    -h|--help) sed -n '2,17p' "$0"; exit 0 ;;
    *) echo "Opción desconocida: $1" >&2; exit 1 ;;
  esac
  shift
done

if [ "$SKIP_LINUX" -eq 1 ] && [ "$SKIP_ANDROID" -eq 1 ]; then
  echo 'Nada que empaquetar: --skip-linux y --skip-android a la vez.' >&2
  exit 1
fi

mkdir -p "$OUT"

# ── 1. Versión ───────────────────────────────────────────────────────────────

VERSION_SPEC=$(awk '/^version:/{print $2; exit}' "$ROOT/pubspec.yaml")
if [ -z "$VERSION_SPEC" ]; then
  echo 'No se encontró "version:" en pubspec.yaml' >&2
  exit 1
fi
VERSION="${VERSION_SPEC%%+*}"
VERSION="${VERSION%%[-+]*}"
BUILD="${VERSION_SPEC##*+}"
if [ "$BUILD" = "$VERSION_SPEC" ] || ! [[ "$BUILD" =~ ^[0-9]+$ ]] || [ "$BUILD" -le 0 ]; then
  IFS=. read -r V_MAJ V_MIN V_PAT <<< "$VERSION"
  V_MAJ=${V_MAJ:-0}; V_MIN=${V_MIN:-0}; V_PAT=${V_PAT:-0}
  BUILD=$(( V_MAJ * 10000 + V_MIN * 100 + V_PAT ))
  [ "$BUILD" -le 0 ] && BUILD=1
fi
echo "Versión $VERSION (build $BUILD)"

# ── 2. Compilación ───────────────────────────────────────────────────────────

if [ "$SKIP_BUILD" -eq 0 ]; then
  if [ "$SKIP_LINUX" -eq 0 ]; then
    echo 'Compilando Linux...'
    (cd "$ROOT" && flutter build linux --release --build-name "$VERSION" --build-number "$BUILD")
  fi
  if [ "$SKIP_ANDROID" -eq 0 ]; then
    echo 'Compilando Android...'
    (cd "$ROOT" && flutter build apk --release --build-name "$VERSION" --build-number "$BUILD")
  fi
fi

# ── 3. Paquete de Linux ──────────────────────────────────────────────────────

LINUX_ENTRY=""
if [ "$SKIP_LINUX" -eq 0 ]; then
  BUNDLE="$ROOT/build/linux/x64/release/bundle"
  if [ ! -x "$BUNDLE/ela_academy" ]; then
    echo "No hay build de Linux en $BUNDLE. Compila primero (o usa --skip-build tras compilar)." >&2
    exit 1
  fi

  PKG_NAME="ELA-Academy-$VERSION-linux-x64.tar.gz"
  PKG="$OUT/$PKG_NAME"
  tar -C "$BUNDLE" -czf "$PKG" .
  SHA=$(sha256sum "$PKG" | awk '{print $1}')
  SIZE=$(stat -c%s "$PKG")
  echo "Paquete Linux: $PKG ($SIZE bytes)"

  LINUX_ENTRY=$(jq -n \
    --arg url "$BASE_URL/$PKG_NAME" \
    --arg sha "$SHA" \
    --argjson size "$SIZE" \
    '{url: $url, sha256: $sha, size: $size}')
fi

# ── 4. Paquete de Android ────────────────────────────────────────────────────

ANDROID_ENTRY=""
if [ "$SKIP_ANDROID" -eq 0 ]; then
  APK_SRC="$ROOT/build/app/outputs/flutter-apk/app-release.apk"
  if [ ! -f "$APK_SRC" ]; then
    echo "No hay APK release en $APK_SRC. Compila primero (o usa --skip-build tras compilar)." >&2
    exit 1
  fi

  APK_NAME="ELA-Academy-$VERSION.apk"
  APK="$OUT/$APK_NAME"
  cp "$APK_SRC" "$APK"
  SHA=$(sha256sum "$APK" | awk '{print $1}')
  SIZE=$(stat -c%s "$APK")
  echo "Paquete Android: $APK ($SIZE bytes)"

  ANDROID_ENTRY=$(jq -n \
    --arg url "$BASE_URL/$APK_NAME" \
    --arg sha "$SHA" \
    --argjson size "$SIZE" \
    --argjson vc "$BUILD" \
    '{url: $url, sha256: $sha, size: $size, version_code: $vc}')
fi

# ── 5. Manifiesto ────────────────────────────────────────────────────────────

NOTES=$(awk -v v="$VERSION" '
  $0 ~ "^##[[:space:]]*\\[?" v { inside=1; next }
  inside && /^##[[:space:]]/ { exit }
  inside && /^[[:space:]]*[-*][[:space:]]+/ {
    sub(/^[[:space:]]*[-*][[:space:]]+/, ""); print
  }
' "$ROOT/CHANGELOG.md" | jq -R -s 'split("\n") | map(select(length > 0))')

MANIFEST="$OUT/latest.json"

if [ -f "$MANIFEST" ]; then
  EXISTING_VERSION=$(jq -r '.version // empty' "$MANIFEST")
  if [ -n "$EXISTING_VERSION" ] && [ "$EXISTING_VERSION" != "$VERSION" ]; then
    echo "El manifiesto existente es de la versión $EXISTING_VERSION y este release es $VERSION." >&2
    echo "Publica todas las plataformas con la misma versión o borra $MANIFEST." >&2
    exit 1
  fi
  if [ -n "$LINUX_ENTRY" ]; then
    jq --argjson linux "$LINUX_ENTRY" '.linux = $linux' "$MANIFEST" > "$MANIFEST.tmp"
    mv "$MANIFEST.tmp" "$MANIFEST"
  fi
  if [ -n "$ANDROID_ENTRY" ]; then
    jq --argjson android "$ANDROID_ENTRY" '.android = $android' "$MANIFEST" > "$MANIFEST.tmp"
    mv "$MANIFEST.tmp" "$MANIFEST"
  fi
else
  jq -n \
    --arg version "$VERSION" \
    --argjson build "$BUILD" \
    --arg min "$MIN_SUPPORTED" \
    --arg date "$(date +%Y-%m-%d)" \
    --argjson notes "$NOTES" \
    --argjson linux "${LINUX_ENTRY:-null}" \
    --argjson android "${ANDROID_ENTRY:-null}" \
    '{version: $version, build: $build, min_supported: $min,
      released_at: $date, notes: $notes}
     + (if $linux != null then {linux: $linux} else {} end)
     + (if $android != null then {android: $android} else {} end)' > "$MANIFEST"
fi
echo "Manifiesto: $MANIFEST"
cat "$MANIFEST"

# ── 6. Publicación en Codeberg (Compass Go) ──────────────────────────────────

if [ "$UPLOAD" -eq 1 ]; then
  COMPASS_BIN="${COMPASS_GO_BIN:-$(command -v compass-go 2>/dev/null || true)}"
  if [ -z "$COMPASS_BIN" ] && [ -x "$HOME/.local/bin/compass-go" ]; then
    COMPASS_BIN="$HOME/.local/bin/compass-go"
  fi
  if [ -z "$COMPASS_BIN" ] || [ ! -x "$COMPASS_BIN" ]; then
    echo 'No se encontró el binario `compass-go`. Instálalo o define COMPASS_GO_BIN=/ruta/a/compass-go.' >&2
    exit 1
  fi
  echo 'Publicando release en Codeberg con Compass Go...'
  "$COMPASS_BIN" --task publish-release --path "$ROOT"
  echo "Publicado: https://github.com/Keimer92/ELA-Academy/releases/latest/download/latest.json"
else
  echo 'Sin --upload: los archivos quedaron en build/release. Publícalos con la card Publicar de Compass Go o con --upload.'
fi
