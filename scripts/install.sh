#!/bin/bash
# 把已构建的 dist/7ZipGUI.app 安装到 /Applications（或 ~/Applications）并注册扩展。
# 用法：./scripts/install.sh [--user]
# 与 build.sh 分离：构建只产出产物，不修改系统注册状态。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/dist/7ZipGUI.app"
TARGET_DIR="/Applications"

for arg in "$@"; do
  case "$arg" in
    --user) TARGET_DIR="$HOME/Applications" ;;
    *) echo "未知参数：$arg" >&2; exit 1 ;;
  esac
done

if [ ! -d "$APP" ]; then
  echo "未找到 $APP，请先运行 ./build.sh" >&2
  exit 1
fi
if [ ! -w "$TARGET_DIR" ] && ! mkdir -p "$TARGET_DIR" 2>/dev/null; then
  echo "无法写入 $TARGET_DIR，请使用 --user 或检查权限" >&2
  exit 1
fi

DEST="$TARGET_DIR/7ZipGUI.app"
rm -rf "$DEST"
mkdir -p "$TARGET_DIR"
cp -R "$APP" "$DEST"
codesign --verify --deep --strict "$DEST"

LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
"$LSREGISTER" -f "$DEST" >/dev/null 2>&1 || true
pluginkit -a "$DEST/Contents/PlugIns/FinderExtension.appex" >/dev/null 2>&1 || true
pluginkit -a "$DEST/Contents/PlugIns/QuickLookExtension.appex" >/dev/null 2>&1 || true

BUNDLE_ID="$(plutil -extract CFBundleIdentifier raw "$DEST/Contents/Info.plist")"
# 如系统策略要求，仍需在 系统设置 → 通用 → 登录项与扩展 中确认访达扩展
pluginkit -e use -i "${BUNDLE_ID}.FinderExtension" >/dev/null 2>&1 || true

echo "已安装：$DEST"
echo "Bundle ID：$BUNDLE_ID"
echo "如访达右键菜单未出现：系统设置 → 通用 → 登录项与扩展 → 访达扩展 勾选，并执行 killall Finder"
