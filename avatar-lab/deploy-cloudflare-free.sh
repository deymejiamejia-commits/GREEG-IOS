#!/usr/bin/env bash
set -euo pipefail

# Two Workers Static Assets deployments stay below the 20,000-file free limit.
root="$(cd "$(dirname "$0")" && pwd)"
stage="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/itunes-wardrobe-stage"
mesh="$stage/itunes-wardrobe-meshes"
viewer="$stage/itunes-wardrobe-viewer"
mesh_origin='https://itunes-wardrobe-meshes.damiantorresmojica10.workers.dev'

rm -rf -- "$stage"
mkdir -p "$mesh/armario" "$viewer"
while IFS= read -r -d '' file; do
  relative="${file#"$root"/}"
  if [[ "$relative" == armario/*.bin ]]; then
    destination="$mesh/$relative"
  else
    destination="$viewer/$relative"
  fi
  mkdir -p "$(dirname "$destination")"
  cp -p -- "$file" "$destination"
done < <(find "$root" -type f ! -name 'deploy-cloudflare-free.sh' -print0)

# The viewer's texture URLs remain local; geometry uses the second Worker.
python3 - "$viewer/vestir.js" "$mesh_origin" <<'PY'
from pathlib import Path
import sys
path = Path(sys.argv[1])
source = path.read_text()
old = "fetch('armario/'+key+'.bin')"
assert source.count(old) == 1, 'Geometry request changed; update deployment script.'
path.write_text(source.replace(old, "fetch('" + sys.argv[2] + "/armario/'+key+'.bin')"))
PY

cat > "$mesh/_headers" <<'HEADERS'
/armario/*
  Access-Control-Allow-Origin: *
  Cross-Origin-Resource-Policy: cross-origin
HEADERS

mesh_count="$(find "$mesh" -type f | wc -l)"
viewer_count="$(find "$viewer" -type f | wc -l)"
echo "Mallas: $mesh_count archivos; visor y texturas: $viewer_count archivos"
if (( mesh_count > 20000 || viewer_count > 20000 )); then
  echo 'Se supera el límite gratuito de archivos estáticos por Worker.' >&2
  exit 1
fi
if find "$stage" -type f -size +25M -print -quit | grep -q .; then
  echo 'Hay un archivo que supera el límite de 25 MiB.' >&2
  exit 1
fi

if [[ "${1:-}" == --prepare-only ]]; then
  echo "Preparado en $stage"
  exit 0
fi
if [[ -z "${CLOUDFLARE_API_TOKEN:-}" || -z "${CLOUDFLARE_ACCOUNT_ID:-}" ]]; then
  echo 'Faltan CLOUDFLARE_API_TOKEN y CLOUDFLARE_ACCOUNT_ID.' >&2
  exit 1
fi
command -v cf >/dev/null || { echo 'Instala Cloudflare CLI (cf).' >&2; exit 1; }
( cd "$mesh" && cf deploy . )
( cd "$viewer" && cf deploy . )
