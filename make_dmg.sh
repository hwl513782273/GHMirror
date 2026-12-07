#!/bin/bash
# 打包 DMG（拖入 /Applications 即用）
# 用途：把 build 里的 .app 打成带 Applications 快捷方式的 UDZO 磁盘映像。
# 调用时机：build.sh 成功后执行 ./make_dmg.sh；产物按 <最低macOS版本>-<软件名>-<版本>-<架构>.dmg 命名，绝不覆盖旧产物。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

APP_NAME="GitHub镜像下载器"
BUNDLE="$ROOT/build/$APP_NAME.app"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
DMG="$ROOT/12-$APP_NAME-$VERSION-universal.dmg"

if [ ! -d "$BUNDLE" ]; then
    echo "缺少 $BUNDLE，先跑 ./build.sh" >&2
    exit 1
fi
if [ -e "$DMG" ]; then
    echo "同名 DMG 已存在，按 additive 规则不覆盖：$DMG" >&2
    echo "如确需重建，请手动改名或升版本号。" >&2
    exit 1
fi

# 每次全新临时目录，避免 cp -R 嵌套与 safe-delete 拦截
STAGING=$(mktemp -d "$TMPDIR/gdm-dmg.XXXXXX")
cp -R "$BUNDLE" "$STAGING/"
ln -s /Applications "$STAGING/Applications"

echo "==> 打包 DMG：$(basename "$DMG")"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGING" -ov -format UDZO "$DMG" > /dev/null

# 临时目录走废纸篓收尾（不硬删）
mv "$STAGING" "$HOME/.Trash/gdm-dmg-staging-$(date +%s)" 2>/dev/null || true

echo ""
echo "DMG 已生成：$DMG"
ls -lh "$DMG"
hdiutil imageinfo "$DMG" | grep -E "Format:|Size Information" -A2 | head -8
