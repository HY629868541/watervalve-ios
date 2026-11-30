#!/usr/bin/env bash
# 仓库根目录如果只有一个 zip（用手机浏览器上传的那种），这里自动解压出工程
set -euo pipefail

if [ -f project.yml ] && [ -d Sources ]; then
  echo "源码已就位：$(pwd)"
  exit 0
fi

ZIP=$(/usr/bin/find . -maxdepth 1 -name '*.zip' -print -quit)
if [ -z "$ZIP" ]; then
  echo "::error::仓库根目录既没有 project.yml 也没有 zip，无法继续"
  ls -la
  exit 1
fi

echo "发现压缩包：$ZIP"
rm -rf _unzipped
/usr/bin/unzip -q -o "$ZIP" -d _unzipped

ROOT=$(/usr/bin/find _unzipped -maxdepth 3 -name project.yml -print -quit)
if [ -z "$ROOT" ]; then
  echo "::error::压缩包里没有 project.yml"
  /usr/bin/find _unzipped -maxdepth 3 | head -40
  exit 1
fi

SRC=$(dirname "$ROOT")
echo "从 $SRC 取出源码"
cp -R "$SRC"/. .
rm -rf _unzipped
ls -la