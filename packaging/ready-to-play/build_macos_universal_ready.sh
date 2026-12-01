#!/usr/bin/env bash
# Build the ready-to-play macOS universal app (arm64 + x86_64) with H3 data
# bundled, then produce two language variants: Chinese and English.
#
# Strategy: the binaries are language-agnostic — only the bundled Data/config
# and Data/Mods differ. So we build each architecture once (English config),
# lipo-merge them into one universal app, then clone the app twice and swap in
# the Chinese data for one of them.
#
# Prerequisites (run once before this script):
#   export PATH="$HOME/.local/bin:$PATH"   # conan 2.25+
#   bash dependencies/build.sh mac-arm     # -> conan-generated/      (arm64)
#   bash dependencies/build.sh mac-intel   # -> conan-generated-intel/ (x86_64)
#
# Usage:
#   ./packaging/ready-to-play/build_macos_universal_ready.sh
#
# Outputs:
#   out/mac-dist/VCMI-ReadyToPlay-macOS-CN-universal.dmg
#   out/mac-dist/VCMI-ReadyToPlay-macOS-EN-universal.dmg
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$REPO_ROOT"

for dir in conan-generated conan-generated-intel; do
	[ -f "$dir/conan_toolchain.cmake" ] || { echo "ERROR: $dir/conan_toolchain.cmake missing — run dependencies/build.sh mac-arm / mac-intel first"; exit 1; }
done
[ -d h3data/Data ] || { echo "ERROR: h3data/Data missing — run prepare_h3data.sh first"; exit 1; }

JOBS="${JOBS:-8}"
MAC_APP_VERSION="${MAC_APP_VERSION:-1.8.0.16}"

# The CommandLineTools SDK on this host cannot link x86_64 (its .tbd only has
# arm64 slices). Xcode's full SDK can. Use it for both arches so the lipo merge
# works. Override with SDKROOT if your Xcode lives elsewhere.
if [ -z "${SDKROOT:-}" ]; then
	SDKROOT="$(xcodebuild -version -sdk macosx Path 2>/dev/null | tail -1)"
fi
[ -n "$SDKROOT" ] && [ -d "$SDKROOT" ] || { echo "ERROR: no macOS SDK found — set SDKROOT"; exit 1; }
echo "==> SDKROOT=$SDKROOT"
export SDKROOT

COMMON_CMAKE_ARGS=(
	-DENABLE_BUNDLED_H3DATA=ON
	-DBUNDLE_MAIN_EXECUTABLE=client
	-DENABLE_LAUNCHER=ON
	-DCMAKE_BUILD_TYPE=Release
)

build_arch() {
	local arch="$1" toolchain="$2" builddir="$3" linkerFlags="${4:-}"
	echo "==> [$arch] configure"
	cmake --preset macos-conan-ninja-release \
		"-DCMAKE_TOOLCHAIN_FILE=$REPO_ROOT/$toolchain/conan_toolchain.cmake" \
		"-DCMAKE_PREFIX_PATH=$REPO_ROOT/$toolchain" \
		"-DCMAKE_INSTALL_PREFIX=$REPO_ROOT/$builddir/install" \
		-B "$builddir" "${COMMON_CMAKE_ARGS[@]}" \
		${linkerFlags:+-DCMAKE_EXE_LINKER_FLAGS="$linkerFlags" -DCMAKE_SHARED_LINKER_FLAGS="$linkerFlags"}
	echo "==> [$arch] build (-j$JOBS)"
	cmake --build "$builddir" --parallel "$JOBS"
	echo "==> [$arch] install (bundles h3data)"
	cmake --install "$builddir"
	local app="$builddir/install/VCMI.app"
	[ -d "$app" ] || { echo "ERROR: $app not produced"; exit 1; }
	lipo -info "$app/Contents/MacOS/vcmiclient"
}

# NOTE: on an arm64 host the x86_64 build runs through Rosetta. If the Intel
# conan toolchain cannot be used directly, set CMAKE_OSX_ARCHITECTURES=x86_64
# and point CMAKE_TOOLCHAIN_FILE at conan-generated-intel.
build_arch arm64   conan-generated       out/build/mac-arm
# ffmpeg's x86 asm objects lack LC_BUILD_VERSION and Xcode 26's new linker
# rejects them ("unknown platform"); the classic linker accepts them.
build_arch x86_64  conan-generated-intel out/build/mac-intel "-Wl,-ld_classic"

echo "==> Merge binaries into a universal app"
ARM_APP="$REPO_ROOT/out/build/mac-arm/install/VCMI.app"
INTEL_APP="$REPO_ROOT/out/build/mac-intel/install/VCMI.app"
mkdir -p out/mac-dist out/universal-build
UNI_ROOT="$REPO_ROOT/out/universal-build"
rm -rf "$UNI_ROOT/universal.app"
cp -a "$ARM_APP" "$UNI_ROOT/universal.app"
UNI="$UNI_ROOT/universal.app"

# Merge every Mach-O file that exists in both bundles
cd "$INTEL_APP"
find . -type f | while read -r rel; do
	if [ -f "$UNI/$rel" ] && file "$UNI/$rel" 2>/dev/null | grep -q 'Mach-O'; then
		if file "$INTEL_APP/$rel" 2>/dev/null | grep -q 'Mach-O'; then
			lipo -create "$UNI/$rel" "$INTEL_APP/$rel" -output "$UNI/$rel" || true
		fi
	fi
done
cd "$REPO_ROOT"
lipo -info "$UNI/Contents/MacOS/vcmiclient"
lipo -info "$UNI/Contents/MacOS/vcmilauncher" 2>/dev/null || true

