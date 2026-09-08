#!/usr/bin/env bash
# Produces the final universal (arm64 + x86_64) ready-to-play macOS app bundle
# and a distributable .dmg from the two single-arch staging installs.
#
# Usage:
#   ./build_macos_universal_dmg.sh [arm-stage-dir] [intel-stage-dir] [output-dmg]
#
# Defaults assume:
#   arm-stage:   out/stage-arm/VCMI.app
#   intel-stage: out/stage-intel/VCMI.app
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
ARM_APP="${1:-$REPO_ROOT/out/stage-arm/VCMI.app}"
INTEL_APP="${2:-$REPO_ROOT/out/stage-intel/VCMI.app}"
OUT_DMG="${3:-$REPO_ROOT/out/mac-dist/VCMI-ReadyToPlay-macOS-universal.dmg}"

for app in "$ARM_APP" "$INTEL_APP"; do
	[ -d "$app" ] || { echo "ERROR: $app not found - build and install both arches first"; exit 1; }
done
command -v lipo >/dev/null || { echo "ERROR: lipo not found"; exit 1; }
command -v hdiutil >/dev/null || { echo "ERROR: hdiutil not found"; exit 1; }

WORK="$REPO_ROOT/out/universal-build"
DIST="$(dirname "$OUT_DMG")"
VOL_NAME="VCMI"
rm -rf "$WORK" "$DIST/VCMI.app"; mkdir -p "$WORK" "$DIST"

echo "==> Starting from arm bundle (data payloads are arch-independent)"
cp -a "$ARM_APP" "$WORK/VCMI.app"
APP="$WORK/VCMI.app"

echo "==> Lipo-merging executables, dylibs and frameworks"
cd "$INTEL_APP"
find . -type f \( -name '*.dylib' -o -perm +111 \) | while read -r rel; do
	# merge every executable-looking file that also exists in the intel bundle
	if file "$APP/$rel" 2>/dev/null | grep -q 'Mach-O'; then
		lipo -create "$APP/$rel" "$INTEL_APP/$rel" -output "$APP/$rel"
	fi
done

echo "==> Verifying merged binaries are universal"
lipo -info "$APP/Contents/MacOS/vcmiclient"
lipo -info "$APP/Contents/MacOS/vcmilauncher"

echo "==> Re-signing bundle (ad-hoc)"
codesign --force --deep --options runtime --entitlements "$REPO_ROOT/osx/entitlements_adhoc.plist" -s - "$APP"

echo "==> Creating dmg: $OUT_DMG"
mkdir -p "$WORK/dmg-root"
mv "$APP" "$WORK/dmg-root/VCMI.app"
ln -s /Applications "$WORK/dmg-root/Applications"
hdiutil create -volname "$VOL_NAME" -srcfolder "$WORK/dmg-root" -ov -format UDZO "$OUT_DMG"

echo "==> Done: $OUT_DMG ($(du -h "$OUT_DMG" | cut -f1))"
