#!/bin/bash
# 下载官方 7-Zip 26.06 的 macOS arm64 版并附上许可文件。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${VERSION:-26.06}"
VER_NODOT="${VERSION//./}"
BASE="https://github.com/ip7z/7zip/releases/download/${VERSION}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "==> 下载 7z${VER_NODOT}-mac.tar.xz (arm64)"
curl --http1.1 -L --retry 5 --retry-all-errors -sS -o "$TMP/arm.tar.xz" "${BASE}/7z${VER_NODOT}-mac.tar.xz"

mkdir -p "$TMP/arm" "$ROOT/Resources/bin"
tar -xf "$TMP/arm.tar.xz" -C "$TMP/arm"

cp "$TMP/arm/7zz" "$ROOT/Resources/bin/7zz"
chmod +x "$ROOT/Resources/bin/7zz"
cp "$TMP/arm/License.txt" "$ROOT/Resources/License-7zip.txt"
cp "$TMP/arm/readme.txt" "$ROOT/Resources/readme-7zip.txt"

echo "==> 完成："
file "$ROOT/Resources/bin/7zz"
"$ROOT/Resources/bin/7zz" 2>&1 | head -2 || true
