#!/usr/bin/env bash
# Sanity-check a packaged macOS .app before it is shipped.
#
# Catches the mistakes that are invisible until a user launches the game:
# missing language data, the CJK font in the wrong directory (text renders as
# tofu boxes), a translation mod without mod.json (VCMI ignores it), and a
# missing architecture slice in the universal binary.
#
# Usage: ./verify_macos_app.sh <path to .app>
set -uo pipefail

APP="${1:?Usage: $0 <path to .app>}"
DATA="$APP/Contents/Resources/Data"
NAME="$(basename "$APP" .app)"
fails=0

ok()   { printf '  \033[32mOK\033[0m   %s\n' "$*"; }
bad()  { printf '  \033[31mFAIL\033[0m %s\n' "$*"; fails=$((fails + 1)); }
need() { if [ -e "$1" ]; then ok "$2"; else bad "$2 — missing: ${1#$APP/}"; fi; }

echo "==> $NAME"

# When MTJ statistics are enabled, vcmiclient is a tiny bash wrapper that
# execs the real binary vcmiclient.bin — check the Mach-O, not the script.
CLIENT_BIN="$APP/Contents/MacOS/vcmiclient"
if head -c 40 "$CLIENT_BIN" 2>/dev/null | grep -q '#!/bin/bash'; then
	CLIENT_BIN="$APP/Contents/MacOS/vcmiclient.bin"
	ok "vcmiclient is a launch wrapper (mtj reporter)"
fi

need "$CLIENT_BIN"                                           "client binary"
need "$DATA/Data/H3bitmap.lod"                               "H3 bitmap data"
need "$DATA/config/filesystem.json"                          "filesystem.json"
need "$DATA/config/settings.json"                            "pre-seeded settings.json"
need "$DATA/config/defaultMods.json"                         "pre-seeded defaultMods.json"
need "$DATA/Mods/vcmi/mod.json"                              "core vcmi mod"
need "$DATA/Maps"                                            "maps"
need "$DATA/Mp3"                                             "music"

# Universal binary check: both slices must be present.
ARCHS="$(lipo -archs "$CLIENT_BIN" 2>/dev/null || echo unknown)"
case "$ARCHS" in
	*x86_64*arm64*|*arm64*x86_64*) ok "universal binary ($ARCHS)" ;;
	*) bad "binary is not universal (archs: $ARCHS)" ;;
esac

# --- language specific ------------------------------------------------------
LANG_SET="$(/usr/bin/plutil -extract general.language raw -o - "$DATA/config/settings.json" 2>/dev/null || echo unknown)"
case "$LANG_SET" in
	chinese)
		need "$DATA/Mods/chinese-translation/mod.json"       "chinese-translation mod.json"
		need "$DATA/Mods/chinese-translation/content"        "chinese-translation content"
		need "$DATA/config/fonts.json"                       "fonts.json (CJK)"
		# Fonts load as "Data/<file>" from the data root, i.e. Data/Data/ here.
		need "$DATA/Data/NotoSansCJK.ttf"                    "CJK font at Data/Data/"
		# A copy at Data/ (one level up) would be silently ignored — which is
		# exactly the bug that produced tofu text, so flag it.
		[ -e "$DATA/NotoSansCJK.ttf" ] && bad "stray CJK font at Data/ (must be Data/Data/)"
		;;
	english)
		[ -e "$DATA/Mods/chinese-translation" ] && bad "english build ships the chinese mod"
		ok "english edition (no CJK payload)"
		;;
	*)
		bad "settings.json has no general.language (got: $LANG_SET)"
		;;
esac

# --- size / signature -------------------------------------------------------
SIZE="$(du -sh "$APP" | cut -f1)"
echo "  size $SIZE"
codesign --verify --deep --strict "$APP" 2>/dev/null \
	&& ok "code signature valid" || bad "code signature invalid"

if [ "$fails" -gt 0 ]; then
	printf '\n\033[31m%s check(s) failed\033[0m\n' "$fails"
	exit 1
fi
printf '\n\033[32m%s looks good\033[0m\n' "$NAME"
