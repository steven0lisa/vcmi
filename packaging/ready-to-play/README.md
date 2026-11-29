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
code, then `androiddeployqt` generates a Gradle project and builds the APK.
Only `arm64-v8a` is covered here (the common case for modern devices).

```sh
# 1. Prepare a slim asset set (drops the 489 MB VIDEO.VID cutscenes):
packaging/ready-to-play/prepare_android_assets.sh "$HOME/Library/Application Support/vcmi"

# 2. Conan deps (use the prebuilt archive from vcmi-dependencies):
conan cache restore dependencies-android-arm64-v8a.txz
export ANDROID_HOME="$HOME/Library/Android/sdk" ANDROID_SDK_ROOT="$ANDROID_HOME"
export JAVA_HOME="$(/usr/libexec/java_home -v 17)"
conan install . --output-folder=conan-generated-android --build=never \
  --profile=dependencies/conan_profiles/android-64 \
  --conf="tools.cmake.cmaketoolchain:generator=Ninja" \
  --conf="tools.android:ndk_path=$ANDROID_HOME/ndk/27.1.12297006" \
  --profile=dependencies/conan_profiles/base/android-system

# 3. CMake configure + build:
cmake -DENABLE_BUNDLED_H3DATA=ON -DH3DATA_DIR="$PWD/h3data-android" \
  -DANDROIDDEPLOYQT_OPTIONS=--aab \
  -DCMAKE_TOOLCHAIN_FILE="$PWD/conan-generated-android/conan_toolchain.cmake" \
  -B out/build/android-arm64-ready -G Ninja -DCMAKE_BUILD_TYPE=RelWithDebInfo
cmake --build out/build/android-arm64-ready

# APK: out/build/android-arm64-ready/android-build/vcmi-app/build/outputs/apk/release/vcmi-release.apk
```

**macOS-host pitfall:** the prebuilt Android Qt package was produced on Linux,
so its host tools (`moc`, `rcc`, `uic` in `~/.conan2/p/<android-qt>/p/bin/`) are
Linux ELF binaries that cannot run on macOS. Before configuring, replace them
with the host builds from the macOS Qt package (same Conan version) and keep a
`DYLD_LIBRARY_PATH` pointing at that package's `lib/` so `uic` can find
`libQt5Core`. Upstream CI builds Android on Linux runners and never hits this.

At runtime, `prepareAndroid()` extracts `h3data/{Data,Maps,Mp3,Mods,config}`
from Qt resources into the internal data root (the highest-priority VCMI data
path, `Context.getFilesDir()/vcmi-data`), guarded by a `.ready-to-play-data`
marker. The launcher then auto-starts the client and the client opens the
single-player new-game map list directly (`READY_TO_PLAY_BUNDLED` compile
define). The external user data dir still wins on conflicts, so an old
`Android/data/is.xyz.vcmi/files/vcmi-data` copy can shadow the bundled files —
clear it when upgrading from a non-bundled build.

