#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
MODE="${1:-run}"
APP_NAME=MeridianUpdate
BUNDLE_ID=local.meridian.indexupdate
DEST="$PWD/dist/一键更新 Meridian.app"
# Sign outside iCloud Drive before Finder adds File Provider attributes.
STAGE="$(mktemp -d)"
BUNDLE="$STAGE/一键更新 Meridian.app"
BIN="$BUNDLE/Contents/MacOS/$APP_NAME"
PLIST="$BUNDLE/Contents/Info.plist"
pkill -x "$APP_NAME" >/dev/null 2>&1 || true
swift build -c release
mkdir -p "$BUNDLE/Contents/MacOS"
install -m 755 "$(swift build -c release --show-bin-path)/$APP_NAME" "$BIN"
python3 - "$PLIST" "$BUNDLE_ID" "$APP_NAME" <<'PY'
from pathlib import Path
import plistlib
import sys
with open(sys.argv[1], 'wb') as f:
    plistlib.dump(dict(CFBundleExecutable=sys.argv[3], CFBundleIdentifier=sys.argv[2],
        CFBundleName="一键更新 Meridian", CFBundlePackageType="APPL",
        CFBundleVersion="5", CFBundleShortVersionString="1.5",
        CFBundleDevelopmentRegion="zh_CN", LSMinimumSystemVersion="14.0",
        NSPrincipalClass="NSApplication", MeridianPython=sys.executable,
        MeridianProject=str(Path.cwd()),
        NSDocumentsFolderUsageDescription="读取 Meridian 的采集脚本并将行情保存到项目的 data 文件夹。"), f)
PY
codesign --force --sign - "$BUNDLE"
mkdir -p "$PWD/dist"
ditto --norsrc "$BUNDLE" "$DEST"
codesign --verify "$DEST"
open_app() {
    /usr/bin/open -n "$DEST"
}
case "$MODE" in
    run) open_app ;;
    --debug|debug) lldb -- "$BIN" ;;
    --logs|logs) open_app; /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\"" ;;
    --telemetry|telemetry) open_app; /usr/bin/log stream --info --style compact --predicate "subsystem == \"$BUNDLE_ID\"" ;;
    --verify|verify) open_app; sleep 2; pgrep -x "$APP_NAME" ;;
    *) echo "usage: $0 [run|--debug|--logs|--telemetry|--verify]" >&2; exit 2 ;;
esac
