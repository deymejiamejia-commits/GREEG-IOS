#!/usr/bin/env bash
#
# Build the protected 3105 IPA on a Mac, exactly the way the CI does it.
#
# The pipeline in .github/workflows/build-3105-ipa.yml is the reference: this
# script runs the same steps, in the same order, over a disposable copy of the
# checkout. The copy matters: the preparation steps obfuscate the endpoint
# into the Swift sources and drop the private assets, so the working tree of
# the developer is never touched.
#
# Usage:
#   scripts/build_ipa_local.sh [--api-url URL] [--output DIR] [--skip-tests]
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
API_URL="https://catalgo-de-itunes.onrender.com"
OUTPUT="$ROOT/build/ios/ipa"
RUN_TESTS=1

while [ $# -gt 0 ]; do
  case "$1" in
    --api-url) API_URL="$2"; shift 2 ;;
    --output) OUTPUT="$2"; shift 2 ;;
    --skip-tests) RUN_TESTS=0; shift ;;
    -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

XCODE_PROJECT="ThreeOneOSFive.xcodeproj"
XCODE_SCHEME="3105"
IPA_NAME="Nexus-Hub-3105"

if [ "$(uname -s)" != "Darwin" ]; then
  echo "ERROR: this build needs macOS with Xcode." >&2
  exit 1
fi
for tool in xcodebuild python3 /usr/bin/ditto /usr/bin/zip /usr/bin/unzip; do
  command -v "$tool" >/dev/null 2>&1 || { echo "ERROR: $tool not found." >&2; exit 1; }
done

WORK="$(mktemp -d "${TMPDIR:-/tmp}/3105-build-XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

echo "==> copying the checkout to $WORK/src (disposable)"
mkdir -p "$WORK/src"
tar -C "$ROOT" --exclude='./.git' --exclude='./build' --exclude='./_DerivedData' -cf - . \
  | tar -C "$WORK/src" -xf -
cd "$WORK/src"

export GREEG_3105_PATCH_API_URL="$API_URL"
export GREEG_3105_PROTECTED_PATCHES=1

echo "==> installing the VM STORE icon and the backgrounds"
test -f "VM_STORE_icono_y_7_fondos.zip"
/usr/bin/unzip -oq "VM_STORE_icono_y_7_fondos.zip" "Assets.xcassets/*" -d "$WORK/src/ThreeOneOSFive"

echo "==> preparing the app assets"
git -C "$ROOT" show HEAD:ThreeOneOSFive/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png \
  > ThreeOneOSFive/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png
python3 scripts/prepare_itunes_store_assets.py --root "$WORK/src" --app 3105
bash scripts/vm_store_optimize_resources.sh "$WORK/src/ThreeOneOSFive"
ASSETS="$WORK/src/ThreeOneOSFive/Assets.xcassets"
test -s "$ASSETS/ITunesLoginBackdrop.imageset/background.jpg"
test -s "$ASSETS/ITunesStoreLogo.imageset/itunes_store_icon.png"
find "$ASSETS" -maxdepth 1 -type d -name '*.imageset' \
  ! -name 'NexusCharacterStudioBG.imageset' ! -name 'NexusHologramStudioBG.imageset' \
  ! -name 'ITunesLoginBackdrop.imageset' ! -name 'ITunesHolo*.imageset' \
  ! -name 'ITunesStoreLogo.imageset' -exec rm -rf {} +
python3 scripts/validate_outfit_catalog.py ThreeOneOSFive

if [ "$RUN_TESTS" = "1" ]; then
  echo "==> running the tests of the pipeline"
  python3 -m unittest discover -s tests -p 'test_greeg_3105_protected_build.py'
  python3 -m unittest discover -s tests -p 'test_greeg_3105_login_persistence.py'
  python3 -m unittest discover -s tests -p 'test_greeg_3105_hologram_switch.py'
  python3 -m unittest discover -s tests -p 'test_greeg_3105_remote_paths.py'
  python3 -m unittest discover -s tests -p 'test_greeg_3105_latest_saved_selection.py'
  python3 -m unittest discover -s tests -p 'test_greeg_3105_ipa_security_audit.py'
  python3 -m unittest discover -s tests -p 'test_greeg_3105_private_client.py'
  python3 -m unittest discover -s tests -p 'test_greeg_3105_release_integrity.py'
  python3 -m unittest discover -s tests -p 'test_greeg_3105_ci_yaml_checker.py'
  python3 -m unittest discover -s tests -p 'test_greeg_3105_container_access.py'
  python3 -m unittest discover -s tests -p 'test_greeg_3105_container_resolution.py'
  python3 -m unittest discover -s tests -p 'test_greeg_3105_info_catalogue.py'
fi

