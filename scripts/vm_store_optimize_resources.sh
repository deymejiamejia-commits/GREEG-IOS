#!/bin/bash
# VM STORE: optimización conservadora previa al empaquetado
set -euo pipefail
ROOT="$1"
test -d "$ROOT/Assets.xcassets" || exit 1
echo "[VMSTORE] Revisión de imágenes: $ROOT"
# Proteger iconos y el diseño de login confirmado.
find "$ROOT/Assets.xcassets" -type f \( -iname '*.jpg' -o -iname '*.jpeg' \) -print0 |
while IFS= read -r -d '' file; do
  case "$file" in
    *VMStoreVIPLogin*|*AppIcon.appiconset/*|*VMStoreBrand*|*NexusCharacterStudioBG.imageset/*|*NexusHologramStudioBG.imageset/*|*ITunesLoginBackdrop.imageset/*|*ITunesHolo*.imageset/*) continue ;;
  esac
  before=$(stat -f%z "$file")
  [ "$before" -ge 160000 ] || continue
  edge=1440
  quality=65
  case "$file" in
    *VMStoreFondo[1-7].imageset/*|*XterminioPurpleOriginal*) edge=1120; quality=49 ;;
  esac
  temp="$file.vmopt.jpg"
  if sips -Z "$edge" -s format jpeg -s formatOptions "$quality" "$file" --out "$temp" >/dev/null 2>&1; then
    after=$(stat -f%z "$temp")
    if [ "$after" -gt 0 ] && [ "$after" -lt "$before" ]; then
      mv -f "$temp" "$file"
      echo "JPG $(basename "$file"): $before -> $after"
    else
      rm -f "$temp"
    fi
  else
    rm -f "$temp"
  fi
done
# Reducir fotografías PNG muy grandes sin cambiar su transparencia.
find "$ROOT/Assets.xcassets" -type f -iname '*.png' -print0 |
while IFS= read -r -d '' file; do
  case "$file" in
    *AppIcon.appiconset/*|*VMStoreBrand*|*Icon*|*.dataset/*) continue ;;
  esac
  before=$(stat -f%z "$file")
  [ "$before" -ge 1600000 ] || continue
  temp="$file.vmopt.png"
  if sips -Z 1280 -s format png "$file" --out "$temp" >/dev/null 2>&1; then
    after=$(stat -f%z "$temp")
    if [ "$after" -gt 0 ] && [ "$after" -lt "$before" ]; then
      mv -f "$temp" "$file"
      echo "PNG $(basename "$file"): $before -> $after"
    else
      rm -f "$temp"
    fi
  else
    rm -f "$temp"
  fi
done
# No modificar los archivos de parches .bin, .3105, .3106 o mallas 3D.
if command -v ffmpeg >/dev/null 2>&1; then
  find "$ROOT" -type f -iname '*.mp4' -size +700k -print0 |
  while IFS= read -r -d '' file; do
    before=$(stat -f%z "$file")
    temp="$file.vmopt.mp4"
    if ffmpeg -nostdin -y -hide_banner -loglevel error -i "$file" \
      -map 0:v:0 -an -vf "scale='min(960,iw)':-2" \
      -c:v libx264 -preset medium -crf 30 -pix_fmt yuv420p \
      -movflags +faststart "$temp" </dev/null >/dev/null 2>&1; then
      after=$(stat -f%z "$temp")
      if [ "$after" -gt 0 ] && [ "$after" -lt "$before" ]; then
        mv -f "$temp" "$file"
        echo "VIDEO $(basename "$file"): $before -> $after"
      else
        rm -f "$temp"
      fi
    else
      rm -f "$temp"
    fi
  done
else
  echo "[VMSTORE] ffmpeg no disponible, videos preservados."
fi
echo "[VMSTORE] Optimización finalizada."
