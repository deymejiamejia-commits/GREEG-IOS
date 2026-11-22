#!/bin/bash
# VM EXTERNAL: reproducible Alok rigged GLB packaging.
# Data source: https://github.com/iamdinhduchuy/3d-free-fire
# License of repository: MIT; original game assets may have separate rights.
set -euo pipefail

if [ -z "${TARGET_BUILD_DIR:-}" ] || [ -z "${UNLOCALIZED_RESOURCES_FOLDER_PATH:-}" ]; then
    echo "warning: Alok rigged packaging skipped (Xcode output path not set)"
    exit 0
fi

URL="https://raw.githubusercontent.com/iamdinhduchuy/3d-free-fire/7fda93bc90579a6e15afee0f0a71b6b6fe293659/Alok/Alok_Default_Lobby.glb"
EXPECTED="9772614ac30a1e3f5768c82e884b38a55fbda7073b6882c9a7e3974513960fce"
DEST="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}/VMAlokRigged.glb"
TEMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TEMP_DIR"' EXIT

if ! curl -fLsS --retry 2 --connect-timeout 10 --max-time 120 "$URL" -o "$TEMP_DIR/Alok.glb"; then
    echo "warning: Could not download rigged Alok; legacy model will remain available"
    exit 0
fi

ACTUAL="$(shasum -a 256 "$TEMP_DIR/Alok.glb" | awk '{print $1}')"
if [ "$ACTUAL" != "$EXPECTED" ]; then
    echo "warning: Rigged Alok SHA-256 mismatch; not packaging unverified data"
    exit 0
fi

mkdir -p "$(dirname "$DEST")"
cp "$TEMP_DIR/Alok.glb" "$DEST"
echo "VM EXTERNAL: verified and packaged rigged Alok GLB ($(wc -c < "$DEST") bytes)"
