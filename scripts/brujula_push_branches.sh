#!/bin/bash
# Sube a GitHub las dos ramas del catalogo de Brújula.
#   LUCIO-ACTUALIZADO               -> catalogo (22 slots) + URL del servidor propio
#   feature/brujula-catalog-service -> fix de una linea que permite servir holo_borde
#
# El PAT viaja como cabecera Authorization (nunca dentro de la URL del remote):
#   GITHUB_PAT=github_pat_... scripts/brujula_push_branches.sh
set -euo pipefail

REPO_ROOT="$(git rev-parse --show-toplevel)"

if [ -z "${GITHUB_PAT:-}" ]; then
  echo "Falta GITHUB_PAT (PAT fine-grained con Contents: Read+write solo sobre GREEG-IOS)." >&2
  exit 1
fi

AUTH_HEADER="Authorization: Basic $(printf 'x-access-token:%s' "${GITHUB_PAT}" | base64 -w0)"

push_branch () {
  local branch="$1"
  echo "== subiendo $branch =="
  git -C "${REPO_ROOT}" -c "http.extraheader=${AUTH_HEADER}" push origin "${branch}:${branch}"
  LOCAL=$(git -C "${REPO_ROOT}" rev-parse "${branch}")
  REMOTO=$(git -C "${REPO_ROOT}" ls-remote origin "refs/heads/${branch}" | cut -f1)
  if [ "${LOCAL}" != "${REMOTO}" ]; then
    echo "FALLO: $branch no coincide (local ${LOCAL}, remoto ${REMOTO})" >&2
    exit 1
  fi
  echo "OK   $branch -> ${LOCAL}"
}

push_branch LUCIO-ACTUALIZADO
push_branch feature/brujula-catalog-service

echo "Listo. Ahora: python3 scripts/brujula_activate_holo_borde.py"
