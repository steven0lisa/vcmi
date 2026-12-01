#!/usr/bin/env bash
# Publish one Heroes III Android release: build CN + EN under a single version
# number, create a GitHub Release with an English changelog, upload both APKs
# and optionally update the showcase site.
#
# One release per version — this is what makes the GitHub Releases page list
# every published version instead of overwriting a single release.
#
# Usage:
#   cp .env.example .env   # then set BAIDU_STAT_ID (gitignored)
#   ./packaging/ready-to-play/publish_android_release.sh
#
# Optional environment:
#   GITHUB_REPO=steven0lisa/vcmi     repository that hosts the release
#   SITE_REPO=/path/to/steven0lisa.github.io   update download links there too
#   REPO_REMOTE=fork                 remote used to push the code branch
#
# Prerequisite: native libraries are up to date in
# out/build/android-docker (run the Docker native build after touching C++).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$REPO_ROOT"

GITHUB_REPO="${GITHUB_REPO:-steven0lisa/vcmi}"
CHANGELOG="packaging/ready-to-play/CHANGELOG.md"
[ -f "$CHANGELOG" ] || { echo "ERROR: $CHANGELOG not found"; exit 1; }

TOKEN=$(git credential fill <<< $'protocol=https\nhost=github.com\n' 2>/dev/null | grep '^password=' | cut -d= -f2-)
[ -n "$TOKEN" ] || { echo "ERROR: no GitHub credential in keychain"; exit 1; }

# --- 1. build both language variants under one version -----------------------
echo "==> Building Chinese variant (bumps the version)"
LANG=cn ./packaging/ready-to-play/build_android.sh

VERSION=$(cat android/vcmi-app/build-number.txt)
VERSION="1.8.0.${VERSION}"
echo "==> Version under release: ${VERSION}"

echo "==> Building English variant (same version)"
SKIP_BUMP=1 LANG=en ./packaging/ready-to-play/build_android.sh

CN_APK="out/android-dist/Heroes3-Android-arm64-CN-v${VERSION}.apk"
EN_APK="out/android-dist/Heroes3-Android-arm64-v${VERSION}.apk"
[ -f "$CN_APK" ] || { echo "ERROR: $CN_APK missing"; exit 1; }
[ -f "$EN_APK" ] || { echo "ERROR: $EN_APK missing"; exit 1; }

# --- 2. release body: the changelog section for this version -----------------
SECTION=$(python3 - "$CHANGELOG" "$VERSION" <<'PY'
import re, sys
text = open(sys.argv[1], encoding='utf-8').read()
version = sys.argv[2]
m = re.search(r'^## v' + re.escape(version) + r'.*?(?=^## |\Z)', text, re.M | re.S)
if not m:
    sys.exit(0)
print(m.group(0).strip())
PY
)
[ -n "$SECTION" ] || { echo "ERROR: no changelog section for v${VERSION} in $CHANGELOG"; exit 1; }

