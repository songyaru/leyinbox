#!/bin/sh
# 构建并组装 乐音盒.app（SwiftPM 可执行 + 手工 .app 壳）
set -e
cd "$(dirname "$0")"

swift build -c release

APP=build/乐音盒.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/LeyinBoxMac "$APP/Contents/MacOS/"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>乐音盒</string>
    <key>CFBundleDisplayName</key><string>乐音盒</string>
    <key>CFBundleIdentifier</key><string>com.leyinbox.mac</string>
    <key>CFBundleExecutable</key><string>LeyinBoxMac</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.3.0</string>
    <key>CFBundleIconFile</key><string>icon</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsLocalNetworking</key><true/>
        <key>NSExceptionDomains</key>
        <dict>
            <key>127.0.0.1</key>
            <dict><key>NSExceptionAllowsInsecureHTTPLoads</key><true/></dict>
        </dict>
    </dict>
</dict>
</plist>
PLIST

# 内嵌服务端：runtime/（leno 解释器+模块）+ app/（协议+壳）打进 bundle。
# 源 = 开发区 leyinbox-api（LEYINBOX_SERVER_SRC 可覆盖）；library/data 不进包。
SERVER_SRC="${LEYINBOX_SERVER_SRC:-$(cd .. && pwd)/leyinbox-api}"
if [ -x "$SERVER_SRC/runtime/leno" ]; then
    rsync -a --delete --exclude .lenocache "$SERVER_SRC/runtime/" "$APP/Contents/Resources/server/runtime/"
    rsync -a --delete --exclude .lenocache --exclude config-dev.json "$SERVER_SRC/app/" "$APP/Contents/Resources/server/app/"
    echo "server embedded from $SERVER_SRC"
else
    echo "warn: server source not found at $SERVER_SRC — bundle without embedded server"
fi

# 图标：tools/make-icon.swift 生成的 1024 主图 → 全套尺寸 icns
if [ -f icon-1024.png ]; then
    TMP=$(mktemp -d)
    mkdir -p "$TMP/icon.iconset"
    for size in 16 32 128 256 512; do
        sips -z $size $size icon-1024.png --out "$TMP/icon.iconset/icon_${size}x${size}.png" >/dev/null 2>&1
        d=$((size * 2))
        sips -z $d $d icon-1024.png --out "$TMP/icon.iconset/icon_${size}x${size}@2x.png" >/dev/null 2>&1
    done
    iconutil -c icns "$TMP/icon.iconset" -o "$APP/Contents/Resources/icon.icns" 2>/dev/null || true
    rm -rf "$TMP"
fi

echo "built: $APP"