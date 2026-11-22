#!/bin/bash
# VM STORE: optimización conservadora antes de la compilación.
set -euo pipefail
APP_ASSETS="${1:?Usage: vm_store_optimize_resources.sh <Xcode source dir>}"
TARGET_MB="${VMSTORE_TARGET_IPA_MB:-15}"
echo "[VM STORE] Objetivo IPA <= ${TARGET_MB} MiB"
test -d "$APP_ASSETS"

# No modificar archivos .bin de parches, GLB ni JSON.
find "$APP_ASSETS" -type f \( -iname '*.jpg' -o -iname '*.jpeg' \) -size +450k -print0 |
while IFS= read -r -d '' item; do
  original=$(stat -f%z "$item")
  tmp="${item}.optimized.jpg"
  if sips -s format jpeg -s formatOptions 72 "$item" --out "$tmp" >/dev/null 2>&1; then
    current=$(stat -f%z "$tmp")
    if [ "$current" -lt "$original" ]; then
      mv -f "$tmp" "$item"
      echo "JPG: $(basename "$item") $original -> $current bytes"
    else
      rm -f "$tmp"
    fi
  else
    rm -f "$tmp"
  fi
done

# Vídeos decorativos opcionalmente en H.264, sin audio: conservar
# siempre el original si transcodificar falla o aumenta el tamaño.
if command -v ffmpeg >/dev/null 2>&1; then
  find "$APP_ASSETS" -type f -iname '*.mp4' -size +800k -print0 |
  while IFS= read -r -d '' item; do
    original=$(stat -f%z "$item")
    tmp="${item%.mp4}.vmoptimized.mp4"
    if ffmpeg -nostdin -y -hide_banner -loglevel error -i "$item" \
       -map 0:v:0 -an -vf "scale='min(960,iw)':-2" \
       -c:v libx264 -preset fast -crf 29 -pix_fmt yuv420p \
       -movflags +faststart "$tmp" </dev/null >/dev/null 2>&1; then
      current=$(stat -f%z "$tmp")
      if [ "$current" -lt "$original" ]; then
        mv -f "$tmp" "$item"
        echo "MP4: $(basename "$item") $original -> $current bytes"
      else
        rm -f "$tmp"
      fi
    else
      rm -f "$tmp"
    fi
  done
else
  echo "[VM STORE] ffmpeg no disponible; vídeos conservados."
fi

echo "[VM STORE] Optimización terminada sin alterar binarios de parches."
