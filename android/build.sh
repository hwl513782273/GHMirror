#!/bin/bash
# 手工构建 Android APK（不依赖 Gradle / Android Studio，只用 build-tools）
# 用途：一条命令产出可安装的 release APK（含 v2 签名），产物遵循 ASCII 命名。
# 调用时机：改完 Java 或前端资源后执行 ./build.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

SDK="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
BT="$SDK/build-tools/34.0.0"
# d8 34.0.0 在 JDK 21 产出的字节码上会 NPE，优先用 35.0.0 的 d8
D8="$BT/d8"
[ -x "$SDK/build-tools/35.0.0/d8" ] && D8="$SDK/build-tools/35.0.0/d8"
ANDROID_JAR="$SDK/platforms/android-34/android.jar"
VERSION_NAME="1.1.0"
VERSION_CODE="1"
KS="$ROOT/ghmirror-release.jks"
KS_PASS="ghmirror2026"
APK_NAME="GHMirror-$VERSION_NAME-android.apk"

[ -x "$BT/aapt2" ] || { echo "找不到 $BT/aapt2，请检查 Android SDK" >&2; exit 1; }
[ -f "$ANDROID_JAR" ] || { echo "找不到 android-34 平台" >&2; exit 1; }
[ -f "$KS" ] || { echo "缺少签名库 $KS（先跑 ./make_keystore.sh）" >&2; exit 1; }

WORK="/tmp/ghmirror-build-$(date +%s)"
mkdir -p "$WORK/classes" "$WORK/dex" "$WORK/gen"

echo "==> [1/6] 编译资源（aapt2 compile）"
"$BT/aapt2" compile --dir res -o "$WORK/res.zip"

echo "==> [2/6] 链接资源并生成 R.java（aapt2 link）"
"$BT/aapt2" link \
    -o "$WORK/base.apk" \
    -I "$ANDROID_JAR" \
    --manifest AndroidManifest.xml \
    -R "$WORK/res.zip" \
    --auto-add-overlay \
    --java "$WORK/gen" \
    -A assets \
    --min-sdk-version 24 \
    --target-sdk-version 34 \
    --version-code "$VERSION_CODE" \
    --version-name "$VERSION_NAME" \
    --no-version-vectors

echo "==> [3/6] 编译 Java 源码（javac）"
find src "$WORK/gen" -name "*.java" > "$WORK/sources.txt"
if ! javac -encoding UTF-8 -source 8 -target 8 -nowarn \
    -classpath "$ANDROID_JAR" \
    -d "$WORK/classes" \
    @"$WORK/sources.txt" > "$WORK/javac.log" 2>&1; then
    echo "javac 编译失败：" >&2
    grep -v "bootstrap class path" "$WORK/javac.log" | head -25 >&2
    exit 1
fi

echo "==> [4/6] 转换为 dex（d8）"
find "$WORK/classes" -name "*.class" > "$WORK/classes.txt"
if ! "$D8" --lib "$ANDROID_JAR" --min-api 24 --output "$WORK/dex" @"$WORK/classes.txt" > "$WORK/d8.log" 2>&1; then
    echo "d8 失败（前 20 行）：" >&2
    head -20 "$WORK/d8.log" >&2
    echo "工作目录：$WORK" >&2
    exit 1
fi

echo "==> [5/6] 打包 dex 并 zipalign"
cp "$WORK/base.apk" "$WORK/app.apk"
( cd "$WORK/dex" && zip -q "$WORK/app.apk" classes.dex )
"$BT/zipalign" -f 4 "$WORK/app.apk" "$WORK/aligned.apk"

echo "==> [6/6] 签名（apksigner v1+v2）"
"$BT/apksigner" sign \
    --ks "$KS" --ks-key-alias ghmirror \
    --ks-pass "pass:$KS_PASS" --key-pass "pass:$KS_PASS" \
    --out "$ROOT/$APK_NAME" \
    "$WORK/aligned.apk"

echo ""
echo "构建完成：$ROOT/$APK_NAME"
ls -lh "$ROOT/$APK_NAME"
"$BT/apksigner" verify --print-certs "$ROOT/$APK_NAME" | head -4
echo "包内文件："
unzip -l "$ROOT/$APK_NAME" | grep -E "classes.dex|assets/web|AndroidManifest|resources.arsc" | head -10
