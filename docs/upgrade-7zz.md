# 升级内置 7-Zip（7zz）清单

内置 `7zz` 的版本、哈希与文案分散在以下位置；升级时必须逐项同步，避免校验失败或版本漂移。

## 单一事实源

| 位置 | 内容 | 说明 |
|---|---|---|
| `Resources/Info.plist` → `ZIP7EngineVersion` | 当前版本号（如 `26.06`） | 唯一版本来源；`fetch-7zz.sh`、`build.sh`、`BuildInfo` 都从这里读取/生成 |
| `Resources/bin/7zz` | arm64 可执行文件 | 实际内置引擎（`scripts/fetch-7zz.sh` 下载并校验后覆盖） |
| `resources-7zz.sha256` | `7zz` SHA-256 校验文件 | `make lint` 使用 |
| `build.sh` → `EXPECTED_7ZZ_SHA256` | 已知良好哈希 | 构建前拒绝错误架构/被替换的二进制 |
| `scripts/fetch-7zz.sh` → `EXPECTED_7ZZ_SHA256` | 下载校验哈希 | 与 `build.sh` 保持一致；HTTP 失败/哈希不符立即退出 |
| `Resources/License-7zip.txt`、`Resources/readme-7zip.txt` | 官方许可与说明 | 由 `fetch-7zz.sh` 一并更新 |

> 提示：`README.md` / `CHANGELOG.md` 中的版本描述是文案，不参与校验，但发布前应同步更新。

## 升级步骤

1. 修改 `Resources/Info.plist` 的 `ZIP7EngineVersion` 为目标版本（例如 `26.08`）。
2. 下载并确认官方 macOS arm64 包：
   ```bash
   VERSION=$(plutil -extract ZIP7EngineVersion raw Resources/Info.plist)
   curl --fail --proto '=https' -L -o /tmp/7zz-mac.tar.xz \
     "https://github.com/ip7z/7zip/releases/download/${VERSION}/7z${VERSION//./}-mac.tar.xz"
   tar -xf /tmp/7zz-mac.tar.xz -C /tmp/7zz-new && shasum -a 256 /tmp/7zz-new/7zz
   ```
3. 更新哈希三处（保持一致）：
   - `resources-7zz.sha256`
   - `build.sh` 的 `EXPECTED_7ZZ_SHA256`
   - `scripts/fetch-7zz.sh` 的默认 `EXPECTED_7ZZ_SHA256`
4. 运行 `./scripts/fetch-7zz.sh` 下载并覆盖 `Resources/bin/7zz`、许可与 readme（脚本会二次校验哈希）。
5. 验证：
   ```bash
   make lint
   ./build.sh
   make test
   make snapshots
   ```
   - 若 7zz 输出格式/退出码/提示文案变化，检查 `Sources/Shared/SevenZip.swift` 的错误映射、`ListParser.swift` 的 `-slt` 解析、`SevenZipList.swift` 的流式列表。
   - 确认 `Tests/SelfTest.swift` 的加密、分卷、tar 包裹用例全部通过。
6. 更新 `CHANGELOG.md`，在提交信息中写明从哪个版本升级到哪个版本及哈希变化。
7. 如涉及对外发布，按 `docs/release-runbook.md` 重新签名/公证。

## 常见问题

- **SHA-256 校验失败**：确认下载的是 `7z<VER>-mac.tar.xz`（arm64）而非源码包或 x64 包；`file Resources/bin/7zz` 应显示 `arm64`。
- **`make test` 报密码/取消映射失败**：新版本 7zz 的提示文本可能变化，更新 `Sources/Shared/SevenZipError.swift` 的 `sevenZipOutputIndicatesPasswordIssue` 并补测试；优先检查退出码映射是否仍然成立。
- **不要跳过校验**：`build.sh` 与 `fetch-7zz.sh` 都会拒绝哈希不符的二进制。
