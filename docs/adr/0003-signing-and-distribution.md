# ADR 0003：签名、构建与分发流程

- 状态：已接受
- 日期：2026-12-27

## 背景

项目包含主应用（非沙盒）+ Finder Sync 扩展（沙盒）+ Quick Look 扩展（沙盒）以及内嵌 `7zz` 可执行文件。
本地开发使用 Command Line Tools 直接构建；对外分发需要 Developer ID 签名与公证。早期 `build.sh` 使用 ad-hoc 签名并直接修改 LaunchServices / PlugInKit 注册状态，构建与安装耦合。

## 约束（当前已知）

- **本项目当前没有 Developer ID 证书**（也没有可用的公证凭据），因此 `scripts/package-release.sh` 目前仅作为未来有证书时的预留流程，不得假设已经具备对外分发/公证能力；
- 本机与 CI 的实际构建路径始终是 **ad-hoc 签名**：`./build.sh` → `./scripts/install.sh`；不执行 `notarytool` / `stapler`；
- Keychain 迁移同样依赖正式签名，当前不实施（见 ADR 0002）。

## 决策

1. **构建只产出产物**：`build.sh` 负责编译、组装、ad-hoc 签名、校验 7zz 架构与 SHA-256、生成 `BuildInfo.swift`，不调用 `lsregister` / `pluginkit`。
2. **安装独立脚本**：`scripts/install.sh` 复制到 `/Applications`（或 `--user` 的 `~/Applications`）并注册扩展；`scripts/uninstall.sh [--purge]` 反向清理。
3. **对外分发脚本**：`scripts/package-release.sh` 使用 `DEVELOPER_ID_APPLICATION` 对 `7zz`、两个扩展（各自 entitlements）与主应用由内到外重新签名（Hardened Runtime + `--timestamp`），`codesign --verify --deep --strict`；设置 `NOTARY_PROFILE` 时执行 `notarytool submit --wait` + `stapler staple` 并重新生成 zip。
4. **内置引擎固定**：`Resources/bin/7zz` 的 SHA-256 固定在 `resources-7zz.sha256`、`build.sh`、`scripts/fetch-7zz.sh` 三处；版本号唯一事实源为 `Resources/Info.plist` 的 `CFBundleShortVersionString` 与 `ZIP7EngineVersion`。
5. **CI**：GitHub Actions 运行 `make lint`、`./build.sh`、`make test`、`make snapshots`。
6. **测试二进制隔离**：`Tests/` 编译为 `build/bin/7ZipGUI-tests`，不编入正式 App；`ZIP7_7ZZ_PATH` 覆盖只在测试/调试构建生效。

## 后果

- 本地构建有增量跳过逻辑，快速且不在构建阶段修改系统状态。
- 对外分发仍需真实证书/公证凭据，流程见 `docs/release-runbook.md`。
- App Store 上架不在当前决策范围内（需主应用沙盒化并重新设计 7zz 执行方式）。

## 相关文件

- `build.sh`、`Makefile`
- `scripts/install.sh`、`scripts/uninstall.sh`、`scripts/package-release.sh`
- `.github/workflows/ci.yml`
