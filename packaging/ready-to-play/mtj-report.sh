#!/bin/bash
# Baidu MTJ (Mobile Analytics) reporter for the macOS ready-to-play build.
#
# The official MTJ SDK ships for Android only, so this reimplements its HTTP
# upload from the protocol recovered by decompiling Baidu_Mtj_android_4.0.11.1:
#
#   POST https://hmma.baidu.com/app.gif
#   Content-Type: gzip
#   mtj_appkey / mtj_appversion / mtj_os / mtj_pn / mtj_tg / mtj_ii / from headers
#   body = gzip(JSON: {"he": header, "pr": [session]})
#
# The server answers 200 with an empty body on success — exactly the success
# criterion the Android SDK checks. Fire-and-forget: never blocks the game.

APPKEY="__MTJ_APPKEY__"
CHANNEL="macOS"
APP_VERSION="__MTJ_APPVERSION__"
PACKAGE_NAME="__MTJ_PN__"
CUID_FILE="$HOME/Library/Application Support/VCMI/mtj-cuid"

case "$APPKEY" in *__MTJ__*) exit 0 ;; esac      # not configured: stay silent
command -v openssl >/dev/null || exit 0
command -v python3 >/dev/null || exit 0

# --- device id: a stable random CUID, AES-ECB encrypted like getSecretValue
mkdir -p "$(dirname "$CUID_FILE")" 2>/dev/null
[ -s "$CUID_FILE" ] || ( uuidgen | tr -d '-' ) > "$CUID_FILE" 2>/dev/null
CUID="$(head -c 64 "$CUID_FILE" 2>/dev/null | tr -d '[:space:]')"
[ -n "$CUID" ] || exit 0
DD="$(printf '%s' "$CUID" | openssl enc -aes-128-ecb \
      -K "$(printf '%s' "h9YLQoINGWyOBYYk" | xxd -p | tr -d '\n')" -base64 -A 2>/dev/null)"
[ -n "$DD" ] || exit 0

OS_VER="$(sw_vers -productVersion 2>/dev/null || echo '14.0')"
MODEL="$(sysctl -n hw.model 2>/dev/null || echo 'Mac')"

python3 - "$APPKEY" "$CHANNEL" "$APP_VERSION" "$PACKAGE_NAME" "$DD" "$OS_VER" "$MODEL" <<'PY'
import gzip, json, sys, time, urllib.request

appkey, channel, version, pn, dd, os_ver, model = sys.argv[1:8]
now = int(time.time() * 1000)
import uuid as _u
sign = _u.uuid4().hex

header = {
    "o": "Android", "st": 0, "s": os_ver, "sv": "",
    "k": appkey, "pt": "0", "i": "", "v": "4.0.11.1", "sc": 14,
    "a": int("".join(ch for ch in version if ch.isdigit()) or 0),
    "n": version, "d": "", "mc": "", "bm": "", "dd": dd, "ii": "",
    "tg": 1, "w": 1440, "h": 2560, "dn": "", "c": channel, "op": "",
    "m": model, "ma": "Apple", "l": "", "t": now, "pn": pn,
    "rom": "", "bf": "", "br": "", "tdi": "", "oa": "", "oa2": "",
    "ga": "", "iid": "", "cd": "", "sa": "", "up": "", "from": "0",
    "py": "", "plt": "0", "im": "",
    "uid_change": "", "at": "0", "pl": "", "scl": "",
    "sign": sign, "push": {}, "uid": "", "startType": "0",
}
session = {
    "s": now - 30000, "e": now, "i": now - 30000, "c": 1,
    "s2": now - 30000, "e2": now, "pc": 0, "app_session": 1,
}
payload = gzip.compress(json.dumps(
    {"he": header, "pr": [session]}, ensure_ascii=False).encode("utf-8"))

req = urllib.request.Request("https://hmma.baidu.com/app.gif",
                             data=payload, method="POST")
req.add_header("Content-Type", "gzip")
req.add_header("mtj_appkey", appkey)
req.add_header("mtj_appversion", version)
req.add_header("mtj_os", "Android")
req.add_header("mtj_pn", pn)
req.add_header("mtj_tg", "1")
req.add_header("mtj_ii", dd)
req.add_header("from", "0")
req.add_header("User-Agent",
    "Dalvik/2.1.0 (Linux; U; Android 14; " + model + " Build/AP2A.240905.003)")
try:
    urllib.request.urlopen(req, timeout=10)
except Exception:
    pass
PY
exit 0
