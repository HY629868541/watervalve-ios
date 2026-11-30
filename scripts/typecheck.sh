#!/usr/bin/env bash
# 只做类型检查（不产出二进制），能最快暴露语法/类型错误
set -euo pipefail

SDK=$(xcrun --sdk iphoneos --show-sdk-path)
echo "iPhoneOS SDK: $SDK"
xcrun swiftc -typecheck \
  -sdk "$SDK" \
  -target arm64-apple-ios15.0 \
  -swift-version 5 \
  Sources/*.swift
echo "Swift 类型检查通过"