#!/bin/bash
# 卸载已安装的 7ZipGUI.app 并清理扩展注册。
# 用法：./scripts/uninstall.sh [--user] [--purge]
#   --user   同时处理 ~/Applications 下的安装
#   --purge  同时删除 ~/Library/Application Support/7ZipGUI（包含设置与密码本，不可恢复）
set -euo pipefail

DIRS=("/Applications")
PURGE=0
for arg in "$@"; do
  case "$arg" in
    --user) DIRS+=("$HOME/Applications") ;;
    --purge) PURGE=1 ;;
    *) echo "未知参数：$arg" >&2; exit 1 ;;
  esac
done

LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

for dir in "${DIRS[@]}"; do
  DEST="$dir/7ZipGUI.app"
  [ -d "$DEST" ] || continue
  BUNDLE_ID="$(plutil -extract CFBundleIdentifier raw "$DEST/Contents/Info.plist" 2>/dev/null || true)"
  pluginkit -r "$DEST/Contents/PlugIns/FinderExtension.appex" >/dev/null 2>&1 || true
  pluginkit -r "$DEST/Contents/PlugIns/QuickLookExtension.appex" >/dev/null 2>&1 || true
  "$LSREGISTER" -u "$DEST" >/dev/null 2>&1 || true
  rm -rf "$DEST"
  echo "已移除：$DEST${BUNDLE_ID:+（$BUNDLE_ID）}"
done

if [ "$PURGE" = "1" ]; then
  SETTINGS_DIR="$HOME/Library/Application Support/7ZipGUI"
  if [ -d "$SETTINGS_DIR" ]; then
    rm -rf "$SETTINGS_DIR"
    echo "已删除设置目录：$SETTINGS_DIR"
  fi
fi
echo "卸载完成。"
