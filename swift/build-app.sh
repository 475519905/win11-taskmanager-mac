#!/bin/zsh
# Build the native Swift Task Manager and assemble 任务管理器.app in the project root.
#   ./build-app.sh              native architecture only
#   ./build-app.sh --universal  Apple Silicon + Intel (used for GitHub releases)
set -e
cd "$(dirname "$0")"
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Library/Developer/CommandLineTools}
if [ "$1" != "--universal" ]; then
  swift build -c release
  BIN=.build/release/TaskManager
else
  swift build -c release --scratch-path .build/arm64 --triple arm64-apple-macosx14.0
  swift build -c release --scratch-path .build/x86_64 --triple x86_64-apple-macosx14.0
  lipo -create -output .build/TaskManager-universal \
    .build/arm64/release/TaskManager .build/x86_64/release/TaskManager
  BIN=.build/TaskManager-universal
fi
ROOT="$(cd .. && pwd)"
APP="$ROOT/任务管理器.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Fonts"
cp "$BIN" "$APP/Contents/MacOS/TaskManager"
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
  <key>CFBundleShortVersionString</key><string>1.0.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSSupportsAutomaticGraphicsSwitching</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "Built $APP"
