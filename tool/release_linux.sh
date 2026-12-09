#!/usr/bin/env bash
# Release de ELA Academy para Linux
#
# Compila el bundle de Linux, lo empaqueta en un .tar.gz, calcula el hash y
# añade la entrada `linux` a build/release/latest.json. Con --upload lo publica
# en Cloudflare.
#
# Uso:
#   tool/release_linux.sh                        # compila y genera manifiesto
#   tool/release_linux.sh --skip-build           # solo empaqueta lo ya compilado
#   tool/release_linux.sh --upload               # además publica en Cloudflare
#   tool/release_linux.sh --min-supported 1.0.0  # fuerza actualización por debajo
#
# Requisitos para --upload: `npx wrangler` autenticado (wrangler login).

set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
OUT="$ROOT/build/release"
BASE_URL="${BASE_URL:-https://ela-updates.pedroluisnfc.workers.dev}"
MIN_SUPPORTED="1.0.0"
SKIP_BUILD=0
UPLOAD=0

while [ $# -gt 0 ]; do
  case "$1" in
    --skip-build) SKIP_BUILD=1 ;;
    --upload) UPLOAD=1 ;;
    --min-supported) MIN_SUPPORTED="$2"; shift ;;
    --base-url) BASE_URL="$2"; shift ;;
    -h|--help) sed -n '2,17p' "$0"; exit 0 ;;
    *) echo "Opción desconocida: $1" >&2; exit 1 ;;
  esac
  shift
done

mkdir -p "$OUT"

# ── 1. Versión ───────────────────────────────────────────────────────────────

VERSION_SPEC=$(awk '/^version:/{print $2; exit}' "$ROOT/pubspec.yaml")
if [ -z "$VERSION_SPEC" ]; then
  echo 'No se encontró "version:" en pubspec.yaml' >&2
  exit 1
fi
VERSION="${VERSION_SPEC%%+*}"
BUILD="${VERSION_SPEC##*+}"
[ "$BUILD" = "$VERSION_SPEC" ] && BUILD=1
echo "Versión $VERSION (build $BUILD)"

# ── 2. Compilación ───────────────────────────────────────────────────────────

if [ "$SKIP_BUILD" -eq 0 ]; then
  echo 'Compilando Linux...'
  (cd "$ROOT" && flutter build linux --release)
fi

BUNDLE="$ROOT/build/linux/x64/release/bundle"
if [ ! -x "$BUNDLE/ela_academy" ]; then
  echo "No hay build de Linux en $BUNDLE. Compila primero (o usa --skip-build tras compilar)." >&2
  exit 1
fi

# ── 3. Paquete ──────────────────────────────────────────────────────────────

PKG_NAME="ELA-Academy-$VERSION-linux-x64.tar.gz"
PKG="$OUT/$PKG_NAME"
tar -C "$BUNDLE" -czf "$PKG" .
SHA=$(sha256sum "$PKG" | awk '{print $1}')
SIZE=$(stat -c%s "$PKG")
echo "Paquete: $PKG ($SIZE bytes)"

# ── 4. Manifiesto ────────────────────────────────────────────────────────────

NOTES=$(awk -v v="$VERSION" '
  $0 ~ "^##[[:space:]]*\\[?" v { inside=1; next }
  inside && /^##[[:space:]]/ { exit }
  inside && /^[[:space:]]*[-*][[:space:]]+/ {
    sub(/^[[:space:]]*[-*][[:space:]]+/, ""); print
  }
' "$ROOT/CHANGELOG.md" | jq -R -s 'split("\n") | map(select(length > 0))')

MANIFEST="$OUT/latest.json"
LINUX_ENTRY=$(jq -n \
  --arg url "$BASE_URL/$PKG_NAME" \
  --arg sha "$SHA" \
  --argjson size "$SIZE" \
  '{url: $url, sha256: $sha, size: $size}')

if [ -f "$MANIFEST" ]; then
  EXISTING_VERSION=$(jq -r '.version // empty' "$MANIFEST")
  if [ -n "$EXISTING_VERSION" ] && [ "$EXISTING_VERSION" != "$VERSION" ]; then
    echo "El manifiesto existente es de la versión $EXISTING_VERSION y este release es $VERSION." >&2
    echo "Publica todas las plataformas con la misma versión o borra $MANIFEST." >&2
    exit 1
  fi
  jq --argjson linux "$LINUX_ENTRY" '.linux = $linux' "$MANIFEST" > "$MANIFEST.tmp"
  mv "$MANIFEST.tmp" "$MANIFEST"
else
  jq -n \
    --arg version "$VERSION" \
    --argjson build "$BUILD" \
    --arg min "$MIN_SUPPORTED" \
    --arg date "$(date +%Y-%m-%d)" \
    --argjson notes "$NOTES" \
    --argjson linux "$LINUX_ENTRY" \
    '{version: $version, build: $build, min_supported: $min,
      released_at: $date, notes: $notes, linux: $linux}' > "$MANIFEST"
fi
echo "Manifiesto: $MANIFEST"
cat "$MANIFEST"

# ── 5. Publicación en Cloudflare ─────────────────────────────────────────────

if [ "$UPLOAD" -eq 1 ]; then
  echo 'Publicando en Cloudflare...'
  (cd "$ROOT/tool/updates" && npx --yes wrangler deploy)
  echo "Publicado en $BASE_URL/latest.json"
else
  echo 'Sin --upload: los archivos quedaron en build/release para subirlos a mano.'
fi
