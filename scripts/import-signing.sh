#!/usr/bin/env bash
# 可选：把 Secrets 里的 P12 + mobileprovision 导入到临时 keychain。
# 只有仓库变量 SIGN_ENABLED=true 时工作流才会走到这一步。
set -euo pipefail

: "${P12_BASE64:?需要 secret P12_BASE64}"
: "${P12_PASSWORD:?需要 secret P12_PASSWORD}"

WORK="$RUNNER_TEMP/signing"
mkdir -p "$WORK"
echo "$P12_BASE64" | /usr/bin/base64 -d > "$WORK/cert.p12"

KEYCHAIN="$WORK/build.keychain-db"
KEYCHAIN_PASS="$(/usr/bin/openssl rand -hex 12)"
security create-keychain -p "$KEYCHAIN_PASS" "$KEYCHAIN"
security set-keychain-settings -lut 3600 "$KEYCHAIN"
security unlock-keychain -p "$KEYCHAIN_PASS" "$KEYCHAIN"
security import "$WORK/cert.p12" -k "$KEYCHAIN" -P "$P12_PASSWORD" \
  -T /usr/bin/codesign -T /usr/bin/security
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KEYCHAIN_PASS" "$KEYCHAIN" >/dev/null
security list-keychains -d user -s "$KEYCHAIN" $(security list-keychains -d user | tr -d '"')
security default-keychain -s "$KEYCHAIN"

# 描述文件（可选：多份就用逗号分隔的 base64 数组自行扩展）
if [ -n "${PROVISION_BASE64:-}" ]; then
  mkdir -p "$HOME/Library/MobileDevice/Provisioning Profiles"
  echo "$PROVISION_BASE64" | /usr/bin/base64 -d > "$WORK/profile.mobileprovision"
  UUID=$(security cms -D -i "$WORK/profile.mobileprovision" \
    | /usr/libexec/PlistBuddy -c 'Print :UUID' /dev/stdin)
  cp "$WORK/profile.mobileprovision" \
     "$HOME/Library/MobileDevice/Provisioning Profiles/$UUID.mobileprovision"
  security cms -D -i "$WORK/profile.mobileprovision" \
    | /usr/libexec/PlistBuddy -c 'Print :Name' /dev/stdin \
    | sed 's/^/描述文件名称：/'
fi

security find-identity -v -p codesigning
echo "证书导入完成"