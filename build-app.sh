#!/bin/sh
# Builds DiskBench.app next to this script, so it can be opened from Finder.
set -eu
cd "$(dirname "$0")"
swift build -c release --product DiskBenchApp
app=DiskBench.app
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/DiskBenchApp" "$app/Contents/MacOS/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>DiskBench</string>
  <key>CFBundleIdentifier</key><string>io.github.linnibrahim.diskbench</string>
  <key>CFBundleExecutable</key><string>DiskBenchApp</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>12.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSRemovableVolumesUsageDescription</key>
  <string>DiskBench writes a temporary file to the drive you pick to measure its speed.</string>
</dict></plist>
PLIST
codesign --force --sign - "$app"
echo "Built $PWD/$app"
