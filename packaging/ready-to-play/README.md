# Ready-to-play packaging

This directory turns a normal VCMI build into a package that works out of the
box: Heroes III data files, maps, music and a set of community mods are
bundled inside the app itself, the launcher setup wizard is skipped and the
startup update check is disabled.

## How it works

- `config/settings.json` (installed into the package data root) is merged as
  the base layer of user settings (`JsonUtils::assembleFromFiles` merges every
  `config/settings.json` found in data roots; the user's own file wins).
  It sets `launcher.updateOnStartup=false`, `launcher.setupCompleted=true` and
  `video.showIntro=false`.
- `config/defaultMods.json` is read by `ModsPresetState::createInitialPreset()`
  on first run to pre-enable the bundled community mods.
- Heroes III files (`Data/`, `Maps/`, `Mp3/`) and extra mods live in
  `h3data/` (git-ignored, **never commit** - copyrighted content) and are
  installed into the package data root when `ENABLE_BUNDLED_H3DATA=ON`.

Data roots searched by VCMI: macOS `<VCMI.app>/Contents/Resources/Data` plus
`~/Library/Application Support/vcmi` (user files override bundled files);
Windows the install dir (next to the exe) plus `Documents\My Games\vcmi`.

## Build a ready-to-play package

```sh
# 1. Provide the data (once):
packaging/ready-to-play/prepare_h3data.sh "$HOME/Library/Application Support/vcmi"

# 2. Configure with the packaging options (macOS example):
cmake --preset macos-arm-conan-ninja-release \
  -DENABLE_BUNDLED_H3DATA=ON \
  -DBUNDLE_MAIN_EXECUTABLE=client \
  -DPACKAGE_FILE_NAME=VCMI-ReadyToPlay-macOS
```

`BUNDLE_MAIN_EXECUTABLE=client` makes the macOS bundle open straight into the
game (the launcher is still installed for mod management). Windows builds keep
their normal layout; the Windows NSIS wrapper in this directory points the
shortcuts at `VCMI_client.exe`.

## Build a ready-to-play Android APK

The Android build follows a different path: CMake cross-compiles the native
code, then a Gradle project is packaged into the APK. Only `arm64-v8a` is
covered here (the common case for modern devices).

**Important:** `androiddeployqt` (the final packaging tool shipped in the
prebuilt Android Qt package) is a Linux ELF binary with no macOS build, so the
native build must run in a Linux container. Gradle itself can then run on the
macOS host against the generated project, which is much faster and more stable
than running long Gradle tasks inside the container.

```sh
# 1. Prepare a slim asset set (drops the 489 MB VIDEO.VID cutscenes) into
#    android/vcmi-app/src/main/assets/vcmi-data/:
packaging/ready-to-play/prepare_android_assets.sh "$HOME/Library/Application Support/vcmi"

# 2. Build the Linux builder image (Dockerfile copies the pre-downloaded
#    dependencies-android-arm64-v8a.txz from the repo root; rename it to
#    .deps-android-arm64.txz first):
docker build --platform linux/amd64 -f docker/BuildAndroid-aarch64.dockerfile \
  -t vcmi-android-amd64 .

# 3. Native build inside the container (mount the repo at /vcmi):
docker run --rm --platform linux/amd64 -v "$PWD:/vcmi" \
  -e ANDROID_HOME=/usr/lib/android-sdk \
  vcmi-android-amd64 bash -c '
    cd /vcmi && export GRADLE_USER_HOME=/vcmi/.gradle-cache
    cmake -DENABLE_BUNDLED_H3DATA=ON -DANDROIDDEPLOYQT_OPTIONS=--aab \
      -DCMAKE_TOOLCHAIN_FILE=/vcmi/conan-generated-android/conan_toolchain.cmake \
      -B out/build/android-docker -G Ninja -DCMAKE_BUILD_TYPE=RelWithDebInfo
    cmake --build out/build/android-docker'

# 4. Package the APK on the macOS host (avoids container timeouts/EOF):
#    - fix jniLibs symlinks that point at container-only /root/.conan2 paths
#    - point local.properties at the host SDK, gradle.properties at the host
#      CI/android signing dir (dailySigning keystore)
#    - run the generated Gradle project:
export JAVA_HOME="$(/usr/libexec/java_home -v 17)"
export ORG_GRADLE_PROJECT_SDL_JAVA_SRC_DIR="$HOME/.conan2/p/<sdl3>/p/share/java/SDL3"
export ORG_GRADLE_PROJECT_qt5AndroidDir="$HOME/.conan2/p/<android-qt>/p/src/android/java"
cd out/build/android-docker/android-build/vcmi-app
<gradle-8.13>/bin/gradle assembleRelease
# APK: build/outputs/apk/release/vcmi-release.apk
```

**Pitfalls:** Gradle bundle download of ~460 MB assets can produce 7-8 GB of
intermediates — keep ≥10 GB free disk and delete `vcmi-app/build/intermediates`
before rebuilding. Upstream CI builds Android entirely on Linux runners and
never hits the macOS host-tool / docker issues above.

## Baidu Mobile Analytics (MTJ)

The SDK jar (`android/vcmi-app/libs/Baidu_Mtj_android_4.0.11.1.jar`) is committed,
but the **AppKey is not**: both `AndroidManifest.xml` (`${baiduStatId}` placeholder)
and Java (`BuildConfig.BAIDU_STAT_ID`) read it from a Gradle project property.
Put the key in the gitignored `.env` at the repo root instead:

```sh
cp .env.example .env
# edit .env: BAIDU_STAT_ID=<your-app-key>
./packaging/ready-to-play/build_android.sh
```

`build_android.sh` loads `.env` and exports it as `ORG_GRADLE_PROJECT_baiduStatId`;
an explicit `ORG_GRADLE_PROJECT_baiduStatId` in the environment still takes
precedence. Without either, the build stops with an error rather than shipping
a placeholder key. `.env` and `.findings/` are both in `.gitignore` — never
commit them.

At runtime, `BundledAssets.java` copies `assets/vcmi-data/{Data,Maps,Mp3,Mods,
config}` to the external VCMI data root (`Android/data/is.xyz.vcmi/files/
vcmi-data`) on first launch, guarded by a `.ready-to-play-data` marker. The
launcher then auto-starts the client and the client opens the single-player
new-game map list directly (`READY_TO_PLAY_BUNDLED` compile define). The external
user data dir wins on conflicts, so clear an old
`Android/data/is.xyz.vcmi/files/vcmi-data` when upgrading from a non-bundled
build.

