#!/usr/bin/env bash
# 把 .app 打成未签名 IPA：Payload/WaterValve.app → zip → dist/xxx-unsigned.ipa
set -euo pipefail

APP_DIR="build/Build/Products/Release-iphoneos"
APP=$(/usr/bin/find "$APP_DIR" -maxdepth 1 -name '*.app' -print -quit 2>/dev/null || true)
if [ -z "${APP:-}" ]; then
  echo "::error::没找到 .app，先看编译日志"
  /usr/bin/find build -maxdepth 6 -name '*.app' | head -20 || true
  exit 1
fi

NAME=$(basename "$APP" .app)
echo "产物：$APP"

mkdir -p dist
rm -rf Payload
mkdir Payload
cp -R "$APP" Payload/

# 未签名包不要带残留签名目录，否则全能签可能报签名冲突
rm -rf "Payload/$NAME.app/_CodeSignature"

/usr/bin/ditto -c -k --sequesterRsrc --keepParent "Payload/$NAME.app" "dist/$NAME-unsigned.ipa"
rm -rf Payload

ls -lh dist
/usr/bin/unzip -l "dist/$NAME-unsigned.ipa" | head -15
echo "IPA 打包完成"