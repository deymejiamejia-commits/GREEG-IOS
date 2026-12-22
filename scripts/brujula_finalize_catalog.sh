#!/bin/bash
# Termina el catalogo propio de Brújula de punta a punta:
#   1. sube las dos ramas a GitHub
#   2. apunta el servicio de Render a la rama con el fix de holo_borde
#   3. republica el catalogo de 22 slots y sube el paquete que faltaba
#   4. deja el arranque original (sin el parche en memoria)
#   5. verifica stored=22, missing=0, drifted=0 y el contrato con el cliente
#
#   GITHUB_PAT=github_pat_... scripts/brujula_finalize_catalog.sh
#
# Requiere en el entorno: RENDER_API_KEY y BRUJULA_CATALOG_ADMIN_TOKEN.
set -euo pipefail

REPO_ROOT="$(git rev-parse --show-toplevel)"
SERVICE_ID="srv-dcksfsvlot8c73cfimo0"
BRANCH="feature/brujula-catalog-service"
API_URL="https://catalogo-brujula.onrender.com"
CATALOG="${BRUJULA_CATALOG_FILE:-/tmp/catalog_brujula.json}"
STAGING="${BRUJULA_STAGING_DIR:-/tmp/staging_brujula}"

if [ -z "${GITHUB_PAT:-}" ]; then
  echo "Falta GITHUB_PAT." >&2
  echo "Crealo en GitHub > Settings > Developer settings > Fine-grained tokens" >&2
  echo "con Contents: Read and write solo sobre deymejiamejia-commits/GREEG-IOS." >&2
  exit 1
fi

echo "== 1/5 subiendo ramas =="
GITHUB_PAT="${GITHUB_PAT}" bash "${REPO_ROOT}/scripts/brujula_push_branches.sh"

echo "== 2/5 activando holo_borde en el servicio =="
python3 "${REPO_ROOT}/scripts/brujula_activate_holo_borde.py" \
  --service-id "${SERVICE_ID}" --branch "${BRANCH}" --api-url "${API_URL}" \
  --catalog "${CATALOG}" --packages-dir "${STAGING}"

echo "== 3/5 restaurando el arranque original =="
python3 "${REPO_ROOT}/scripts/brujula_restore_start_command.py" --branch "${BRANCH}"

echo "== 4/5 prueba de humo =="
BRUJULA_CATALOG_API_URL="${API_URL}" bash "${REPO_ROOT}/scripts/brujula_catalog_smoke_test.sh"

echo "== 5/5 contrato con el cliente =="
BRUJULA_CATALOG_API_URL="${API_URL}" python3 "${REPO_ROOT}/scripts/brujula_verify_client_contract.py"
