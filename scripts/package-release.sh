#!/bin/bash
# 对外分发打包：Developer ID 签名（Hardened Runtime + 时间戳）→ 公证 → staple → zip。
# 前置条件：已完成 ./build.sh，并拥有 "Developer ID Application" 证书与 notarytool 凭据。
# 用法：
#   DEVELOPER_ID_APPLICATION="Developer ID Application: Name (TEAMID)" \
#   NOTARY_PROFILE="notary-profile" \
#   ./scripts/package-release.sh [输出目录]
#   （NOTARY_PROFILE 可选；未设置时只签名并生成 zip，不执行公证）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/dist/7ZipGUI.app"
OUT_DIR="${1:-$ROOT/dist/release}"

: "${DEVELOPER_ID_APPLICATION:?请设置环境变量 DEVELOPER_ID_APPLICATION（codesign 身份名）}"

if [ ! -d "$APP" ]; then
  echo "未找到 $APP，请先运行 ./build.sh" >&2
  exit 1
fi

VERSION="$(plutil -extract CFBundleShortVersionString raw "$ROOT/Resources/Info.plist")"
ZIP="$OUT_DIR/7ZipGUI-${VERSION}-arm64.zip"
mkdir -p "$OUT_DIR"

echo "==> 使用 Developer ID 重新签名（Hardened Runtime）"
codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID_APPLICATION" \
  "$APP/Contents/Resources/bin/7zz"
codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID_APPLICATION" \
  --entitlements "$ROOT/Sources/FinderExtension/FinderExtension.entitlements" \
  "$APP/Contents/PlugIns/FinderExtension.appex"
codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID_APPLICATION" \
  --entitlements "$ROOT/Sources/QuickLookExtension/QuickLookExtension.entitlements" \
  "$APP/Contents/PlugIns/QuickLookExtension.appex"
codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID_APPLICATION" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

echo "==> 打包 $ZIP"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

if [ -n "${NOTARY_PROFILE:-}" ]; then
  echo "==> 提交公证（$NOTARY_PROFILE）"
  xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
  echo "==> Staple 公证票据"
  xcrun stapler staple "$APP"
  rm -f "$ZIP"
  ditto -c -k --keepParent "$APP" "$ZIP"
  xcrun stapler validate "$APP"
else
  echo "提示：未设置 NOTARY_PROFILE，跳过公证；对外分发前请完成 notarytool 公证与 stapler staple。"
fi

echo "完成：$ZIP"
