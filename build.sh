#!/bin/bash
# 构建 7ZipGUI.app（主应用 + Finder 右键扩展 + 快速查看扩展），仅支持 Apple Silicon（arm64）
# 用法：./build.sh [--run] [--clean]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="7ZipGUI"
DIST="$ROOT/dist"
APP="$DIST/$APP_NAME.app"
BUILD="$ROOT/build"
ARCH="arm64"
RUN_AFTER=0

for arg in "$@"; do
  case "$arg" in
    --run) RUN_AFTER=1 ;;
    --clean) rm -rf "$BUILD" "$APP" ;;
    *) echo "未知参数：$arg"; exit 1 ;;
  esac
done

if [ ! -x "$ROOT/Resources/bin/7zz" ]; then
  echo "缺少 Resources/bin/7zz，请先运行 scripts/fetch-7zz.sh 下载官方 7-Zip macOS 版" >&2
  exit 1
fi
if [ ! -f "$ROOT/Resources/AppIcon.icns" ] || [ "$ROOT/Resources/AppIcon.svg" -nt "$ROOT/Resources/AppIcon.icns" ]; then
  swift "$ROOT/scripts/make-icon.swift" "$ROOT/Resources/AppIcon.icns"
fi

compile_arch() {
  local arch="$1"
  local out="$2"
  local target="$arch-apple-macos13.0"
  mkdir -p "$out"

  echo "==> 编译主应用 ($arch)"
  swiftc -swift-version 5 -O -target "$target" \
    -framework AppKit -framework UniformTypeIdentifiers -framework CoreServices \
    "$ROOT"/Sources/Shared/*.swift "$ROOT"/Sources/App/*.swift \
    -o "$out/7ZipGUI"

  echo "==> 编译 Finder 扩展 ($arch)"
  swiftc -swift-version 5 -O -target "$target" -application-extension \
    -module-name FinderExtension -framework Cocoa -framework FinderSync \
    -Xlinker -e -Xlinker _NSExtensionMain \
    "$ROOT"/Sources/Shared/ArchiveNaming.swift "$ROOT"/Sources/Shared/FinderProtocol.swift \
    "$ROOT"/Sources/FinderExtension/FinderSync.swift \
    -o "$out/FinderExtension"

  echo "==> 编译快速查看扩展 ($arch)"
  # 快速查看扩展在沙盒内运行、不能执行子进程，直接用系统 libarchive 解析压缩包
  swiftc -swift-version 5 -O -target "$target" -application-extension \
    -module-name QuickLookExtension -framework Cocoa -framework QuickLookUI -framework UniformTypeIdentifiers \
    -Xlinker -e -Xlinker _NSExtensionMain \
    "$ROOT"/Sources/Shared/Formatting.swift "$ROOT"/Sources/Shared/ArchiveModels.swift \
    "$ROOT"/Sources/Shared/SevenZipError.swift "$ROOT"/Sources/Shared/ArchiveNaming.swift "$ROOT"/Sources/Shared/Concurrency.swift \
    "$ROOT"/Sources/QuickLookExtension/LibArchiveLister.swift "$ROOT"/Sources/QuickLookExtension/PreviewViewController.swift \
    -larchive \
    -o "$out/QuickLookExtension"
}

rm -rf "$BUILD/bin"
compile_arch "$ARCH" "$BUILD/bin"

echo "==> 组装 $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/bin"
mkdir -p "$APP/Contents/PlugIns/FinderExtension.appex/Contents/MacOS"
mkdir -p "$APP/Contents/PlugIns/QuickLookExtension.appex/Contents/MacOS"

cp "$BUILD/bin/7ZipGUI" "$APP/Contents/MacOS/7ZipGUI"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp "$ROOT/Resources/License-7zip.txt" "$APP/Contents/Resources/License-7zip.txt"
cp "$ROOT/Resources/readme-7zip.txt" "$APP/Contents/Resources/readme-7zip.txt"
cp "$ROOT/Resources/bin/7zz" "$APP/Contents/Resources/bin/7zz"
printf 'APPL????' > "$APP/Contents/PkgInfo"

cp "$BUILD/bin/FinderExtension" "$APP/Contents/PlugIns/FinderExtension.appex/Contents/MacOS/FinderExtension"
cp "$ROOT/Sources/FinderExtension/Info.plist" "$APP/Contents/PlugIns/FinderExtension.appex/Contents/Info.plist"

cp "$BUILD/bin/QuickLookExtension" "$APP/Contents/PlugIns/QuickLookExtension.appex/Contents/MacOS/QuickLookExtension"
cp "$ROOT/Sources/QuickLookExtension/Info.plist" "$APP/Contents/PlugIns/QuickLookExtension.appex/Contents/Info.plist"

chmod +x "$APP/Contents/MacOS/7ZipGUI" \
         "$APP/Contents/Resources/bin/7zz" \
         "$APP/Contents/PlugIns/FinderExtension.appex/Contents/MacOS/FinderExtension" \
         "$APP/Contents/PlugIns/QuickLookExtension.appex/Contents/MacOS/QuickLookExtension"

echo "==> 签名（ad-hoc）"
codesign --force --sign - "$APP/Contents/Resources/bin/7zz"
codesign --force --sign - --entitlements "$ROOT/Sources/FinderExtension/FinderExtension.entitlements" \
  "$APP/Contents/PlugIns/FinderExtension.appex"
codesign --force --sign - --entitlements "$ROOT/Sources/QuickLookExtension/QuickLookExtension.entitlements" \
  "$APP/Contents/PlugIns/QuickLookExtension.appex"
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"

echo "==> 注册到 LaunchServices / PlugInKit"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
"$LSREGISTER" -f "$APP" >/dev/null 2>&1 || true
pluginkit -a "$APP/Contents/PlugIns/FinderExtension.appex" >/dev/null 2>&1 || true
pluginkit -a "$APP/Contents/PlugIns/QuickLookExtension.appex" >/dev/null 2>&1 || true
# 启用访达扩展（如系统策略要求，仍需在 系统设置 → 通用 → 登录项与扩展 中确认）
pluginkit -e use -i com.zl.7zipgui.FinderExtension >/dev/null 2>&1 || true

echo "构建完成：$APP"
if [ "$RUN_AFTER" = "1" ]; then
  open "$APP"
fi
