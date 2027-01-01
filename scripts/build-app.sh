#!/bin/sh
set -eu

project_dir="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$project_dir"

configuration="${FORMOSA_BUILD_CONFIGURATION:-debug}"
version="${FORMOSA_VERSION:-0.1.0}"

swift build -c "$configuration"
binary_dir="$(swift build -c "$configuration" --show-bin-path)"
app="$project_dir/build/Formosa Weather.app"
signing_identity="${FORMOSA_CODESIGN_IDENTITY:-$(git config --local --get formosa.codesignIdentity 2>/dev/null || true)}"
signing_identity="${signing_identity:--}"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary_dir/FormosaWeather" "$app/Contents/MacOS/FormosaWeather"
cp -R "$binary_dir/FormosaWeather_FormosaWeather.bundle" "$app/Contents/Resources/"
if [ -f "$project_dir/Assets/AppIcon.icns" ]; then
    cp "$project_dir/Assets/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
fi
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "https://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_TW</string>
    <key>CFBundleDisplayName</key>
    <string>Formosa Weather</string>
    <key>CFBundleExecutable</key>
    <string>FormosaWeather</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>tw.formosa-weather.app</string>
    <key>CFBundleName</key>
    <string>Formosa Weather</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${version}</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSLocationUsageDescription</key>
    <string>使用目前位置，在這台 Mac 上判斷鄉鎮市區並選擇附近的氣象觀測站。</string>
    <key>NSLocationWhenInUseUsageDescription</key>
    <string>使用目前位置，在這台 Mac 上判斷鄉鎮市區並選擇附近的氣象觀測站。</string>
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --timestamp=none --sign "$signing_identity" "$app"
codesign --verify "$app"
printf '%s\n' "$app"
