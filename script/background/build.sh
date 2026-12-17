#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
stage="$(mktemp -d)/Meridian 信号.app"
dest="$HOME/Library/Application Support/Meridian/Meridian 信号.app"
mkdir -p "$stage/Contents/MacOS"
swiftc -O script/background/MeridianSignals.swift -o "$stage/Contents/MacOS/MeridianSignals"
python3 - "$stage/Contents/Info.plist" <<'PY'
import plistlib,sys
from pathlib import Path
with open(sys.argv[1],"wb") as f:
    plistlib.dump(dict(CFBundleExecutable="MeridianSignals",CFBundleIdentifier="local.meridian.signals",
        CFBundleName="Meridian 信号", CFBundleDisplayName="Meridian 信号", CFBundleVersion="1",
        CFBundleShortVersionString="1.0",CFBundlePackageType="APPL",LSUIElement=True,
        NSPrincipalClass="NSApplication",MeridianPython=sys.executable,MeridianRoot=str(Path.cwd()),
        NSDocumentsFolderUsageDescription="更新本地 Meridian 行情，读取模拟账户的新信号并发送本机通知。"),f)
PY
codesign --force --sign - "$stage"
mkdir -p "$(dirname "$dest")"
ditto --norsrc "$stage" "$dest"
codesign --verify "$dest"
