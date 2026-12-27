#!/bin/bash
# 构建 7ZipGUI.app（主应用 + Finder 右键扩展 + 快速查看扩展）与测试二进制，仅支持 Apple Silicon（arm64）。
# 用法：./build.sh [--run] [--clean] [--no-tests]
# 说明：构建只产出 build/ 与 dist/ 产物，不修改 LaunchServices / PlugInKit 注册；安装请运行 scripts/install.sh。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="7ZipGUI"
DIST="$ROOT/dist"
APP="$DIST/$APP_NAME.app"
BUILD="$ROOT/build"
BIN="$BUILD/bin"
GEN="$BUILD/generated"
ARCH="arm64"
RUN_AFTER=0
BUILD_TESTS=1

# 内置 7zz 的已知良好 SHA-256（官方 7-Zip 26.06 macOS arm64 版）。
# 升级 7zz 时需同步更新 build.sh、scripts/fetch-7zz.sh 与 Resources/Info.plist 的 ZIP7EngineVersion。
EXPECTED_7ZZ_SHA256="56cf8eb2fdc6f9c0ac5d7a3cd238505814ac8ed6b88a7c64a7e3256036252c60"

for arg in "$@"; do
  case "$arg" in
    --run) RUN_AFTER=1 ;;
    --clean) rm -rf "$BUILD" "$APP" ;;
    --no-tests) BUILD_TESTS=0 ;;
    *) echo "未知参数：$arg" >&2; exit 1 ;;
  esac
done

# 校验内置 7zz 存在、架构与哈希：防止误用错误架构或被替换的二进制。
if [ ! -x "$ROOT/Resources/bin/7zz" ]; then
  echo "缺少 Resources/bin/7zz，请先运行 scripts/fetch-7zz.sh 下载官方 7-Zip macOS 版" >&2
  exit 1
fi
if ! file "$ROOT/Resources/bin/7zz" | grep -q "arm64"; then
  echo "Resources/bin/7zz 不是 arm64 二进制" >&2
  exit 1
fi
ACTUAL_7ZZ_SHA256="$(shasum -a 256 "$ROOT/Resources/bin/7zz" | awk '{print $1}')"
if [ "$ACTUAL_7ZZ_SHA256" != "$EXPECTED_7ZZ_SHA256" ]; then
  echo "Resources/bin/7zz SHA-256 校验失败（期望 $EXPECTED_7ZZ_SHA256，实际 $ACTUAL_7ZZ_SHA256）" >&2
  echo "请运行 scripts/fetch-7zz.sh 重新获取，或确认升级后同步更新校验值" >&2
  exit 1
fi

if [ ! -f "$ROOT/Resources/AppIcon.icns" ] || [ "$ROOT/Resources/AppIcon.svg" -nt "$ROOT/Resources/AppIcon.icns" ]; then
  swift "$ROOT/scripts/make-icon.swift" "$ROOT/Resources/AppIcon.icns"
fi

# 从 Info.plist 生成单一事实源的版本常量，避免关于面板/脚本/各 plist 多处硬编码漂移。
mkdir -p "$GEN" "$BIN"
APP_VERSION="$(plutil -extract CFBundleShortVersionString raw "$ROOT/Resources/Info.plist")"
ENGINE_VERSION="$(plutil -extract ZIP7EngineVersion raw "$ROOT/Resources/Info.plist")"
BUILDINFO_TMP="$GEN/BuildInfo.swift.tmp"
cat > "$BUILDINFO_TMP" <<EOF
// 由 build.sh 根据 Resources/Info.plist 自动生成，请勿手改。
enum BuildInfo {
    static let version = "$APP_VERSION"
    static let engineVersion = "$ENGINE_VERSION"
}
EOF
# 内容未变化时不覆盖文件（保持 mtime），保证增量跳过编译逻辑有效
if [ ! -f "$GEN/BuildInfo.swift" ] || ! cmp -s "$BUILDINFO_TMP" "$GEN/BuildInfo.swift"; then
  mv "$BUILDINFO_TMP" "$GEN/BuildInfo.swift"
