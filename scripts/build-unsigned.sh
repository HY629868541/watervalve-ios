#!/usr/bin/env bash
# Release 编译，完全不签名（后面交给全能签）
set -euo pipefail

BID="${BUNDLE_ID:-com.eta.watervalve}"
VER="${MARKETING_VERSION:-1.0.0}"
BN="${BUILD_NUMBER:-1}"

echo "编译参数：BUNDLE_ID=$BID VERSION=$VER BUILD=$BN"
rm -rf build

xcodebuild \
  -project WaterValve.xcodeproj \
  -scheme WaterValve \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGN_ENTITLEMENTS="" \
  PRODUCT_BUNDLE_IDENTIFIER="$BID" \
  MARKETING_VERSION="$VER" \
  CURRENT_PROJECT_VERSION="$BN" \
  build

echo "编译完成"