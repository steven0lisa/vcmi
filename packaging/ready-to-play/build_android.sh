#!/usr/bin/env bash
# Build the ready-to-play Android APK with an auto-incremented version number.
#
# Each run bumps android/vcmi-app/build-number.txt, so every package has a
# unique versionCode (1800+build) and versionName (1.8.0.<build>). The output
# APK is copied to out/android-dist/Heroes3-Android-arm64-v<versionName>.apk.
#
# Usage:
#   ORG_GRADLE_PROJECT_baiduStatId=<key> ./packaging/ready-to-play/build_android.sh
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$REPO_ROOT"

VERSION_FILE="android/vcmi-app/build-number.txt"
BUILD_N="$(cat "$VERSION_FILE")"
BUILD_N=$((BUILD_N + 1))
echo "$BUILD_N" > "$VERSION_FILE"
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
export ORG_GRADLE_PROJECT_applicationIdSuffix="${ORG_GRADLE_PROJECT_applicationIdSuffix:-.rtp}"
export ORG_GRADLE_PROJECT_applicationLabel="${ORG_GRADLE_PROJECT_applicationLabel:-英雄无敌3}"
GRADLE="$GRADLE_USER_HOME/wrapper/dists/gradle-8.13-bin/5xuhj0ry160q40clulazy9h7d/gradle-8.13/bin/gradle"

echo "==> Gradle assembleRelease"
(cd "$GRADLE_PROJECT" && "$GRADLE" assembleRelease)

mkdir -p out/android-dist
OUT="out/android-dist/Heroes3-Android-arm64-v${VERSION}.apk"
cp "$GRADLE_PROJECT/build/outputs/apk/release/vcmi-release.apk" "$OUT"
echo "==> Done: $OUT"
