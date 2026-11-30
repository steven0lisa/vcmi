#!/usr/bin/env bash
# Prepare a slim H3 asset set for the ready-to-play Android build.
# Output: h3data-android/ (git-ignored, copyrighted data - NEVER commit).
#
# Rationale: Android APK/AAB has tight size limits. VIDEO.VID (489 MB of
# 3DO/NWC/HoMM3 intro movies) is pure cutscene content and is dropped;
# showIntro=false in our settings.json means it would never be played.
# All gameplay-essential LOD/snd files, maps, music and community mods
# are kept (~460 MB before compression).
#
# Usage: ./prepare_android_assets.sh <source dir with Data/ Maps/ Mp3/ Mods/>
set -euo pipefail

SRC="${1:?Usage: $0 <dir containing Data/ Maps/ Mp3/ [Mods/]>}"
[ -d "$SRC/Data" ] || { echo "ERROR: $SRC/Data not found"; exit 1; }

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# Bundled into the APK as Android assets; BundledAssets.java copies them to
# the writable VCMI data root on first launch.
DEST="$REPO_ROOT/android/vcmi-app/src/main/assets/vcmi-data"
rm -rf "$DEST"; mkdir -p "$DEST"

echo "==> Copying Data (excluding VIDEO.VID cutscenes)"
mkdir -p "$DEST/Data"
for f in "$SRC"/Data/*; do
	[ -f "$f" ] || continue
	[ "$(basename "$f")" = "VIDEO.VID" ] && continue
	cp -a "$f" "$DEST/Data/"
done
for d in Maps Mp3 Mods; do
	[ -d "$SRC/$d" ] || continue
	echo "==> Copying $d"
	cp -a "$SRC/$d" "$DEST/$d"
done

# The core 'vcmi' mod (with its translations) ships with the source tree, not
# in the user data dir. Bundle it as well so language packs (e.g. chinese.json)
# are present in the writable data root and take effect in-game.
if [ -d "$REPO_ROOT/Mods/vcmi" ]; then
	echo "==> Copying core mod Mods/vcmi (incl. translations)"
	cp -a "$REPO_ROOT/Mods/vcmi" "$DEST/Mods/vcmi"
fi

# Apply the same 1.8 mod compatibility patch as the desktop package
python3 -I "$REPO_ROOT/packaging/ready-to-play/apply_mod_patches.py" 2>/dev/null || true
python3 -I - "$DEST" <<'PY'
import re, sys
from pathlib import Path
p = Path(sys.argv[1]) / "Mods/wake-of-gods/Mods/level8Units/content/config/creatures/hellHydra.json"
if p.exists():
    s = p.read_text(encoding="utf-8")
    pat = r'\t\t\t"acidBreath" :\n\t\t\t\{\n\t\t\t\t"type" : "ACID_BREATH",\n\t\t\t\t"val" : 25,\n\t\t\t\t"addInfo" : 20\n\t\t\t\},\n'
    s2, n = re.subn(pat, '', s)
    if n:
        p.write_text(s2, encoding="utf-8")
        print("==> Patched bundled WoG ACID_BREATH")
PY

# Ready-to-play config: skip launcher setup/update, skip intro video,
# pre-enable the three community mods. Android path conventions use config/.
mkdir -p "$DEST/config"
cp "$REPO_ROOT/packaging/ready-to-play/config/settings.json" "$DEST/config/settings.json"
cp "$REPO_ROOT/packaging/ready-to-play/config/defaultMods.json" "$DEST/config/defaultMods.json"

echo "==> Done. $DEST:"
du -sh "$DEST"/* | sort -h
