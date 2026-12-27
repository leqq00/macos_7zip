# 贡献指南

## 环境要求

- Apple Silicon（arm64）Mac，macOS 13.0 及以上
- Swift Command Line Tools（无需完整 Xcode）
- 内置 `Resources/bin/7zz`（arm64，SHA-256 已固定，见 `resources-7zz.sha256`）

## 开发流程

```bash
./build.sh            # 构建 dist/7ZipGUI.app 与 build/bin/7ZipGUI-tests（增量编译）
make test             # 运行全部自测（独立测试二进制，不编进正式 App）
make lint             # plist / entitlements 语法与 7zz 哈希校验
make snapshots        # 离屏渲染界面截图到 build/snapshots/
./scripts/install.sh  # 安装到 /Applications 并注册扩展（与构建分离）
```

- 提交前必须通过 `make lint && ./build.sh && make test`。
- 新增共享源文件时：主应用与测试二进制使用通配编译；Finder / 快速查看扩展的文件列表在 `build.sh` 中显式维护，请同步更新。
- 修改压缩格式、后缀或版本号时：以 `ArchiveNaming.archiveExtensionOrder`、`Resources/Info.plist` 为单一事实源，并运行 `--selftest` 中的一致性检查。
- 测试统一放在 `Tests/` 下，不要在 `Sources/` 中添加 `--selftest` / `--snapshot` 之类的测试入口。

## 代码约定

- 所有对话、注释、错误信息使用中文；关键逻辑注释解释“为什么”而非“是什么”。
- 并发：四个编译目标均使用 Swift 6 语言模式（`-swift-version 6`，完整严格并发检查）；UI 控制器/`Workflow`/`OperationRunner`/`SettingsStore` 主 Actor 隔离，后台工作通过 `runInBackgroundResult` 或 `runInBackground` 执行，跨队列传递的闭包/快照必须显式保证线程安全（参考 `@unchecked Sendable` + 锁的既有用法）。
- UI 操作在主线程，压缩/解压与文件删除在后台队列；不要在主线程同步写盘或批量删除文件。
- 用户可见文案使用 `L("中文原文")`（带参数用 `L("…%@…", 参数)` 并在 `Resources/en.lproj/Localizable.strings` 同步英文翻译）；新增对话框使用 NSStackView / NSGridView + Auto Layout（参考 `ExtractSheetController`、`CompressSheetController`）。
- 新增用户可见操作必须提供键盘可达路径与快捷键（`Shortcuts.swift` 集中定义），并在测试中检查无冲突。
- 不要引入新的第三方依赖；压缩引擎只使用内置 7zz 或系统 libarchive。

## 提交信息

遵循 Conventional Commits：`fix:`、`feat:`、`refactor:`、`test:`、`docs:`、`chore:`、`ci:`。
