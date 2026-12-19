#!/bin/zsh
# Build the native Swift Task Manager and assemble 任务管理器.app in the project root.
set -e
cd "$(dirname "$0")"
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Library/Developer/CommandLineTools}
swift build -c release
ROOT="$(cd .. && pwd)"
APP="$ROOT/任务管理器.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Fonts"
cp .build/release/TaskManager "$APP/Contents/MacOS/TaskManager"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Optional Windows fonts (Segoe UI Variable etc.) copied by the user into ../fonts
if [ -d "$ROOT/fonts" ]; then find "$ROOT/fonts" -maxdepth 1 \( -iname '*.ttf' -o -iname '*.otf' -o -iname '*.ttc' \) -exec cp {} "$APP/Contents/Resources/Fonts/" \; ; fi
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>任务管理器</string>
  <key>CFBundleDisplayName</key><string>任务管理器</string>
  <key>CFBundleIdentifier</key><string>local.win11.taskmanager</string>
  <key>CFBundleExecutable</key><string>TaskManager</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>2.0</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSSupportsAutomaticGraphicsSwitching</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "Built $APP"
