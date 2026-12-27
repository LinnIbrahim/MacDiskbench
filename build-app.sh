#!/bin/sh
# Builds MacDiskbench.app (Apple silicon and Intel) and MacDiskbench.dmg.
set -eu
cd "$(dirname "$0")"
app=MacDiskbench.app
rm -rf "$app" MacDiskbench.dmg
mkdir -p "$app/Contents/MacOS"

build() {  # $1 = arm64 or x86_64
    arch=$1
    set -- -c release --product MacDiskbench --triple "$arch-apple-macosx13.0" --scratch-path ".build/$arch"
    swift build "$@"
    cp "$(swift build "$@" --show-bin-path)/MacDiskbench" ".build/MacDiskbench-$arch"
}
build arm64 & arm=$!
build x86_64 & intel=$!
wait $arm
wait $intel
lipo -create .build/MacDiskbench-arm64 .build/MacDiskbench-x86_64 -output "$app/Contents/MacOS/MacDiskbench"
strip -S -x "$app/Contents/MacOS/MacDiskbench"  # drops debug info and local build paths

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>MacDiskbench</string>
  <key>CFBundleIdentifier</key><string>io.github.linnibrahim.macdiskbench</string>
  <key>CFBundleExecutable</key><string>MacDiskbench</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSRemovableVolumesUsageDescription</key>
  <string>MacDiskbench writes a temporary file to the drive you pick to measure its speed.</string>
</dict></plist>
PLIST
codesign --force --options runtime --entitlements MacDiskbench.entitlements --sign - "$app"

stage=$(mktemp -d)
cp -R "$app" "$stage/"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -volname MacDiskbench -srcfolder "$stage" -format UDZO MacDiskbench.dmg
rm -rf "$stage"
shasum -a 256 MacDiskbench.dmg
