#!/bin/bash
# Builds DropProbe (App Sandbox, ad-hoc signed) and Drag, then drops a file that lies outside the
# probe's container onto it twice: once with the URL read while the drag enters (peek), once with
# only the pasteboard's types looked at before the drop (nopeek). Prints one RESULT line per mode.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
W="${RUNNER_TEMP:-/tmp}/drop-probe"; rm -rf "$W"; mkdir -p "$W/files" "$W/DropProbe.app/Contents/MacOS"
echo "macOS $(sw_vers -productVersion) ($(sw_vers -buildVersion)) on $(uname -m)"
head -c 4096 /dev/urandom > "$W/files/dropped-file.bin"
cat > "$W/DropProbe.app/Contents/Info.plist" <<'PL'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>DropProbe</string>
<key>CFBundleIdentifier</key><string>test.dumlutest.dropprobe</string>
<key>CFBundleName</key><string>DropProbe</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>12.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PL
cat > "$W/ent.plist" <<'PL'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.security.app-sandbox</key><true/>
<key>com.apple.security.files.user-selected.read-write</key><true/>
<key>com.apple.security.files.bookmarks.app-scope</key><true/>
</dict></plist>
PL
xcrun swiftc -O "$HERE/DropProbe.swift" -o "$W/DropProbe.app/Contents/MacOS/DropProbe" || exit 1
codesign --force --sign - --entitlements "$W/ent.plist" "$W/DropProbe.app" || exit 1
xcrun swiftc -O "$HERE/Drag.swift" -o "$W/Drag" || exit 1
LOG="$HOME/Library/Containers/test.dumlutest.dropprobe/Data/Documents/probe.log"
fails=0
for mode in nopeek peek nopeek peek; do
  pkill -f "DropProbe.app/Contents/MacOS/DropProbe"; sleep 1; rm -f "$LOG"
  open -n "$W/DropProbe.app" --env PROBE_MODE="$mode" --env PROBE_OUTSIDE="$W/files/dropped-file.bin"
  for i in $(seq 1 60); do grep -q "window up" "$LOG" 2>/dev/null && break; sleep 1; done
  sleep 2
  P=$(pgrep -nf "DropProbe.app/Contents/MacOS/DropProbe")
  "$W/Drag" "$W/files/dropped-file.bin" "$P" > "$W/drag-$mode.txt" 2>&1 &
  D=$!
  for i in $(seq 1 40); do grep -q "RESULT" "$LOG" 2>/dev/null && break; sleep 1; done
  sleep 2; kill $D 2>/dev/null
  echo "$mode: $(grep -h CONTROL "$LOG" 2>/dev/null | head -1 | sed 's/^\[[a-z]*\] //') | $(grep -h entered "$LOG" 2>/dev/null | head -1 | sed 's/^\[[a-z]*\] //') | $(grep -h RESULT "$LOG" 2>/dev/null | head -1 | sed 's/^\[[a-z]*\] //') | drag: $(cat "$W/drag-$mode.txt" | tail -1)"
done
pkill -f "DropProbe.app/Contents/MacOS/DropProbe"
exit 0