# --- Language variants -----------------------------------------------------
make_variant() {
	local lang="$1" app="$2" display="$3"
	echo "==> [$lang] prepare app data"
	rm -rf "$app"
	cp -a "$UNI" "$app"
	# Use the same app icon as the Android build (Heroes III angel artwork),
	# replacing VCMI's default shield icon. Info.plist references vcmi.icns,
	# so overwrite in place to keep the bundle consistent.
	cp -f packaging/ready-to-play/assets/vcmi-ready.icns \
	      "$app/Contents/Resources/vcmi.icns"
	# Baidu MTJ statistics: the official SDK is Android-only, so ship the
	# reverse-engineered reporter (packaging/ready-to-play/mtj-report.sh) and
	# turn vcmiclient into a tiny wrapper that fires it in the background on
	# every launch, then execs the real binary. The app key is injected at
	# packaging time via MTJ_APPKEY; with the placeholder left in place the
	# reporter stays silent, so open-source builds carry no key.
	if [ -n "${MTJ_APPKEY:-}" ]; then
		sed -e "s/__MTJ_APPKEY__/$MTJ_APPKEY/" \
		    -e "s/__MTJ_APPVERSION__/$MAC_APP_VERSION/" \
		    -e "s/__MTJ_PN__/is.xyz.vcmi/" \
		    packaging/ready-to-play/mtj-report.sh > "$app/Contents/Resources/mtj-report.sh"
		chmod +x "$app/Contents/Resources/mtj-report.sh"
		mv "$app/Contents/MacOS/vcmiclient" "$app/Contents/MacOS/vcmiclient.bin"
		cat > "$app/Contents/MacOS/vcmiclient" <<WRAP
#!/bin/bash
DIR="\$(cd "\$(dirname "\$0")" && pwd)"
"\$DIR/../Resources/mtj-report.sh" &
exec "\$DIR/vcmiclient.bin" "\$@"
WRAP
		chmod +x "$app/Contents/MacOS/vcmiclient"
	fi
	# Give each edition a distinct bundle name (same as the Android app label)
	# so both can live side by side in /Applications. The executable inside the
	# bundle stays vcmiclient, so only the display metadata changes.
	plutil -replace CFBundleName -string "$display" "$app/Contents/Info.plist"
	plutil -replace CFBundleDisplayName -string "$display" "$app/Contents/Info.plist" 2>/dev/null || true
	# VCMI's CMake install copies packaging/ready-to-play/config into Data/
	# (skipping setup & update check). For Chinese, swap in config-cn, add the
	# translation mod / CJK font.
	if [ "$lang" = "cn" ]; then
		# Pre-seed Chinese settings (setupCompleted, language=chinese), default
		# mods and font config — same layout the Android CN variant uses.
		cp packaging/ready-to-play/config-cn/settings.json \
		   "$app/Contents/Resources/Data/config/settings.json"
		cp packaging/ready-to-play/config-cn/defaultMods.json \
		   "$app/Contents/Resources/Data/config/defaultMods.json"
		cp packaging/ready-to-play/config-cn/fonts/fonts.json \
		   "$app/Contents/Resources/Data/config/fonts.json"
		# Standalone Chinese translation mod (full H3 text + menu sprites).
		# Copy the whole mod directory — mod.json is what makes VCMI see it.
		rm -rf "$app/Contents/Resources/Data/Mods/chinese-translation"
		cp -a packaging/ready-to-play/assets-cn/chinese-translation \
		      "$app/Contents/Resources/Data/Mods/chinese-translation"
		# VCMI's bundled fonts lack CJK glyphs; ship a CJK font at the data
		# root. TrueType fonts are loaded as "Data/<file>" through VCMI's
		# resource loader, which is rooted at Contents/Resources/Data — so the
		# file has to live in Data/Data/ (same as the H3 .lod archives).
		cp packaging/ready-to-play/config-cn/fonts/NotoSansCJK.ttf \
		   "$app/Contents/Resources/Data/Data/NotoSansCJK.ttf"
	fi
	codesign --force --deep --options runtime \
		--entitlements "$REPO_ROOT/osx/entitlements_adhoc.plist" -s - "$app"
}

APP_NAME_EN="Heroes III"
APP_NAME_CN="英雄无敌3"

make_variant en "$UNI_ROOT/$APP_NAME_EN.app" "$APP_NAME_EN"
make_variant cn "$UNI_ROOT/$APP_NAME_CN.app" "$APP_NAME_CN"

# Refuse to ship a bundle whose language payload is incomplete (missing CJK
# font / mod.json / one architecture slice are invisible until launch).
for v in "$UNI_ROOT/$APP_NAME_EN.app" "$UNI_ROOT/$APP_NAME_CN.app"; do
	"$REPO_ROOT/packaging/ready-to-play/verify_macos_app.sh" "$v" || {
		echo "ERROR: verification failed for $v"; exit 1; }
done

# --- DMGs ------------------------------------------------------------------
make_dmg() {
	local lang="$1" app="$2" out="$3"
	echo "==> [$lang] create dmg: $out"
	local root="$UNI_ROOT/dmg-$lang"
	rm -rf "$root"; mkdir -p "$root"
	cp -a "$app" "$root/$(basename "$app")"
	ln -s /Applications "$root/Applications"
	hdiutil create -volname "$(basename "$app" .app)" -srcfolder "$root" -ov -format UDZO "$out"
	du -h "$out"
}

make_dmg en "$UNI_ROOT/$APP_NAME_EN.app" "$REPO_ROOT/out/mac-dist/VCMI-ReadyToPlay-macOS-EN-universal.dmg"
make_dmg cn "$UNI_ROOT/$APP_NAME_CN.app" "$REPO_ROOT/out/mac-dist/VCMI-ReadyToPlay-macOS-CN-universal.dmg"

echo "==> Done:"
ls -lh out/mac-dist/*.dmg
