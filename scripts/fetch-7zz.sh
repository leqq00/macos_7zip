#!/bin/bash
# 下载官方 7-Zip macOS arm64 版并附上许可文件。
# 版本号从 Resources/Info.plist 的 ZIP7EngineVersion 读取（唯一事实源），下载后校验 7zz 的 SHA-256。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${VERSION:-$(plutil -extract ZIP7EngineVersion raw "$ROOT/Resources/Info.plist")}"
VER_NODOT="${VERSION//./}"
BASE="https://github.com/ip7z/7zip/releases/download/${VERSION}"
# 与 build.sh 一致的已知良好 7zz SHA-256；升级版本时通过环境变量覆盖并在验收后更新常量。
EXPECTED_7ZZ_SHA256="${EXPECTED_7ZZ_SHA256:-56cf8eb2fdc6f9c0ac5d7a3cd238505814ac8ed6b88a7c64a7e3256036252c60}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "==> 下载 7z${VER_NODOT}-mac.tar.xz (arm64，版本 $VERSION)"
# --fail：HTTP 错误时立即失败，避免把 404 页面当作压缩包；--proto '=https' 限制只走 HTTPS。
curl --fail --proto '=https' --http1.1 -L --retry 5 --retry-all-errors -sS -o "$TMP/arm.tar.xz" "${BASE}/7z${VER_NODOT}-mac.tar.xz"

mkdir -p "$TMP/arm" "$ROOT/Resources/bin"
tar -xf "$TMP/arm.tar.xz" -C "$TMP/arm"

if ! file "$TMP/arm/7zz" | grep -q "arm64"; then
  echo "下载的 7zz 不是 arm64 二进制：$(file "$TMP/arm/7zz")" >&2
  exit 1
fi
ACTUAL_SHA256="$(shasum -a 256 "$TMP/arm/7zz" | awk '{print $1}')"
if [ "$ACTUAL_SHA256" != "$EXPECTED_7ZZ_SHA256" ]; then
  echo "7zz SHA-256 校验失败（期望 $EXPECTED_7ZZ_SHA256，实际 $ACTUAL_SHA256）" >&2
  echo "如确认要升级 7-Zip 版本，请重新设置 EXPECTED_7ZZ_SHA256，并同步 build.sh 与 resources-7zz.sha256" >&2
  exit 1
fi

cp "$TMP/arm/7zz" "$ROOT/Resources/bin/7zz"
chmod +x "$ROOT/Resources/bin/7zz"
cp "$TMP/arm/License.txt" "$ROOT/Resources/License-7zip.txt"
cp "$TMP/arm/readme.txt" "$ROOT/Resources/readme-7zip.txt"

echo "==> 完成："
file "$ROOT/Resources/bin/7zz"
"$ROOT/Resources/bin/7zz" 2>&1 | head -2 || true
