#!/usr/bin/env bash
# 可选：有合法证书时直接出已签名 IPA（xcodebuild archive + exportArchive）
# 需要 Secrets：P12_BASE64 / P12_PASSWORD / PROVISION_BASE64 / TEAM_ID
set -euo pipefail

: "${TEAM_ID:?需要 secret TEAM_ID}"
BID="${BUNDLE_ID:-com.eta.watervalve}"
VER="${MARKETING_VERSION:-1.0.0}"
BN="${BUILD_NUMBER:-1}"
METHOD="${EXPORT_METHOD:-development}"   # development / ad-hoc / enterprise / app-store

rm -rf build dist-signed
mkdir -p dist dist-signed

xcodebuild \
  -project WaterValve.xcodeproj \
  -scheme WaterValve \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build \
  -archivePath build/WaterValve.xcarchive \
  DEVELOPMENT_TEAM="$TEAM_ID" \
  CODE_SIGN_STYLE=Automatic \
  PRODUCT_BUNDLE_IDENTIFIER="$BID" \
  MARKETING_VERSION="$VER" \
  CURRENT_PROJECT_VERSION="$BN" \
  archive

cat > build/ExportOptions.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>$METHOD</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>automatic</string>
  <key>stripSwiftSymbols</key><true/>
  <key>compileBitcode</key><false/>
  <key>destination</key><string>export</string>
</dict>
</plist>
PLIST

xcodebuild -exportArchive \
  -archivePath build/WaterValve.xcarchive \
  -exportOptionsPlist build/ExportOptions.plist \
  -exportPath dist-signed

cp dist-signed/*.ipa dist/ 2>/dev/null || true
ls -lh dist dist-signed