#!/usr/bin/env bash
# 把 .app 打成未签名 IPA：必须形如 Payload/WaterValve.app/…，否则全能签会报
# "The provided .ipa does not contain an app bundle."
set -euo pipefail

APP_DIR="build/Build/Products/Release-iphoneos"
APP=$(/usr/bin/find "$APP_DIR" -maxdepth 1 -name '*.app' -print -quit 2>/dev/null || true)
if [ -z "${APP:-}" ]; then
  echo "::error::没找到 .app，先看编译日志"
  /usr/bin/find build -maxdepth 6 -name '*.app' | head -20 || true
  exit 1
fi

NAME=$(basename "$APP" .app)
ROOT=$(pwd)
echo "产物：$APP"

STAGE=$(mktemp -d)
mkdir -p "$STAGE/Payload" "$ROOT/dist"
cp -R "$APP" "$STAGE/Payload/"
# 未签名包不要带残留签名目录，否则全能签可能报签名冲突
rm -rf "$STAGE/Payload/$NAME.app/_CodeSignature"
rm -f "$ROOT/dist/$NAME-unsigned.ipa"

# 关键：从 Payload 的父目录打包，zip 里才会是 Payload/xxx.app/…
( cd "$STAGE" && /usr/bin/zip -qry "$ROOT/dist/$NAME-unsigned.ipa" Payload )
rm -rf "$STAGE"

# 自检：结构不对立刻失败，不要把坏包传上去
if ! /usr/bin/unzip -l "$ROOT/dist/$NAME-unsigned.ipa" | grep -q "Payload/$NAME.app/"; then
  echo "::error::IPA 结构不对：缺少 Payload/$NAME.app"
  /usr/bin/unzip -l "$ROOT/dist/$NAME-unsigned.ipa" | head -10
  exit 1
fi
if /usr/bin/unzip -l "$ROOT/dist/$NAME-unsigned.ipa" | grep -q "_CodeSignature"; then
  echo "::error::IPA 里还有 _CodeSignature，不是干净的未签名包"
  exit 1
fi

ls -lh dist
/usr/bin/unzip -l "dist/$NAME-unsigned.ipa" | head -12
echo "IPA 打包完成（Payload 结构自检通过）"