#!/bin/bash
set -euo pipefail

# 打包 macOS .app（本地 ad-hoc 签名，无需开发者团队）。
# 用法：mac/Scripts/package-app.sh
# 输出：mac/dist/HoundClassTable.app

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MAC="$ROOT/mac"
APP_NAME="HoundClassTable"
APP="$MAC/dist/$APP_NAME.app"
VERSION="${VERSION:-0.1.0}"
BUNDLE_ID="${BUNDLE_ID:-com.houndclasstable.app}"

echo "==> 构建 Web UI"
(cd "$ROOT/shared/web" && npm run build)

echo "==> 构建 release 二进制"
(cd "$MAC" && swift build -c release)

echo "==> 组装 $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$MAC/.build/release/HoundClassTable" "$APP/Contents/MacOS/"
cp "$MAC/.build/release/houndctl" "$APP/Contents/MacOS/"
cp -R "$MAC/.build/release/HoundClassTable_HoundClassTable.bundle" "$APP/Contents/Resources/"
cp -R "$ROOT/shared/web/dist" "$APP/Contents/Resources/web"
cp "$ROOT/shared/icon/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>HoundClassTable</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>HoundClassTable</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$VERSION</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <!-- 允许自建 WebDAV 使用明文 HTTP；改用 HTTPS 后应删除此例外。 -->
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsArbitraryLoads</key>
        <true/>
    </dict>
</dict>
</plist>
PLIST

plutil -lint "$APP/Contents/Info.plist" >/dev/null

echo "==> ad-hoc 签名"
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP"

touch "$APP"
echo "==> 完成：$APP"
