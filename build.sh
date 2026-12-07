#!/bin/bash
# 编译 GitHub 镜像下载器为 universal（arm64 + x86_64，最低 macOS 12）并组装 .app
# 用途：一条命令产出可直接运行的 .app（含图标、Info.plist、ad-hoc 签名）。
# 调用时机：每次改完源码后执行 ./build.sh；make_dmg.sh 会先调用它。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

APP_NAME="GitHub镜像下载器"
EXEC="GHMirror"
BUNDLE="$ROOT/build/$APP_NAME.app"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
PY="/opt/homebrew/bin/python3"
[ -x "$PY" ] || PY="python3"

mkdir -p "$ROOT/build/arm64" "$ROOT/build/x86_64"

echo "==> [1/4] 编译 arm64（macOS 12.0+）"
swiftc -O -target arm64-apple-macosx12.0 \
    -framework SwiftUI -framework AppKit \
    -o "$ROOT/build/arm64/$EXEC" Sources/*.swift

echo "==> [2/4] 编译 x86_64（macOS 12.0+，Intel 兼容）"
swiftc -O -target x86_64-apple-macosx12.0 \
    -framework SwiftUI -framework AppKit \
    -o "$ROOT/build/x86_64/$EXEC" Sources/*.swift

echo "==> [3/4] 合成 universal 二进制并组装 bundle"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"
lipo -create -output "$BUNDLE/Contents/MacOS/$EXEC" \
    "$ROOT/build/arm64/$EXEC" "$ROOT/build/x86_64/$EXEC"
chmod +x "$BUNDLE/Contents/MacOS/$EXEC"

cp Resources/Info.plist "$BUNDLE/Contents/Info.plist"
printf 'APPL????' > "$BUNDLE/Contents/PkgInfo"

# 图标：每次构建自动生成（11 档 + 四角透明校验）
echo "==> [4/4] 生成图标并签名"
"$PY" scripts/make_icon.py "$ROOT/build" > /dev/null
iconutil -c icns -o "$ROOT/build/AppIcon.icns" "$ROOT/build/AppIcon.iconset"
cp "$ROOT/build/AppIcon.icns" "$BUNDLE/Contents/Resources/AppIcon.icns"

codesign --force --deep --sign - "$BUNDLE" 2>/dev/null

echo ""
echo "构建完成：$BUNDLE"
echo "版本：$VERSION"
file "$BUNDLE/Contents/MacOS/$EXEC"
lipo -archs "$BUNDLE/Contents/MacOS/$EXEC"