echo "==> preparing the protected patch delivery"
python3 -m venv "$WORK/venv"
"$WORK/venv/bin/python" -m pip install --quiet 'httpx==0.28.1' 'cryptography==46.0.3'
"$WORK/venv/bin/python" -m unittest discover -s tests -p 'test_greeg_3105_security_monitor.py'
"$WORK/venv/bin/python" -m unittest discover -s tests -p 'test_greeg_3105_release_surface.py'
"$WORK/venv/bin/python" scripts/prepare_greeg_3105_protected_build.py --root . --api-url "$API_URL" --ci-ephemeral
"$WORK/venv/bin/python" scripts/minimize_release_surface.py --root . --app 3105 --ci-ephemeral

echo "==> building the iOS Release"
xcodebuild -project "$XCODE_PROJECT" -scheme "$XCODE_SCHEME" -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath "$WORK/_DerivedData" CODE_SIGNING_ALLOWED=NO build

APP_PATH="$WORK/_DerivedData/Build/Products/Release-iphoneos/3105.app"
test -d "$APP_PATH"
test -s "$APP_PATH/Info.plist"
rm -rf "$APP_PATH/AlokModel"
if find "$APP_PATH" -name "catalogo_ropa.json" -o -path "*/AlokModel/*" | grep -q .; then
  echo "FAIL: the local outfit catalog is still inside the IPA." >&2
  exit 1
fi

echo "==> packaging and auditing the IPA"
DISPLAY_NAME=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleDisplayName' "$APP_PATH/Info.plist")
BUNDLE_NAME=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleName' "$APP_PATH/Info.plist")
test "$DISPLAY_NAME" = "ITUNES STORE"
case "$BUNDLE_NAME" in 3105|"ITUNES STORE") ;; *) exit 1 ;; esac
OUTPUT_DIR="$WORK/build/ios/ipa"
mkdir -p "$OUTPUT_DIR/Payload"
python3 -c 'import plistlib,sys; p=sys.argv[1]; x=plistlib.load(open(p,"rb")); raw=open(p,"rb").read(); assert "E0" not in x and "E1" not in x; assert sys.argv[2].encode() not in raw; assert b"VM_STORE_LICENSE_URL" not in raw' "$APP_PATH/Info.plist" "${API_URL%/}"
xcrun --find assetutil >/dev/null
xcrun assetutil --info "$APP_PATH/Assets.car" > "$OUTPUT_DIR/greeg-3105-assets-audit.json"
if grep -E '"Name"[[:space:]]*:[[:space:]]*"(DRTVault|DRTUpdated|DRTAntenna|DRTGreggPersonalizado|DRTLocal|CieloMod)' "$OUTPUT_DIR/greeg-3105-assets-audit.json"; then exit 1; fi
if find "$APP_PATH" -type f -name "*.3105" | grep -q .; then exit 1; fi
python3 scripts/audit_protected_ipa.py --app "$APP_PATH"
/usr/bin/ditto "$APP_PATH" "$OUTPUT_DIR/Payload/3105.app"
(cd "$OUTPUT_DIR" && /usr/bin/zip -q -r -X -9 "$IPA_NAME.ipa" Payload)
IPA_PATH="$OUTPUT_DIR/$IPA_NAME.ipa"
/usr/bin/unzip -tq "$IPA_PATH"
CHECK_DIR="$(/usr/bin/mktemp -d)"
/usr/bin/unzip -qq "$IPA_PATH" -d "$CHECK_DIR"
EXTRACTED_APP="$CHECK_DIR/Payload/3105.app"
test -s "$EXTRACTED_APP/Info.plist"
EXECUTABLE=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$EXTRACTED_APP/Info.plist")
test -s "$EXTRACTED_APP/$EXECUTABLE"
python3 scripts/release_integrity_manifest.py --ipa "$IPA_PATH" --display-name "$DISPLAY_NAME" --output "$OUTPUT_DIR/security-release-manifest.json"

echo "==> publishing the released build digest"
DIGEST="$(python3 scripts/app_build_digest.py "$APP_PATH" || true)"
if [ -n "$DIGEST" ]; then
  echo "APP_BUILD_DIGEST=$DIGEST"
  printf '%s %s\n' "$DIGEST" "$DIGEST" > "$OUTPUT_DIR/app_build_digest.txt"
else
  echo "AVISO: the build digest could not be computed" >&2
fi

mkdir -p "$OUTPUT"
cp "$OUTPUT_DIR/$IPA_NAME.ipa" "$OUTPUT/"
cp "$OUTPUT_DIR/security-release-manifest.json" "$OUTPUT/"
[ -f "$OUTPUT_DIR/app_build_digest.txt" ] && cp "$OUTPUT_DIR/app_build_digest.txt" "$OUTPUT/"

echo
echo "==> done"
/bin/ls -lh "$OUTPUT"
/usr/bin/shasum -a 256 "$OUTPUT/$IPA_NAME.ipa"