BODY=$(cat <<EOF
Ready-to-play Heroes III for Android — bundled game data, no setup required.

${SECTION}

### Downloads

| File | Edition | Package |
|---|---|---|
| \`Heroes3-Android-arm64-CN-v${VERSION}.apk\` | Chinese UI | \`is.xyz.vcmi.rtpcn\` |
| \`Heroes3-Android-arm64-v${VERSION}.apk\` | English UI | \`is.xyz.vcmi.rtp\` |

Both editions can be installed side by side. Upgrading in place keeps your
saves — do not uninstall first.

- arm64-v8a, signed with the VCMI daily keystore
- Bundled Heroes III data, 158 maps, music and community mods
EOF
)

# --- 3. create the versioned release ----------------------------------------
TAG="android-v${VERSION}"
echo "==> Creating release ${TAG}"
python3 - "$TAG" "$VERSION" > /tmp/release-body.json <<'PY'
import json, os, sys
print(json.dumps({
    "tag_name": sys.argv[1],
    "name": f"Android v{sys.argv[2]} (CN + EN)",
    "body": os.environ["BODY"],
    "draft": False,
    "prerelease": False,
}, ensure_ascii=False))
PY
RESP=$(BODY="$BODY" python3 - "$TAG" "$VERSION" <<'PY'
import json, os, sys
print(json.dumps({
    "tag_name": sys.argv[1],
    "name": f"Android v{sys.argv[2]} (CN + EN)",
    "body": os.environ["BODY"],
    "draft": False,
    "prerelease": False,
}, ensure_ascii=False))
PY
)
RELEASE_ID=$(curl -s -H "Authorization: token $TOKEN" -H "Accept: application/vnd.github+json" \
  -X POST "https://api.github.com/repos/${GITHUB_REPO}/releases" \
  --data-binary "$RESP" | python3 -c "import json,sys;d=json.load(sys.stdin);print(d.get('id') or '')")
[ -n "$RELEASE_ID" ] || { echo "ERROR: failed to create release ${TAG}"; exit 1; }
echo "==> Release id: ${RELEASE_ID}"

# --- 4. upload the two APKs (with retries) ----------------------------------
upload() {
	local file="$1" name="$2" attempt=1
	while [ $attempt -le 6 ]; do
		echo "==> Uploading ${name} (attempt ${attempt})"
		RES=$(curl -s --max-time 1800 -H "Authorization: token $TOKEN" \
			-H "Content-Type: application/octet-stream" \
			-X POST "https://uploads.github.com/repos/${GITHUB_REPO}/releases/${RELEASE_ID}/assets?name=${name}" \
			--data-binary @"$file")
		STATE=$(echo "$RES" | python3 -c "import json,sys;d=json.load(sys.stdin);print(d.get('state',''))" 2>/dev/null)
		[ "$STATE" = "uploaded" ] && { echo "==> Uploaded ${name}"; return 0; }
		echo "    retry after: $(echo "$RES" | head -c 120)"
		attempt=$((attempt + 1))
	done
	return 1
}
upload "$CN_APK" "$(basename "$CN_APK")" || exit 1
upload "$EN_APK" "$(basename "$EN_APK")" || exit 1

# --- 5. optionally refresh the showcase site --------------------------------
if [ -n "${SITE_REPO:-}" ] && [ -f "$SITE_REPO/index.html" ]; then
	echo "==> Updating site links in ${SITE_REPO}"
	python3 - "$SITE_REPO/index.html" "$VERSION" <<'PY'
import re, sys
path, version = sys.argv[1], sys.argv[2]
s = open(path, encoding='utf-8').read()
# rewrite any previous android-vX.Y.Z tag / apk filenames to this version
s = re.sub(r'android-v\d+\.\d+\.\d+\.\d+', f'android-v{version}', s)
s = re.sub(r'Heroes3-Android-arm64-CN-v\d+\.\d+\.\d+\.\d+\.apk', f'Heroes3-Android-arm64-CN-v{version}.apk', s)
s = re.sub(r'Heroes3-Android-arm64-EN-v\d+\.\d+\.\d+\.\d+\.apk', f'Heroes3-Android-arm64-v{version}.apk', s)
s = re.sub(r'Heroes3-Android-arm64-v\d+\.\d+\.\d+\.\d+\.apk(?=\")', f'Heroes3-Android-arm64-v{version}.apk', s)
open(path, 'w', encoding='utf-8').write(s)
print('site links updated')
PY
	git -C "$SITE_REPO" add index.html
	git -C "$SITE_REPO" commit -m "Update downloads to v${VERSION}" || true
	git -C "$SITE_REPO" push origin main || echo "WARN: site push failed"
fi

echo
echo "==> Published: https://github.com/${GITHUB_REPO}/releases/tag/${TAG}"
echo "    ${CN_APK}"
echo "    ${EN_APK}"
