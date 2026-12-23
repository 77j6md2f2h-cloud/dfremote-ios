#!/bin/bash
# 在没有开发者账号的 Mac 上，编出未签名 ipa（给巨魔 TrollStore 用）
# 用法：./scripts/make-ipa.sh
set -e

cd "$(dirname "$0")/.."

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "需要 XcodeGen：brew install xcodegen"
  exit 1
fi

xcodegen generate

xcodebuild \
  -project DFRemote.xcodeproj \
  -scheme DFRemote \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build

APP="build/Build/Products/Release-iphoneos/DFRemote.app"
rm -rf Payload
mkdir -p Payload
cp -R "$APP" Payload/
zip -qry DFRemote-v1.0-unsigned.ipa Payload

echo "已生成：$(pwd)/DFRemote-v1.0-unsigned.ipa"
lipo -info Payload/DFRemote.app/DFRemote || true
