# 更新日志

格式参考 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，版本号遵循语义化版本。

## [Unreleased]

### Swift 6 / 本地化 / Auto Layout 完成（最新）

- 四个编译目标（主应用、测试二进制、Finder 扩展、Quick Look 扩展）全部切换为 **Swift 6 语言模式**（`-swift-version 6`），完整严格并发检查零错误零警告：
  - `runInBackground` / `runInBackgroundResult` 改为 `@Sendable` 工作闭包 + 结果类型 `Sendable` 约束，并用 `LockedBox`/`UncheckedSendableBox` 收敛受锁保护的状态；
  - `ArchiveNaming` 锁保护的后缀表、`Formatting` 图标缓存（主 Actor）、`LabelCellFactory`/`KeyLoop`/`FocusableSupport` 等补齐隔离标注；
  - `SevenZip.run`/`list`/`streamExtractToFile` 的并发缓冲改用 `LockedBox`，消除捕获可变 var 的并发警告；`ArchiveWindowController`/`SettingsWindowController` 的通知观察者改为 selector 或 `MainActor.assumeIsolated`，适配 nonisolated deinit；
  - Quick Look `preparePreviewOfFile` 改为 `nonisolated` 入口 + `Task { @MainActor }` 更新界面。
- 本地化全覆盖：剩余所有源码用户可见中文均包装为 `L(...)`/`L("…%@…", 参数)`（含动态状态、弹窗、设置/压缩/文件类型窗口、Finder 菜单、Quick Look 预览与错误信息），补齐约 500 条英文翻译；Finder/Quick Look 扩展包内也复制 `.lproj` 资源。
- Auto Layout 全覆盖：`CompressSheetController` 使用 NSGridView + NSStackView；`SettingsWindowController` 与 `FileTypeWindowController` 使用分组 NSStackView + Auto Layout；与既有解压对话框统一。
- 测试：209 项通过（Swift 6 编译零警告；`make snapshots` 全部界面可渲染）。

### 并发硬化与收口（本轮）

- 启用 `-strict-concurrency=targeted`：UI 控制器、`Workflow`、`OperationRunner`、`SettingsStore` 标注 `@MainActor`；`SevenZip`/模型/进度类型显式 `Sendable` 或 `@unchecked Sendable` + 锁说明。
- `Workflow` 密码流程改为 async/await（`promptValidPassword` / `findPasswordOrPrompt` / `openArchiveResult`），`Workflow.Dependencies` 可注入引擎与密码交互；`ActionRouter.Dependencies` 可注入确认与动作分发。
- `OperationRunner` 改为 MainActor 状态机 + 可取消令牌：取消当前操作同时丢弃排队任务。
- `SevenZip.list` 流式解析（`ListParser`）：行上限 1MB、条目上限 300,000、`onProgress` 报告条目数；窗口打开时显示已读条目数；Quick Look libarchive 路径同样限制条目数。
- 统一术语为“解压”（菜单/工具栏/解压对话框/快捷键帮助/文档）。
- 本地化：新增 `L()` 与 `zh-Hans`/`en` `Localizable.strings`，覆盖主菜单、工具栏、过滤器、解压对话框、格式目录、错误信息及部分设置/文件类型界面；Info.plist 声明 zh-Hans/en。
- 布局：解压对话框迁移 NSStackView + Auto Layout（`SheetBuilder.addAutoLayoutActionButtons`）。
- 新增 `docs/adr/0001~0003`、`docs/release-runbook.md`、`docs/upgrade-7zz.md`。
- 测试增至 209 项（新增 ActionRouter/Workflow 注入分支、ListParser 上限/分块、流式进度、OperationRunner 排队取消等）。

### 工程化

- 初始化 Git 仓库并新增 GitHub Actions CI（lint、构建、自测、截图冒烟）。
- 自测与离屏截图工具从正式 App 拆出到独立测试二进制 `build/bin/7ZipGUI-tests`（`Tests/`）。
- 构建脚本新增 7zz 架构/哈希校验、版本常量生成、增量跳过已是最新的目标；构建不再自动修改系统注册。
- 新增 `scripts/install.sh`、`scripts/uninstall.sh`、`scripts/package-release.sh`（Developer ID + 公证）。
- 新增 `make lint`、`make test`、`make snapshots`、`install` 等目标。

### 安全与数据一致性

- URL scheme 回调：校验绝对路径与存在性，所有写操作二次确认，快捷解压改为自动重命名不覆盖，设置密码弹窗不再预填旧密码。
- 正式构建只信任内置 `7zz`；`ZIP7_7ZZ_PATH` 仅在测试/调试构建生效。
- `fetch-7zz.sh` 增加 HTTPS/`--fail` 与 SHA-256 校验，版本号从 `Info.plist` 读取。
- 修复压缩失败清理误删同前缀无关文件（只清理目标与数字分卷）。
- 设置文件损坏时先备份为 `settings.corrupt-*.json` 并提示，而不是静默重置；写盘失败会提示用户。
- 设置写盘改为防抖异步并支持退出前 `flush`；新增 `schemaVersion`。
- 仅成功操作才发 `.archivesDidChange`，通知携带压缩包 URL 与来源窗口，消除重复刷新与无关窗口刷新。

### 架构与性能

- 拆分 `SevenZip.swift` 为进程核心 / 列表与 wrapped tar 缓存 / 压缩解压操作 / 进度解析；拆分 `Dialogs.swift`、控制器扩展与文件类型关联管理器。
- tar 包裹列表优先使用进程内 libarchive（不再为列表解压整个 tar）；wrapped tar 临时缓存增加最近使用淘汰。
- 统一格式目录事实源（`ArchiveNaming.archiveExtensionOrder` + `FileTypeCatalog` + `Formatting`），新增 plist/类型一致性检查。
- 预览增加防抖并终止上一次预览进程；图标按扩展名缓存且不再修改共享 `NSImage` 尺寸；节点种类文本缓存。
- 文件类型窗口预计算 UTI/当前默认应用显示名；应用关联时显示进度；设置窗口与外部设置变更同步。
- 删除原文件/原压缩包移至后台队列；进度汇报统一节流。
- 文本单元格工厂统一 4 处重复实现；可聚焦控件焦点样式收敛到公共辅助。

### 文档与流程

- 新增 `CONTRIBUTING.md`、`CHANGELOG.md`、`LICENSE`、issue/PR 模板。
- README 更新测试/安装/发布说明与密码命令行可见性等已知限制。
