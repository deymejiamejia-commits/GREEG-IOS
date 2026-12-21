#!/usr/bin/env bash
set -euo pipefail

# Mantener el icono de X TERMINIO identico a la imagen usada en el login
# GREGG HACK. La conversion se hace con herramientas nativas de macOS,
# antes de compilar los assets de Xcode (no se cambian parches ni kernels).
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SOURCE="$ROOT/ThreeOneOSFive/Assets.xcassets/GreggHackBackground.imageset/GreggHackBackground.jpg"
DEST="$ROOT/ThreeOneOSFive/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"

if [ ! -s "$SOURCE" ]; then
  echo "ERROR: falta GreggHackBackground.jpg, recurso utilizado por el login." >&2
  exit 1
fi
if ! command -v sips >/dev/null 2>&1; then
  echo "ERROR: se necesita macOS (sips) para convertir el icono." >&2
  exit 1
fi

# JPG RGB opaco -> PNG opaco cuadrado de 1024x1024 requerido por AppIcon.
sips -s format png -z 1024 1024 "$SOURCE" --out "$DEST" >/dev/null

if [ ! -s "$DEST" ]; then
  echo "ERROR: no se generó AppIcon-1024.png." >&2
  exit 1
fi
dims="$(sips -g pixelHeight -g pixelWidth "$DEST")"
if ! printf '%s\n' "$dims" | grep -Eq 'pixelHeight: 1024' ||
   ! printf '%s\n' "$dims" | grep -Eq 'pixelWidth: 1024'; then
  echo "ERROR: icono de iOS con tamaño incorrecto." >&2
  exit 1
fi
echo "X TERMINIO: icono 1024x1024 generado desde la misma foto del login."
