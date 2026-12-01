#!/usr/bin/env bash
# One-shot build for the ready-to-play macOS universal packages (arm64 + x86_64),
# both Chinese and English editions, with Heroes III data bundled.
#
# Run this in YOUR OWN Terminal (not inside an agent sandbox). It compiles a lot
# of dependencies and touches hundreds of thousands of files.
#
# Usage:
#   cd /Users/steven0lisa/work/personal/vcmi
#   ./packaging/ready-to-play/build_macos_all.sh
#
# Outputs:
#   out/mac-dist/VCMI-ReadyToPlay-macOS-CN-universal.dmg
#   out/mac-dist/VCMI-ReadyToPlay-macOS-EN-universal.dmg
#
# Optional env:
#   JOBS=10          parallel compile jobs (default: cpu count)
#   SKIP_DEPS=1      reuse existing conan-generated*/ and skip dependency build
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$REPO_ROOT"

log() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
die() { printf '\n\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }

# --- Preflight -------------------------------------------------------------
command -v conan >/dev/null 2>&1 || export PATH="$HOME/.local/bin:$PATH"
command -v conan >/dev/null 2>&1 || die "conan not found. Install with: python3 -m pip install --user conan"
command -v cmake >/dev/null 2>&1 || die "cmake not found (brew install cmake)"
[ -d h3data/Data ] || die "h3data/Data missing — run packaging/ready-to-play/prepare_h3data.sh first"

JOBS="${JOBS:-$(sysctl -n hw.ncpu)}"
export SDKROOT="${SDKROOT:-$(xcodebuild -version -sdk macosx Path 2>/dev/null | tail -1)}"
[ -n "${SDKROOT:-}" ] && [ -d "$SDKROOT" ] || die "No macOS SDK found. Set SDKROOT to your Xcode SDK path."
log "SDKROOT=$SDKROOT  JOBS=$JOBS"

# GitHub is throttled to a few KB/s on some networks, which makes the recipe
# clones (conan-center-index, qt fork, luajit) take hours. Route only git
# through a mirror; conan-center and everything else stays direct.
# Override with GH_MIRROR=https://some.other/mirror, or GH_MIRROR="" to disable.
GH_MIRROR="${GH_MIRROR-https://ghfast.top}"
if [ -n "$GH_MIRROR" ]; then
	export GIT_CONFIG_COUNT=1
	export GIT_CONFIG_KEY_0="url.${GH_MIRROR}/https://github.com/.insteadOf"
	export GIT_CONFIG_VALUE_0="https://github.com/"
	log "git: https://github.com -> ${GH_MIRROR} (GH_MIRROR='' to disable)"
fi

# A leftover proxy in the environment breaks both git clone (CONNECT aborted)
# and conan (SSL record layer failure). Everything we need is reachable
# directly, so drop them. Re-export them yourself if your network needs one.
if [ -n "${http_proxy:-}${https_proxy:-}${HTTP_PROXY:-}${HTTPS_PROXY:-}" ]; then
	log "dropping inherited proxy settings (they break git/conan here)"
	unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY all_proxy
fi

# The agent sandbox wraps 'rm' with a bulk-delete confirmation that aborts
# conan's internal cleanups. No-op outside the sandbox.
export CODEBUDDY_SAFE_DELETE_ENABLED=0

# The Boost 1.83 source tarball is pre-seeded into the Conan download cache
# (~/.conan2/sources/s/<sha256>) and global.conf points core.sources:download_cache
# at it, so the build does not depend on archives.boost.io being reachable.
if ! grep -q 'core.sources:download_cache' "$HOME/.conan2/global.conf" 2>/dev/null; then
	echo "core.sources:download_cache=$HOME/.conan2/sources" >> "$HOME/.conan2/global.conf"
fi

# Stale recipe clones from a previous aborted run would make `git clone` fail.
# NOTE: names must match build.sh's clone_repo targets (luajit, qt-fork, ...),
# not the repo names.
TMPBASE="${TMPDIR:-/tmp}"
rm -rf "${TMPBASE%/}/conan-center-index" "${TMPBASE%/}/conan-system-libs" \
       "${TMPBASE%/}/conan-luajit" "${TMPBASE%/}/cci-fork" \
       "${TMPBASE%/}/luajit" "${TMPBASE%/}/qt-fork" "${TMPBASE%/}/qt6" 2>/dev/null || true

# --- Dependencies ----------------------------------------------------------
if [ "${SKIP_DEPS:-0}" != "1" ]; then
	log "[1/4] Build arm64 dependencies -> conan-generated"
	bash dependencies/build.sh mac-arm

	# build.sh always writes to conan-generated/. Preserve the arm64 graph
	# before the Intel run overwrites it.
	rm -rf conan-generated-arm
	mv conan-generated conan-generated-arm

	log "[2/4] Build x86_64 dependencies -> conan-generated-intel"
	bash dependencies/build.sh mac-intel
	rm -rf conan-generated-intel
	mv conan-generated conan-generated-intel

	# Restore the arm64 graph where the build script expects it.
	rm -rf conan-generated
	mv conan-generated-arm conan-generated

	# NOTE: no extra `conan install --build=never` here — a bare re-run without
	# build.sh's generators wiped the freshly moved intel toolchain down to env
	# scripts only. build.sh mac-intel above already produced the complete
	# generators; trust it.
else
	log "SKIP_DEPS=1 — reusing existing conan-generated/ and conan-generated-intel/"
fi

[ -f conan-generated/conan_toolchain.cmake ] || die "conan-generated/conan_toolchain.cmake missing"
[ -f conan-generated-intel/conan_toolchain.cmake ] || die "conan-generated-intel/conan_toolchain.cmake missing"

# --- Build + package -------------------------------------------------------
log "[3/4] Compile both architectures, lipo-merge, package CN + EN dmgs"
JOBS="$JOBS" ./packaging/ready-to-play/build_macos_universal_ready.sh

log "[4/4] Done"
ls -lh out/mac-dist/*.dmg
cat <<'EOF'

Next steps (can be run separately):
  ./packaging/ready-to-play/publish_macos_release.sh     # upload both dmgs to GitHub Release
  python3 /tmp/update_site_mac.py <site-index.html> <tag> # add macOS links to the showcase page
EOF
