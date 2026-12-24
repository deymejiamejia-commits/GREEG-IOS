#!/bin/bash
# Build on Codemagic (macOS), before xcodebuild.
set -euo pipefail
SRC="$1"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VENV="$ROOT/_vm_alok_python"
python3 -m venv "$VENV"
"$VENV/bin/python" -m pip install -q --disable-pip-version-check "trimesh>=4.3,<5" "numpy>=1.26,<3" "pillow>=10,<13"
"$VENV/bin/python" "$ROOT/scripts/build_alok_static.py" "$SRC/AlokModel"