else
  rm -f "$BUILDINFO_TMP"
fi

# 任一源文件比产物新（或产物不存在）时需要重新编译。
needs_build() {
  local out="$1"; shift
  [ -f "$out" ] || return 0
  [ "$ROOT/build.sh" -nt "$out" ] && return 0
  for p in "$@"; do
    [ -e "$p" ] || continue
    if [ -d "$p" ]; then
      if [ -n "$(find "$p" -name '*.swift' -newer "$out" -print -quit)" ]; then return 0; fi
    elif [ "$p" -nt "$out" ]; then
      return 0
    fi
  done
  return 1
}

compile_all() {
  local target="$ARCH-apple-macos13.0"

  if needs_build "$BIN/7ZipGUI" "$ROOT/Sources/Shared" "$ROOT/Sources/App" "$GEN/BuildInfo.swift"; then
    echo "==> 编译主应用 ($ARCH)"
    swiftc -swift-version 6 -O -target "$target" \
      -framework AppKit -framework UniformTypeIdentifiers -framework CoreServices \
      -larchive \
      "$GEN"/BuildInfo.swift "$ROOT"/Sources/Shared/*.swift "$ROOT"/Sources/App/*.swift \
      -o "$BIN/7ZipGUI"
  else
    echo "==> 主应用已是最新，跳过编译"
  fi

  if [ "$BUILD_TESTS" = "1" ]; then
    if needs_build "$BIN/7ZipGUI-tests" "$ROOT/Sources/Shared" "$ROOT/Sources/App" "$ROOT/Tests" "$GEN/BuildInfo.swift"; then
      echo "==> 编译测试二进制 ($ARCH)"
      # 测试二进制不编入正式 App 的 main.swift，以 Tests/main.swift 为入口并带上自测/截图工具
      local app_sources=()
      while IFS= read -r f; do app_sources+=("$f"); done < <(find "$ROOT/Sources/App" -name '*.swift' ! -name 'main.swift' | sort)
      swiftc -swift-version 6 -O -target "$target" -DSELFTEST \
        -framework AppKit -framework UniformTypeIdentifiers -framework CoreServices \
        -larchive \
        "$GEN"/BuildInfo.swift "$ROOT"/Sources/Shared/*.swift "${app_sources[@]}" "$ROOT"/Tests/*.swift \
        -o "$BIN/7ZipGUI-tests"
    else
      echo "==> 测试二进制已是最新，跳过编译"
    fi
  fi

  if needs_build "$BIN/FinderExtension" "$ROOT/Sources/Shared/ArchiveNaming.swift" "$ROOT/Sources/Shared/FinderProtocol.swift" "$ROOT/Sources/FinderExtension"; then
    echo "==> 编译 Finder 扩展 ($ARCH)"
    swiftc -swift-version 6 -O -target "$target" -application-extension \
      -module-name FinderExtension -framework Cocoa -framework FinderSync \
      -Xlinker -e -Xlinker _NSExtensionMain \
      "$ROOT"/Sources/Shared/ArchiveNaming.swift "$ROOT"/Sources/Shared/FinderProtocol.swift "$ROOT"/Sources/Shared/Localization.swift \
      "$ROOT"/Sources/FinderExtension/FinderSync.swift \
      -o "$BIN/FinderExtension"
  else
    echo "==> Finder 扩展已是最新，跳过编译"
  fi

  if needs_build "$BIN/QuickLookExtension" "$ROOT/Sources/Shared" "$ROOT/Sources/QuickLookExtension"; then
    echo "==> 编译快速查看扩展 ($ARCH)"
    # 快速查看扩展在沙盒内运行、不能执行子进程，直接用系统 libarchive 解析压缩包
    swiftc -swift-version 6 -O -target "$target" -application-extension \
      -module-name QuickLookExtension -framework Cocoa -framework QuickLookUI -framework UniformTypeIdentifiers \
      -Xlinker -e -Xlinker _NSExtensionMain \
      "$ROOT"/Sources/Shared/Formatting.swift "$ROOT"/Sources/Shared/ArchiveModels.swift \
      "$ROOT"/Sources/Shared/SevenZipError.swift "$ROOT"/Sources/Shared/ArchiveNaming.swift \
      "$ROOT"/Sources/Shared/Concurrency.swift "$ROOT"/Sources/Shared/Localization.swift "$ROOT"/Sources/Shared/FileTypeCatalog.swift "$ROOT"/Sources/Shared/LabelCellFactory.swift \
      "$ROOT"/Sources/Shared/ListParser.swift "$ROOT"/Sources/Shared/LibArchiveLister.swift "$ROOT"/Sources/QuickLookExtension/PreviewViewController.swift \
      -larchive \
      -o "$BIN/QuickLookExtension"
  else
    echo "==> 快速查看扩展已是最新，跳过编译"
  fi
}

compile_all

echo "==> 组装 $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/bin"
mkdir -p "$APP/Contents/PlugIns/FinderExtension.appex/Contents/MacOS" "$APP/Contents/PlugIns/FinderExtension.appex/Contents/Resources"
mkdir -p "$APP/Contents/PlugIns/QuickLookExtension.appex/Contents/MacOS" "$APP/Contents/PlugIns/QuickLookExtension.appex/Contents/Resources"

cp "$BIN/7ZipGUI" "$APP/Contents/MacOS/7ZipGUI"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp "$ROOT/Resources/License-7zip.txt" "$APP/Contents/Resources/License-7zip.txt"
cp "$ROOT/Resources/readme-7zip.txt" "$APP/Contents/Resources/readme-7zip.txt"
cp "$ROOT/Resources/bin/7zz" "$APP/Contents/Resources/bin/7zz"
# 本地化资源（zh-Hans 为源语言 key 即中文；en 提供英文翻译）；主应用与两个扩展各自携带一份
for lproj in "$ROOT"/Resources/*.lproj; do
  [ -d "$lproj" ] || continue
  cp -R "$lproj" "$APP/Contents/Resources/"
  cp -R "$lproj" "$APP/Contents/PlugIns/FinderExtension.appex/Contents/Resources/"
  cp -R "$lproj" "$APP/Contents/PlugIns/QuickLookExtension.appex/Contents/Resources/"
done
printf 'APPL????' > "$APP/Contents/PkgInfo"

cp "$BIN/FinderExtension" "$APP/Contents/PlugIns/FinderExtension.appex/Contents/MacOS/FinderExtension"
cp "$ROOT/Sources/FinderExtension/Info.plist" "$APP/Contents/PlugIns/FinderExtension.appex/Contents/Info.plist"

cp "$BIN/QuickLookExtension" "$APP/Contents/PlugIns/QuickLookExtension.appex/Contents/MacOS/QuickLookExtension"
cp "$ROOT/Sources/QuickLookExtension/Info.plist" "$APP/Contents/PlugIns/QuickLookExtension.appex/Contents/Info.plist"

chmod +x "$APP/Contents/MacOS/7ZipGUI" \
         "$APP/Contents/Resources/bin/7zz" \
         "$APP/Contents/PlugIns/FinderExtension.appex/Contents/MacOS/FinderExtension" \
         "$APP/Contents/PlugIns/QuickLookExtension.appex/Contents/MacOS/QuickLookExtension"

echo "==> 签名（ad-hoc；对外分发请使用 scripts/package-release.sh）"
codesign --force --sign - "$APP/Contents/Resources/bin/7zz"
codesign --force --sign - --entitlements "$ROOT/Sources/FinderExtension/FinderExtension.entitlements" \
  "$APP/Contents/PlugIns/FinderExtension.appex"
codesign --force --sign - --entitlements "$ROOT/Sources/QuickLookExtension/QuickLookExtension.entitlements" \
  "$APP/Contents/PlugIns/QuickLookExtension.appex"
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"

echo "构建完成：$APP"
echo "运行测试：make selftest"
echo "安装并注册扩展：./scripts/install.sh"
if [ "$RUN_AFTER" = "1" ]; then
  open "$APP"
fi
