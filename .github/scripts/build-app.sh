#!/bin/bash
# 1つのアプリを署名なしでビルドして、<名前>.ipa にまとめる。
# 使い方: アプリのフォルダで  build-app.sh <名前> <xcodegen|-> [xcodebuild に足す設定...]
set -uo pipefail
app="$1"
mode="${2:--}"
shift; [ $# -gt 0 ] && shift
if [ "$mode" = "xcodegen" ]; then
  xcodegen generate || exit 1
fi
xcodebuild \
  -project "$app.xcodeproj" \
  -scheme "$app" \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  ${1+"$@"} \
  build 2>&1 | tee build.log | grep -E "error:|warning: unre|BUILD|\*\* " || true
if ! grep -q "BUILD SUCCEEDED" build.log; then
  echo "---- errors ($app) ----"
  grep -n -E "error:" build.log | head -80 || true
  grep -q -E "error:" build.log || tail -80 build.log
  exit 1
fi
rm -rf Payload "$app.ipa"
mkdir -p Payload
cp -R "build/Build/Products/Release-iphoneos/$app.app" Payload/
zip -qry "$app.ipa" Payload
ls -l "$app.ipa"
