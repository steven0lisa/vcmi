#!/usr/bin/env bash
# Build the ready-to-play Android APK with an auto-incremented version number.
#
# Each run bumps android/vcmi-app/build-number.txt, so every package has a
# unique versionCode (1800+build) and versionName (1.8.0.<build>).
#
# Usage:
#   LANG=cn|en ./packaging/ready-to-play/build_android.sh
#   LANG=en -> package is.xyz.vcmi.rtp   (English UI, default)
#   LANG=cn -> package is.xyz.vcmi.rtpcn (Chinese UI, general.language=chinese)
# The two variants have different package names and can coexist on one device.
#
# The Baidu Analytics AppKey is read from the gitignored .env at the repo root
# (see .env.example). An explicit ORG_GRADLE_PROJECT_baiduStatId still wins.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$REPO_ROOT"

if [ -z "${ORG_GRADLE_PROJECT_baiduStatId:-}" ]; then
	ENV_FILE="$REPO_ROOT/.env"
	[ -f "$ENV_FILE" ] || { echo "ERROR: $ENV_FILE not found — copy .env.example and set BAIDU_STAT_ID"; exit 1; }
	set -a
	# shellcheck disable=SC1090
	. "$ENV_FILE"
	set +a
	[ -n "${BAIDU_STAT_ID:-}" ] || { echo "ERROR: BAIDU_STAT_ID is empty in $ENV_FILE"; exit 1; }
	export ORG_GRADLE_PROJECT_baiduStatId="$BAIDU_STAT_ID"
fi

LANG_VARIANT="${LANG:-en}"
case "$LANG_VARIANT" in
	en|cn) ;;
	*) echo "ERROR: LANG must be 'en' or 'cn'"; exit 1 ;;
esac

if [ "$LANG_VARIANT" = "cn" ]; then
	SUFFIX=".rtpcn"
	CONFIG_SRC="packaging/ready-to-play/config-cn"
	NAME_SUFFIX="-CN"
else
	SUFFIX=".rtp"
	CONFIG_SRC="packaging/ready-to-play/config"
	NAME_SUFFIX=""
fi

VERSION_FILE="android/vcmi-app/build-number.txt"
BUILD_N="$(cat "$VERSION_FILE")"
if [ "${SKIP_BUMP:-0}" = "1" ]; then
	# Reuse the current build number: used for the second language variant of
	# the same release, so CN and EN share one version number / one Release.
	echo "==> Reusing build number ${BUILD_N} (SKIP_BUMP=1)"
else
	BUILD_N=$((BUILD_N + 1))
	echo "$BUILD_N" > "$VERSION_FILE"
fi
VERSION="1.8.0.${BUILD_N}"
echo "==> Building version ${VERSION} (versionCode $((1800 + BUILD_N)))"

GRADLE_PROJECT="out/build/android-docker/android-build/vcmi-app"
[ -d "$GRADLE_PROJECT" ] || { echo "ERROR: Gradle project not found. Run the native build / androiddeployqt first."; exit 1; }

# androiddeployqt regenerates build.gradle from the source template; apply our
# version logic + Baidu Analytics dependency to the generated copy.
cp android/vcmi-app/build.gradle "$GRADLE_PROJECT/build.gradle"
python3 - "$GRADLE_PROJECT/build.gradle" <<'PY'
import sys
p=sys.argv[1]; s=open(p).read()
s=s.replace("def buildNumberFile = file('build-number.txt')",
            "def buildNumberFile = file('../../../../../android/vcmi-app/build-number.txt')")
open(p,'w').write(s)
PY

# Keep the generated manifest's Qt bundled-library settings (androiddeployqt
# replaces them with vcmiclient / 1); only apply our own label + analytics.
MANIFEST="out/build/android-docker/android-build/AndroidManifest.xml"
python3 - "$MANIFEST" <<'PY'
import sys, re
p=sys.argv[1]; s=open(p).read()
s=re.sub(r'android:label="[^"]*"', 'android:label="@string/app_name"', s, count=1)
if 'BaiduMobAd_STAT_ID' not in s:
    # insert right after the <application ...> opening tag
    s=re.sub(r'(<application\b[^>]*>)',
             r'\1\n'
             '\t\t<meta-data android:name="BaiduMobAd_STAT_ID" android:value="${baiduStatId}" />\n'
             '\t\t<meta-data android:name="BaiduMobAd_CHANNEL" android:value="Baidu Market" />\n'
             '\t\t<meta-data android:name="BaiduMobAd_EXCEPTION_LOG" android:value="true" />\n'
             '\t\t<meta-data android:name="BaiduMobAd_ONLY_WIFI" android:value="false" />',
             s, count=1)
