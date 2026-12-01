#!/usr/bin/env bash
# Publish the ready-to-play macOS universal apps (CN + EN) to GitHub Releases.
# Uploads the two DMGs produced by build_macos_universal_ready.sh under one
# version tag, with an English release body and a changelog section.
#
# Usage:
#   ./packaging/ready-to-play/publish_macos_release.sh
#
# Optional environment:
#   GITHUB_REPO=steven0lisa/vcmi   repository that hosts the release
#   MAC_TAG=mac-v1.8.0.1           release tag (default: mac-v<version>)
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$REPO_ROOT"

GITHUB_REPO="${GITHUB_REPO:-steven0lisa/vcmi}"
CHANGELOG="packaging/ready-to-play/CHANGELOG.md"

CN_DMG="out/mac-dist/VCMI-ReadyToPlay-macOS-CN-universal.dmg"
EN_DMG="out/mac-dist/VCMI-ReadyToPlay-macOS-EN-universal.dmg"
for f in "$CN_DMG" "$EN_DMG"; do
	[ -f "$f" ] || { echo "ERROR: $f missing — run build_macos_universal_ready.sh first"; exit 1; }
done

VERSION="${MAC_VERSION:-$(git describe --tags --match 'android-v*' --abbrev=0 2>/dev/null | sed 's/^android-v//' || true)}"
[ -n "$VERSION" ] || VERSION="1.8.0.16"
TAG="${MAC_TAG:-mac-v${VERSION}}"

TOKEN=$(git credential fill <<< $'protocol=https\nhost=github.com\n' 2>/dev/null | grep '^password=' | cut -d= -f2-)
[ -n "$TOKEN" ] || { echo "ERROR: no GitHub credential in keychain"; exit 1; }

 SECTION=$(python3 - "$CHANGELOG" "$VERSION" <<'PY'
import re, sys
text = open(sys.argv[1], encoding='utf-8').read()
version = sys.argv[2]
for pattern in (r'^## macOS v' + re.escape(version) + r'.*?(?=^## |\Z)',
                r'^## v' + re.escape(version) + r'.*?(?=^## |\Z)'):
    m = re.search(pattern, text, re.M | re.S)
    if m:
        print(m.group(0).strip())
        break
PY
)

BODY=$(cat <<EOF
Ready-to-play Heroes III for macOS — universal (Apple Silicon + Intel), bundled
game data, no setup required. Two editions that can coexist on one Mac.

${SECTION}

### Downloads

| File | App | Edition | UI |
|---|---|---|---|
| \`VCMI-ReadyToPlay-macOS-CN-universal.dmg\` | 英雄无敌3 | Chinese | 中文界面 |
| \`VCMI-ReadyToPlay-macOS-EN-universal.dmg\` | Heroes III | English | English UI |

- Universal binary: arm64 + x86_64 (macOS 11.0+)
- Bundled Heroes III data, 158 maps, music and community mods
- Ad-hoc signed — if Gatekeeper blocks it, right-click → Open
EOF
)

echo "==> Creating release ${TAG}"
RESP=$(BODY="$BODY" python3 - "$TAG" "$VERSION" <<'PY'
import json, os, sys
print(json.dumps({
    "tag_name": sys.argv[1],
    "name": f"macOS v{sys.argv[2]} (CN + EN, universal)",
    "body": os.environ["BODY"],
    "draft": False,
    "prerelease": False,
}, ensure_ascii=False))
PY
)
REL=$(curl -s -H "Authorization: token $TOKEN" -H "Accept: application/vnd.github+json" \
	-X POST "https://api.github.com/repos/${GITHUB_REPO}/releases" \
	--data-binary "$RESP")
RELEASE_ID=$(echo "$REL" | python3 -c "import json,sys;d=json.load(sys.stdin);print(d.get('id') or '')")
if [ -z "$RELEASE_ID" ]; then
	# tag may already exist — look it up
	RELEASE_ID=$(curl -s -H "Authorization: token $TOKEN" \
		"https://api.github.com/repos/${GITHUB_REPO}/releases/tags/${TAG}" | \
		python3 -c "import json,sys;d=json.load(sys.stdin);print(d.get('id') or '')")
fi
[ -n "$RELEASE_ID" ] || { echo "ERROR: failed to create/find release ${TAG}: $REL"; exit 1; }
echo "==> Release id: ${RELEASE_ID}"

upload() {
	local file="$1" name="$2" attempt=1
	while [ $attempt -le 6 ]; do
		echo "==> Uploading ${name} (attempt ${attempt})"
		RES=$(curl -s --max-time 3600 -H "Authorization: token $TOKEN" \
			-H "Content-Type: application/octet-stream" \
			-X POST "https://uploads.github.com/repos/${GITHUB_REPO}/releases/${RELEASE_ID}/assets?name=${name}" \
			--data-binary @"$file")
		STATE=$(echo "$RES" | python3 -c "import json,sys;d=json.load(sys.stdin);print(d.get('state',''))" 2>/dev/null)
		[ "$STATE" = "uploaded" ] && { echo "==> Uploaded ${name}"; return 0; }
		echo "    retry after: $(echo "$RES" | head -c 200)"
		attempt=$((attempt + 1))
	done
	return 1
}
upload "$CN_DMG" "$(basename "$CN_DMG")" || exit 1
upload "$EN_DMG" "$(basename "$EN_DMG")" || exit 1

echo
echo "==> Published: https://github.com/${GITHUB_REPO}/releases/tag/${TAG}"
