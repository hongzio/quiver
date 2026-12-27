#!/bin/bash
# CI 전용: Apple Silicon 용 Quiver.app 을 만들어 build/Quiver.zip 으로 묶는다. 사용: package.sh <version>
set -euo pipefail
cd "$(dirname "$0")/.."
version="$1"
flags=(-c release --arch arm64)

swift build "${flags[@]}"
app="build/Quiver.app"
rm -rf build
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp "$(swift build "${flags[@]}" --show-bin-path)/Quiver" "$app/Contents/MacOS/Quiver"
# 디버그 심볼을 빼면 실행 파일이 절반 이하로 준다. 서명보다 먼저 해야 한다
strip "$app/Contents/MacOS/Quiver"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>local.quiver</string>
    <key>CFBundleName</key><string>Quiver</string>
    <key>CFBundleExecutable</key><string>Quiver</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
# 고정 인증서로 서명해야 업데이트 후에도 macOS 권한이 유지된다
codesign --force --sign "${SIGN_IDENTITY:?서명 인증서가 필요합니다}" "$app"
ditto -c -k --keepParent "$app" build/Quiver.zip
