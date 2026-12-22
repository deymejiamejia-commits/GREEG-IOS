#!/bin/bash
# Prueba de humo del servidor propio de Brújula.
#
# Comprueba lo mismo que necesita la app: salud del servicio, catalogo
# completo, interfaz NEXUS y alcance del emisor de keys LUCIO.
#
#   BRUJULA_CATALOG_ADMIN_TOKEN=... scripts/brujula_catalog_smoke_test.sh
set -uo pipefail

API="${BRUJULA_CATALOG_API_URL:-https://catalogo-brujula.onrender.com}"
TOKEN="${BRUJULA_CATALOG_ADMIN_TOKEN:-}"
FALLOS=0

check () {
  local nombre="$1" esperado="$2" codigo="$3"
  if [ "$codigo" = "$esperado" ]; then
    echo "OK   $nombre ($codigo)"
  else
    echo "FALLO $nombre (esperado $esperado, recibido $codigo)"
    FALLOS=$((FALLOS+1))
  fi
}

CODIGO=$(curl -sS -m 25 -o /dev/null -w '%{http_code}' "$API/health")
check "salud del servicio" 200 "$CODIGO"

if [ -n "$TOKEN" ]; then
  ESTADO=$(curl -sS -m 30 -H "Authorization: Bearer $TOKEN" "$API/internal/private-storage/LUCIO/status")
  python3 - "$ESTADO" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
print("OK   catalogo LUCIO stored=%s missing=%s drifted=%s"
      % (d.get("stored"), d.get("missing"), d.get("drifted")))
sys.exit(0 if d.get("stored") == 22 and d.get("missing") == 0 and d.get("drifted") == 0 else 1)
PY
  [ $? -eq 0 ] || FALLOS=$((FALLOS+1))
else
  echo "AVISO sin BRUJULA_CATALOG_ADMIN_TOKEN: no se comprueba el catalogo"
fi

CODIGO=$(curl -sS -m 25 -o /dev/null -w '%{http_code}' "$API/nexus-ui")
check "interfaz NEXUS de la app" 200 "$CODIGO"

# Con una key ficticia el emisor de LUCIO debe responder 403 (no 503): prueba
# de que el servicio alcanza lucio-exclusive-keys-api.onrender.com.
CODIGO=$(curl -sS -m 30 -o /dev/null -w '%{http_code}' -X POST "$API/api/v1/freefire/profile" \
  -H 'Content-Type: application/json' \
  -d '{"app_id":"LUCIO","device_id":"smoke-test","key":"LUCIO EXTERNAL GREGG AAAAAAAAAA","uid":"123456789"}')
check "emisor de keys LUCIO accesible (403 esperado)" 403 "$CODIGO"

echo
if [ "$FALLOS" -eq 0 ]; then
  echo "TODO CORRECTO"
else
  echo "FALLOS: $FALLOS"
fi
exit "$FALLOS"
