#!/bin/bash
# Builds the Mac app from the same SwiftUI game as the iOS app, with the icon
# from the asset catalog, and leaves exactly one download in dist/:
# "Fast Food Tycoon Mac.zip". The unpacked app stays out of dist/ on purpose,
# so there is never a doubt about which file to download.
#
# Run from anywhere:  bash "Mac/build.sh"

set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Fast Food Tycoon.app"
ZIP="dist/Fast Food Tycoon Mac.zip"
BIN="FastFoodTycoon"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
ICON="Fast Food Tycoon/Assets.xcassets/AppIcon.appiconset/AppIcon.png"

rm -rf dist build
mkdir -p dist build
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "Compiling…"
swiftc -O -parse-as-library -sdk "$SDK" -target arm64-apple-macosx15.0 \
    "Fast Food Tycoon/ContentView.swift" \
    "Mac/FastFoodTycoonMac.swift" \
    -o "$APP/Contents/MacOS/$BIN"

cp "Mac/Info.plist" "$APP/Contents/Info.plist"

if [ -f "$ICON" ]; then
    echo "Building the icon…"
    python3 - "$ICON" "$APP/Contents/Resources/AppIcon.icns" <<'PY'
import os
import struct
import subprocess
import sys
import tempfile

src, out = sys.argv[1], sys.argv[2]
sizes = [("icp4", 16), ("icp5", 32), ("icp6", 64), ("ic07", 128),
         ("ic08", 256), ("ic09", 512), ("ic10", 1024)]
body = b""
for name, size in sizes:
    tmp = tempfile.mktemp(suffix=".png")
    subprocess.run(["sips", "-z", str(size), str(size), src, "--out", tmp],
                   check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    with open(tmp, "rb") as handle:
        data = handle.read()
    os.remove(tmp)
    body += name.encode("ascii") + struct.pack(">I", len(data) + 8) + data
with open(out, "wb") as handle:
    handle.write(b"icns" + struct.pack(">I", len(body) + 8) + body)
print("wrote", out)
PY
fi

xattr -cr "$APP" 2>/dev/null || true

echo "Signing…"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true

echo "Zipping…"
COPYFILE_DISABLE=1 ditto -c -k --norsrc --keepParent "$APP" "$ZIP"

echo "Done."
echo "Download: $ZIP"
