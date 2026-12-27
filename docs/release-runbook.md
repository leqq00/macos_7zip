# 发布 Runbook

> **重要约束：当前项目没有 Developer ID 证书。** 日常发布/自用请只执行第 1 节与第 4 节（ad-hoc 构建 + `scripts/install.sh` + 本地验证），第 2 节「正式签名与公证」保留给未来取得 Developer ID 后使用；目前不要把它当作发布前置条件。CI 也只做 ad-hoc 构建与测试。

## 1. 发布前检查

```bash
make lint          # plist/entitlements 语法与内置 7zz SHA-256
./build.sh         # 主应用 + 扩展 + 测试二进制
make test          # 188+ 项自测（工程回归 + 功能）
make snapshots     # 生成 build/snapshots/*.png，人工目检界面无回归
```

- 确认 `Resources/Info.plist` 的 `CFBundleShortVersionString` 已升级，且扩展 Info.plist 版本与之一致（`EngineeringTests` 会校验）。
- 确认 `CHANGELOG.md` 已更新。
- 在 Apple Silicon Mac 上至少手工验证一次 Finder 右键（确认弹窗正常、解压自动重命名不覆盖）、Quick Look 空格预览、加密 7z/zip、设置损坏恢复、URL scheme 外部唤起确认。

## 2. 正式签名与公证

```bash
export DEVELOPER_ID_APPLICATION="Developer ID Application: Your Name (TEAMID)"
export NOTARY_PROFILE="notary-profile"   # 先执行 xcrun notarytool store-credentials
./scripts/package-release.sh
```

输出：`dist/release/7ZipGUI-<version>-arm64.zip`。

脚本行为：
1. 对 `Contents/Resources/bin/7zz`、`FinderExtension.appex`（带 entitlements）、`QuickLookExtension.appex`（带 entitlements）、主应用由内到外重新签名（Hardened Runtime + 时间戳）；
2. `codesign --verify --deep --strict --verbose=2`；
3. 设置 `NOTARY_PROFILE` 时提交公证并 staple 校验；
4. `ditto` 打包 zip。

## 3. 草稿发布与验证

- 在干净的测试用户/机器上下载 zip，解压到 `/Applications`，`xattr -dr com.apple.quarantine` 不应需要（已公证）；
- 执行 `scripts/install.sh` 安装并注册扩展，重启 Finder 后检查右键菜单；
- 验证 `spctl -a -vvv -t exec /Applications/7ZipGUI.app` 与 `codesign --verify --deep --strict`。

## 4. 回滚

- 保留上一个版本 zip；卸载当前版本：`./scripts/uninstall.sh`（`--purge` 才删除设置与密码本）；
- 本地开发版（ad-hoc）可直接 `./build.sh && ./scripts/install.sh` 覆盖。

## 5. 已知限制

- 界面文案已全部通过 `L()` 包装（zh-Hans 为源语言，en 提供完整翻译），`.lproj` 资源随主应用与两个扩展一起打包；新增文案需同步补 `Resources/en.lproj/Localizable.strings`。
- 解压/压缩对话框、设置窗口、文件类型窗口均使用 NSStackView / NSGridView + Auto Layout；`make snapshots` 渲染后请人工目检布局是否溢出。