open(p,'w').write(s)
PY

# Copy localized string resources (app_name) into the generated project
for d in values values-zh; do
    cp "android/vcmi-app/src/main/res/$d/strings.xml" "$GRADLE_PROJECT/src/main/res/$d/strings.xml"
done
# androiddeployqt emits its own app_name=vcmiclient; drop it to avoid duplicates
python3 - <<'PY'
p='out/build/android-docker/android-build/res/values/strings.xml'
s=open(p).read()
s=s.replace('<string name="app_name" translatable="false">vcmiclient</string>','')
open(p,'w').write(s)
PY

# Sync the full prepared asset tree (Data/Maps/Mp3/Mods incl. the core vcmi mod
# with translations) into the generated Gradle project, then override the
# language-specific pre-seeded settings. This is what BundledAssets.java copies
# to the data root on first launch.
ASSET_ROOT="$GRADLE_PROJECT/src/main/assets"
rm -rf "$ASSET_ROOT/vcmi-data"
cp -a "android/vcmi-app/src/main/assets/vcmi-data" "$ASSET_ROOT/vcmi-data"
mkdir -p "$ASSET_ROOT/vcmi-data/config"
cp "$CONFIG_SRC/settings.json" "$ASSET_ROOT/vcmi-data/config/settings.json"
cp "$CONFIG_SRC/defaultMods.json" "$ASSET_ROOT/vcmi-data/config/defaultMods.json"
if [ "$LANG_VARIANT" = "cn" ]; then
	# The standalone Chinese translation mod carries the full H3 text
	# translations plus localized main-menu sprites (Chinese buttons).
	cp -a "packaging/ready-to-play/assets-cn/chinese-translation" \
	      "$ASSET_ROOT/vcmi-data/Mods/chinese-translation"
	# VCMI's bundled NotoSerif fonts have no CJK glyphs -> Chinese text renders
	# as diamond tofu boxes. Ship a CJK font (named .ttf so VCMI's resource
	# scanner picks it up) and point fonts.json at it.
	cp "packaging/ready-to-play/config-cn/fonts/NotoSansCJK.ttf" \
	   "$ASSET_ROOT/vcmi-data/Data/NotoSansCJK.ttf"
	cp "packaging/ready-to-play/config-cn/fonts/fonts.json" \
	   "$ASSET_ROOT/vcmi-data/config/fonts.json"
fi
echo "==> Language variant: $LANG_VARIANT (package suffix $SUFFIX)"

cat > "$GRADLE_PROJECT/gradle.properties" <<EOF
signingRoot=$REPO_ROOT/CI/android
signingConfig=dailySigning
EOF
cat > out/build/android-docker/android-build/local.properties <<EOF
sdk.dir=$HOME/Library/Android/sdk
EOF

export GRADLE_USER_HOME="$REPO_ROOT/.gradle-cache"
export JAVA_HOME="$(/usr/libexec/java_home -v 17)"
export ORG_GRADLE_PROJECT_SDL_JAVA_SRC_DIR="$HOME/.conan2/p/sdl97f76e9fc98ca/p/share/java/SDL3"
export ORG_GRADLE_PROJECT_qt5AndroidDir="$HOME/.conan2/p/qt4ec2003edfe72/p/src/android/java"
export ORG_GRADLE_PROJECT_applicationIdSuffix="$SUFFIX"
export ORG_GRADLE_PROJECT_applicationLabel="${ORG_GRADLE_PROJECT_applicationLabel:-英雄无敌3}"
GRADLE="$GRADLE_USER_HOME/wrapper/dists/gradle-8.13-bin/5xuhj0ry160q40clulazy9h7d/gradle-8.13/bin/gradle"

echo "==> Gradle assembleRelease"
(cd "$GRADLE_PROJECT" && "$GRADLE" assembleRelease)

mkdir -p out/android-dist
OUT="out/android-dist/Heroes3-Android-arm64${NAME_SUFFIX}-v${VERSION}.apk"
cp "$GRADLE_PROJECT/build/outputs/apk/release/vcmi-release.apk" "$OUT"
echo "==> Done: $OUT"
