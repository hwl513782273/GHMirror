#!/bin/bash
# 生成自签名发布密钥库（只需跑一次）
# 用途：APK 侧载安装需要一个稳定的签名；此密钥库随仓库保存，保证后续升级签名一致。
# 调用时机：首次构建前执行；已存在则跳过。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
KS="$ROOT/ghmirror-release.jks"

if [ -f "$KS" ]; then
    echo "密钥库已存在，跳过：$KS"
    exit 0
fi

keytool -genkeypair -v \
    -keystore "$KS" \
    -alias ghmirror \
    -keyalg RSA -keysize 2048 -validity 10000 \
    -storepass ghmirror2026 -keypass ghmirror2026 \
    -dname "CN=banqiu, OU=GHMirror, O=banqiu, L=Unknown, ST=Unknown, C=CN" 2>&1 | tail -5

echo ""
echo "已生成：${KS}（storepass/keypass 均为 ghmirror2026，alias=ghmirror）"
