# 7-Zip GUI for macOS

基于**官方 7-Zip 26.06 命令行引擎（7zz）**的 macOS 图形界面，使用 Swift + AppKit 原生编写，交互与布局参考本机 FastZip 的设计。

> 官方 7-Zip 在 macOS 上只提供控制台版 `7zz`（`7z2606-mac.tar.xz`），没有 GUI。本项目把官方 `7zz`（arm64）内嵌进 App，提供主窗口归档浏览器、Finder 右键扩展与快速查看（空格预览）扩展。仅支持 Apple Silicon（arm64）Mac。

![主界面](docs/screenshot-main.png)

## 功能

### 主窗口（归档浏览器）

- **标题栏 + 工具栏**：居中显示压缩包名；五个大图标按钮 **添加 / 提取 / 全部解压 / 删除 / 清理**（清理 = 删除 `__MACOSX`、`.DS_Store`、`._*` 等系统隐藏条目）
- **文件列表**：`名称 / 大小 / 修改日期 / 种类` 四列，可点击表头排序，文件夹以树形展开，支持多选与右键菜单（提取、预览、删除、重命名、在访达中显示）；键盘方向键移动选择、←/→ 折叠展开、空格/⌘Y 预览、↩ 展开目录或预览、Delete 删除、⌘A 全选
- **过滤器**：全部 / 文件夹 / 图片 / 文档 / 音视频 / 压缩包 / 其他（快捷键 ⌃⌘1 … ⌃⌘7）
- **视图切换**：列表视图 / 网格视图（⌘1 / ⌘2）；网格视图支持方向键移动、Home / End、Page Up / Page Down
- **预览面板**：选中文件即时预览——图片（PNG/JPEG/GIF/BMP/WebP/TIFF/HEIC/ICO/SVG）、文本/源码/JSON/Markdown 等，其余显示文件信息；可点击眼睛按钮或拖动分隔条调整（显示/隐藏 ⌥⌘P）
- **状态栏**：`压缩包大小: 1.2 MB，共 7 个文件，3 个文件夹，包括 2 个系统隐藏文件 | 已选择 1 个文件`
- **拖放**：拖入压缩包直接打开；拖入普通文件/文件夹弹出压缩对话框
- **空状态欢迎页**：打开压缩包 / 压缩文件或文件夹 / 最近打开列表

### 解压

- 提取所选 / 全部解压：目标可选 **当前文件夹 / 单独文件夹（以压缩包名命名）/ 自选文件夹**
- 覆盖策略：覆盖 / 跳过 / 自动重命名已存在文件
- 可勾选「解压完成后删除原压缩包」「解压完成后打开文件夹」
- 进度浮窗：`正在解压「…」` + 进度条 + 已处理/总量 + 预计剩余时间 + 取消按钮
- 加密压缩包：先自动尝试密码本，再弹窗输入密码（可勾选记住）；密码错误会提示重试
- `.tar.gz` / `.tar.bz2` / `.tar.xz` / `.tar.zst`（含 `.tgz` / `.tbz` / `.tbz2` / `.txz` / `.tzst`）透明展开内部 tar，直接浏览与解压真实文件；单文件流式压缩（`.xz` / `.bz2` / `.zst`）按外层文件名派生条目名

### 压缩

- 格式：**7z / zip / tar / tar.gz / tar.bz2 / tar.xz**
- 压缩等级：仅存储(0) / 最快(1) / 快速(3) / 标准(5) / 最大(7) / 极限(9) / 自定义（0–9 滑块）
- CPU 线程数（0 = 自动全部核心）、固实压缩（7z）、分卷大小（1 MB / 10 MB / 100 MB / 650 MB / 700 MB / 自定义，如 `100m`、`1g`）
- 加密：7z 支持「加密文件名」（`-mhe=on`）；zip 使用 AES-256；密码二次确认
- 排除忽略文件（`__MACOSX`、`.DS_Store`、`._*`、`Thumbs.db` 等）：**规则可自定义**（设置窗口或压缩对话框「自定义…」，每行一个模式，支持 `*` / `?` 通配符），对所有压缩格式（含 tar.gz / tar.bz2 / tar.xz）生效，并通过 7zz `-xr!` **递归排除任意层级目录**中的匹配文件/文件夹
- 可勾选「压缩完成后删除原文件」「压缩完成后打开文件夹」；包名可自动追加日期；单文件默认名为 `原名去扩展名.格式`（与 Finder 快速压缩一致），压缩包位于源文件夹内时不允许同时删除原文件（防止误删新压缩包）
- 向已有 7z / zip / tar 压缩包**添加文件**（自动识别格式，加密包自动带密码）
- 进度浮窗：`正在压缩「Xcode」成「Xcode.zip」` + 进度条 + 已处理/总量 + 预计剩余时间 + 取消；压缩/解压任务串行排队执行
- 压缩对话框不会预填上次的密码；密码本与当前加密密码不随 `lastCompressionOptions` 落盘

### Finder 右键扩展

访达右键菜单提供与 FastZip 对应的操作（选中压缩包时显示解压项，任何选中项都显示压缩项）：

- 解压到单独文件夹 / 解压到当前文件夹（± 删除原压缩包）
- 秒速打包为“归档.7z” / “归档.zip”、秒速打包到单独的 7Z / zip（最快等级）
- 压缩为“归档.7z” / “归档.zip”、压缩到单独的 7Z / zip（标准等级）
- 加密压缩为“归档.7z” / “归档.zip”、加密压缩到单独的 7Z / zip（使用已设置的加密密码）
- 自定义压缩…、设置加密密码…、用 7-Zip GUI 打开

菜单点击通过 `sevenzip://action/<动作>?paths=<base64url>` 回调主应用执行，并弹出进度浮窗。为防止网页或其它进程伪造 URL 触发破坏性操作，涉及「解压并删除原压缩包」的动作会先弹出确认。

### 快速查看（空格预览）

在访达选中压缩包按空格，显示压缩包内文件列表（名称 / 大小 / 修改日期 / 种类）与汇总信息；加密压缩包会提示需在主应用中输入密码。

### 其他

- **文件类型关联配置**：「设置 → 文件类型关联…」打开管理窗口，内置 27 种压缩包类型（7z / zip / rar / tar / gz / tgz / bz2 / tbz / tbz2 / xz / txz / zst / tzst / lzma / cab / iso / wim / arj / lzh / chm / cpio / rpm / deb / xar / z / jar / apk），勾选状态以系统当前默认打开方式为准，支持全选 / 全不选 / 全选内置；可添加任意**自定义后缀**（如 `cbz`、`001`，单一后缀、无需点号；若为系统已注册的非压缩包类型如 `png`、`txt`、`app` 会先提示确认），实时显示每种类型当前的系统默认打开应用；点击「应用关联」批量生效，应用过程中控件禁用，有未应用修改时关闭会提示。取消勾选会尝试恢复为关联前的默认应用（无法自动恢复时保留勾选并提示在访达「显示简介 → 打开方式」中手动更改）。已添加的自定义后缀可随时删除（即使系统默认仍为本应用，删除只移除本应用的类型配置，系统默认需手动更改）。自定义后缀在主应用中同样被识别为压缩包（拖放、最近打开、压缩包过滤器等）
- **一键默认**：「设置 → 设为默认解压工具」会把全部 27 种内置压缩格式设为 7-Zip GUI 默认打开方式，并同步文件类型关联配置
- **设置窗口**：通用选项、压缩排除规则（可编辑 / 恢复默认，自动保存）、文件类型关联管理、解压/压缩密码本（增删管理，列表以掩码显示）、当前加密密码
- **密码本**：打开加密压缩包自动尝试、输入正确密码后自动保存（最多 50 条）
- 完整中文菜单栏与快捷键：所有操作都有菜单快捷键或窗口内快捷键；对话框、设置窗口与文件类型关联窗口支持 Tab / ⇧Tab 遍历全部控件（不依赖系统「全键盘控制」设置），并内置「帮助 → 快捷键速查…」（⌘/）

## 快速开始

### 环境要求

- Apple Silicon（arm64）Mac，macOS 13.0 及以上（开发环境：macOS 27.3 / Swift 6.4 Command Line Tools）；不支持 Intel Mac
- 不需要完整 Xcode，不需要 Node / 前端工具链
- `Resources/bin/7zz`（已随仓库附带官方 7-Zip 26.06 arm64 版）；如需重新获取：`./scripts/fetch-7zz.sh`

### 构建

```bash
./build.sh              # 构建 arm64 版 → dist/7ZipGUI.app
./build.sh --run        # 构建并启动
```

构建产物：`dist/7ZipGUI.app`（包含 `FinderExtension.appex`、`QuickLookExtension.appex`、`Resources/bin/7zz` 与 7-Zip 许可文件），ad-hoc 签名并自动注册到 LaunchServices / PlugInKit。

### 安装与启用扩展

```bash
cp -R dist/7ZipGUI.app /Applications/
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/7ZipGUI.app
pluginkit -a /Applications/7ZipGUI.app/Contents/PlugIns/FinderExtension.appex
pluginkit -a /Applications/7ZipGUI.app/Contents/PlugIns/QuickLookExtension.appex
pluginkit -e use -i com.zl.7zipgui.FinderExtension
```

- **Finder 右键扩展**：若右键菜单未出现，打开 **系统设置 → 通用 → 登录项与扩展 → 访达扩展**（或「文件提供程序」/「扩展」区域），勾选 **7-Zip GUI 访达扩展**，然后重启访达（`killall Finder`）。也可用 `pluginkit -e use -i com.zl.7zipgui.FinderExtension` 启用。
- **快速查看**：应用注册后自动生效；若未生效可执行 `qlmanage -r` 或重新注册应用。
- **重新构建后**：扩展 UUID 会变化，需要重新执行 `pluginkit -e use -i com.zl.7zipgui.FinderExtension` 并重启访达（`build.sh` 已自动尝试启用）。

### 自测

```bash
./build/bin/7ZipGUI --selftest
```

覆盖：zip/7z/tar.gz/tar.bz2/tar.xz 压缩与解压、单文件 `.xz` 列表名称派生、目录树与系统隐藏文件统计、单个条目提取、删除/清理/重命名、加密 7z（加密文件名）与加密 zip（AES-256）的列表/校验/解压/预览、加密 7z 带密码删除/重命名、以 `-` 开头的条目/源文件名防 7zz 开关解析、压缩目标与源路径冲突检查、进度解析（含文件名百分号）、排除忽略文件、自定义排除规则与多级目录递归排除（含 tar.gz）、旧版设置 JSON 兼容与旧版明文密码清理、分卷压缩、合成父目录解析，以及共享命名规则、预览类型判定、清理根路径、展示树过滤/排序、混合加密包按所选条目判断密码、Finder 回调协议编解码、文件类型目录/后缀规范化/非归档类型提醒/自定义后缀识别/关联配置 JSON 兼容，还有快捷键表与菜单快捷键唯一性/一致性、过滤器与排序子菜单、快捷键速查面板、可聚焦控件、Tab 焦点循环（跳过禁用/隐藏控件）、空格触发按钮、表格键盘回调、编辑器 Tab 离开、对话框/设置/文件类型窗口初始焦点与菜单验证等纯逻辑与 AppKit 控件行为，共 160 项检查。

界面离屏渲染（无需屏幕录制权限，用于目检 UI）：

```bash
./dist/7ZipGUI.app/Contents/MacOS/7ZipGUI --snapshot path/to/archive.zip out.png [文件名关键字]
./dist/7ZipGUI.app/Contents/MacOS/7ZipGUI --snapshot - welcome.png
./dist/7ZipGUI.app/Contents/MacOS/7ZipGUI --snapshot --compress-dialog compress.png
./dist/7ZipGUI.app/Contents/MacOS/7ZipGUI --snapshot --extract-dialog extract.png
./dist/7ZipGUI.app/Contents/MacOS/7ZipGUI --snapshot --settings settings.png
./dist/7ZipGUI.app/Contents/MacOS/7ZipGUI --snapshot --file-types file-types.png
./dist/7ZipGUI.app/Contents/MacOS/7ZipGUI --snapshot --shortcuts shortcuts.png
```

## 使用说明

### 主窗口按钮

| 按钮 | 作用 |
|---|---|
| 添加 | 选择文件/文件夹追加到当前压缩包（7z / zip / tar） |
| 提取 | 将列表中选中的条目解压到指定位置 |
| 全部解压 | 解压整个压缩包 |
| 删除 | 从压缩包中删除所选条目（不可恢复，需确认） |
| 清理 | 一键删除 `__MACOSX`、`.DS_Store`、`._*` 等系统隐藏条目 |

### 键盘快捷键

所有操作都可以通过键盘完成；菜单栏「帮助 → 快捷键速查…」（⌘/）会显示同一份快捷键表（支持方向键 / Page Up / Page Down 滚动）。

![快捷键速查](docs/screenshot-shortcuts.png)

**通用与文件**

| 快捷键 | 功能 |
|---|---|
| ⌘O | 打开压缩包… |
| ⌘N | 压缩文件或文件夹… |
| ⌥⌘1 … ⌥⌘9 | 打开最近第 1–9 个压缩包（「文件 → 打开最近」） |
| ⌥⌘⌫ | 清除最近打开菜单 |
| ⌘, | 设置… |
| ⌘W | 关闭窗口 |
| ⌘/ | 快捷键速查… |
| ⌘Q | 退出 |

**浏览与显示**

| 快捷键 | 功能 |
|---|---|
| ⌘1 / ⌘2 | 列表视图 / 网格视图 |
| ⌥⌘P | 显示 / 隐藏预览面板 |
| ⌘Y 或 空格 | 预览所选文件（空格在列表/网格中生效） |
| ⌘R | 刷新 |
| ⌃⌘N / ⌃⌘S / ⌃⌘D / ⌃⌘K | 按名称 / 大小 / 修改日期 / 种类排序（同列再次触发切换方向） |
| ⌥⌘D | 切换升序 / 降序 |
| ⌃⌘1 … ⌃⌘7 | 过滤器：全部 / 文件夹 / 图片 / 文档 / 音视频 / 压缩包 / 其他 |

**操作**

| 快捷键 | 功能 |
|---|---|
| ⌘E | 提取所选… |
| ⇧⌘E | 全部解压… |
| ⇧⌘A | 添加文件… |
| Delete / ⌘⌫ | 删除所选条目（列表/网格中按 Delete；菜单显示 ⌘⌫） |
| ⇧⌘K | 清理系统隐藏文件 |
| ⌥⌘R | 重命名… |
| ⇧⌘R | 在访达中显示压缩包 |
| ⌘. 或 Esc | 取消当前压缩 / 解压操作（Esc 在主窗口为焦点窗口时生效） |

**主窗口导航**

- 列表 / 网格：方向键移动选择，Home / End 首项 / 末项，Page Up / Page Down 翻页
- 列表视图：← / → 折叠 / 展开目录；↩ 展开 / 折叠目录或预览文件
- 网格视图：空格 / ↩ 预览所选文件
- ⌘A 全选（列表 / 网格中全选条目；预览文本中全选文本）

**对话框与表单**

- 解压 / 压缩 / 排除规则 / 密码 / 确认对话框：Tab / ⇧Tab 在控件间切换，空格按下按钮或切换勾选，方向键调整弹出菜单 / 单选组 / 滑块 / 步进器；↩ 执行主操作，Esc 取消
- 压缩 / 解压对话框初始焦点分别在「压缩包名称」与解压目标选项，可直接输入或按 Tab 遍历全部控件
- 密码弹窗：Tab 在密码框与「记住密码」之间切换，空格勾选；回车确定，Esc 取消

**设置窗口**

- Tab / ⇧Tab 遍历全部控件；空格切换复选框；文本框内回车保存
- ⌘D 设为默认解压工具；⇧⌘F 文件类型关联…；Esc 或 ⌘W 完成并关闭
- 密码本：输入框回车添加；表格中 ↑↓ 选择、⌫ 或 ⌘⌫ 删除选中密码
- 排除规则编辑器：Tab / ⇧Tab 离开文本框（移到「恢复默认」按钮）

**文件类型关联窗口**

- ↑↓ 选择行，空格 / ↩ 切换当前行勾选
- ⌥⌘A 全选、⌥⌘N 全不选、⌥⌘B 全选内置
- ⌘⌫ 删除选中自定义后缀；⌘↩ 应用关联；Esc 完成

> 即使未开启系统「全键盘控制」，对话框 / 设置 / 文件类型窗口中的按钮、复选框、弹出菜单、滑块、步进器也可被 Tab 聚焦（应用内自定义可聚焦控件 + 统一焦点环），不依赖系统设置。
>
> 访达中的「空格预览压缩包」由快速查看扩展提供，不在应用内快捷键范围内。

## 目录结构

```
macos_7zip/
├── Sources/
│   ├── Shared/                    # 主应用、Finder 与快速查看扩展共用
│   │   ├── SevenZip.swift         # 7zz 进程封装：list/extract/add/delete/rename/test/extractData、进度解析
│   │   ├── SevenZipError.swift    # 共享错误类型（快速查看扩展无需编入 7zz 封装）
│   │   ├── ArchiveModels.swift    # ArchiveNode / ArchiveInfo / 压缩选项 / 排除规则 / 目录树统计
│   │   ├── ArchiveNaming.swift    # 归档后缀表、基名/唯一文件名、路径规范化、自定义后缀扩展点
│   │   ├── FileTypeCatalog.swift  # 文件类型关联目录：内置类型表、后缀规范化、UTI 映射
│   │   ├── FinderProtocol.swift   # Finder 扩展 ↔ 主应用回调动作名与路径编解码
│   │   ├── Concurrency.swift      # runInBackground：后台执行 → 主线程回调
│   │   └── Formatting.swift       # 大小/日期/种类格式化、预览类型、忽略文件判定
│   ├── App/                       # 主应用（AppKit）
│   │   ├── main.swift             # 入口（GUI / --selftest / --snapshot）
│   │   ├── AppDelegate.swift      # 生命周期、菜单栏与快捷键、打开最近、URL scheme
│   │   ├── Shortcuts.swift        # 快捷键表、快捷键速查面板与可键盘滚动的帮助视图
│   │   ├── ArchiveWindowController.swift  # 主窗口：工具栏、列表/网格、预览、状态栏、右键菜单、键盘导航
│   │   ├── ArchiveTreeBuilder.swift       # 展示树过滤/排序/网格条目、DisplayNode、ArchiveFilter（纯逻辑）
│   │   ├── ToolbarView.swift      # 大图标工具栏与圆形图标绘制
│   │   ├── PreviewPaneView.swift  # 预览面板（图片/文本/信息/占位）
│   │   ├── SupportViews.swift     # 拖放根视图、网格单元格、欢迎页、分隔条、可聚焦控件、Tab 焦点循环、键盘表格/文本视图
│   │   ├── Dialogs.swift          # 解压/压缩对话框、排除规则编辑器、密码/文本输入、确认框
│   │   ├── ProgressPanel.swift    # 浮动进度面板
│   │   ├── Operations.swift       # OperationRunner + Workflow（密码解析、压缩/解压流程）
│   │   ├── ActionRouter.swift     # Finder 扩展 URL 动作分发
│   │   ├── SettingsWindowController.swift # 设置窗口 + 密码本
│   │   ├── FileTypeWindowController.swift # 文件类型关联管理窗口 + LaunchServices 关联/解除
│   │   ├── AppSettings.swift      # 设置与密码本持久化
│   │   ├── WindowManager.swift    # 窗口管理
│   │   └── SelfTest.swift         # 自测 + 离屏截图工具
│   ├── FinderExtension/           # Finder Sync 扩展（右键菜单）
│   └── QuickLookExtension/        # Quick Look 预览扩展（空格预览）
│       ├── PreviewViewController.swift  # 预览界面（文件列表 / 加密提示）
│       └── LibArchiveLister.swift       # 基于系统 libarchive 的进程内列表解析
├── Resources/
│   ├── Info.plist                 # 主应用 Info.plist（文件关联、URL scheme、UTI 导入）
│   ├── AppIcon.icns               # 应用图标（由 scripts/make-icon.swift 基于 AppIcon.svg 生成）
│   ├── AppIcon.svg                # 应用图标矢量源文件（彩色压缩包图案）
│   ├── bin/7zz                    # 官方 7-Zip 26.06（arm64）
│   ├── License-7zip.txt           # 7-Zip 许可
│   └── readme-7zip.txt
├── scripts/
│   ├── fetch-7zz.sh               # 下载官方 7zz（arm64）
│   └── make-icon.swift            # 由 AppIcon.svg 生成 macOS 圆角应用图标（.icns）
├── build.sh / Makefile
└── dist/7ZipGUI.app               # 构建产物
```

## 架构说明

```
┌─ 7ZipGUI.app（非沙盒）────────────────────────────────────────────┐
│  AppKit 主窗口（ArchiveWindowController）                          │
│    ├─ 工具栏 / 列表 / 网格 / 预览 / 状态栏 / 对话框 / 进度面板      │
│    ├─ Workflow：密码解析（密码本 → 弹窗）、压缩/解压流程编排         │
│    ├─ ActionRouter：处理 sevenzip:// 回调                          │
│    └─ SevenZip：Process 调用内置 7zz，解析 -slt 与 -bsp1 进度       │
│         └─ Contents/Resources/bin/7zz（官方 26.06，arm64）           │
│  PlugIns/FinderExtension.appex（沙盒）── sevenzip:// 回调 ──▶ 主应用 │
│  PlugIns/QuickLookExtension.appex（沙盒）── 进程内调用系统 libarchive │
│                                              （/usr/lib/libarchive）  │
└───────────────────────────────────────────────────────────────────┘
```

- **列表解析**：`7zz l -slt -sccUTF-8`，解析头部（格式/物理大小/固实）与每个条目的 `Path/Folder/Size/Packed Size/Modified/Attributes/Encrypted/Method/CRC`，并补出缺失的父目录节点（标记为合成目录，不计入统计）；单文件流式压缩（`.bz2`/`.xz`/`.zst` 等）7zz 不输出 `Path`，按外层文件名去掉最后一个扩展名派生条目名。
- **进度解析**：`7zz -bsp1` 输出带退格符刷新的 `百分比% + 文件名` 或单独的 `0%`，`ProgressParser` 只识别这两种进度标记（忽略文件名/普通文本中的百分号），stdout/stderr 读取线程串行回调避免数据竞争；换算已处理字节/剩余时间。
- **密码**：列表失败（`Headers Error` / `Enter password`）或条目带 `Encrypted = +` 时进入统一密码流程：先在后台逐个校验密码本候选，全部失败再弹窗循环校验（`promptValidPassword`），通过后按设置记住密码；错误密码映射为 `wrongPassword` / `passwordRequired`（不会误判为“已取消”）。混合加密 zip 只提取明文条目时无需密码。
- **共享规则**：归档后缀表、基名/唯一文件名、路径规范化集中在 `ArchiveNaming`；Finder 动作名与路径编码集中在 `FinderProtocol`；错误类型在 `SevenZipError`，使快速查看扩展无需编入 7zz 子进程封装。展示树过滤/排序（`ArchiveTreeBuilder`）与清理根路径（`ArchiveInfo.junkRootPaths`）为纯逻辑，由 `--selftest` 覆盖。
- **键盘操作**：快捷键定义集中在 `Shortcuts.swift`（主菜单、按钮提示、快捷键速查共用；`--selftest` 检查无冲突且与菜单一致）。`SupportViews.swift` 提供 `FocusableButton / FocusablePopUpButton / FocusableSlider / FocusableStepper`（重写 `acceptsFirstResponder` / `canBecomeKeyView`，不依赖系统「全键盘控制」设置；空格触发按钮；绘制统一焦点环）、`KeyLoop.connect`（手动串 Tab 循环）、`KeyTableView`（空格/回车/删除/⌘A 回调）与 `TabNavigatingTextView`（Tab 离开多行编辑器）。主窗口专属菜单动作只在 key window 是主窗口且未弹 sheet 时生效，避免在设置/对话框的文本框中误触主窗口操作；进度面板的取消由「取消当前操作」⌘. 与本地事件监视器的 Esc 共同触发。
- **tar.* 透明处理**：`.tar.gz` / `.tar.bz2` / `.tar.xz` / `.tar.zst` 等按后缀直接 `7zz x -so` 流式解出内部 `.tar` 到临时缓存（按 mtime/size 失效，替换/失败/退出时清理，启动时清理 24 小时前的遗留缓存），列表、解压与预览都直接针对内部 tar 执行；修改类操作先做纯后缀判定再拒绝，不会触发无谓解包。
- **修改压缩包**：删除 / 清理 / 重命名通过 `7zz d` / `rn` 完成（仅 7z / zip / tar 等支持修改的格式；tar.gz 等会给出提示）；加密 7z 会带 `-p` 密码；所有条目/源文件名参数前统一加 `--`，防止以 `-` 开头的名称被 7zz 当作开关。
- **扩展通信**：Finder 扩展只负责构建菜单，点击后用 `NSWorkspace.open` 打开 `sevenzip://action/<name>?paths=<base64url JSON>`（scheme 必须以字母开头，不能是 `7zipgui`）；主应用启动时通过 `LSSetDefaultHandlerForURLScheme` 注册处理者。
- **快速查看**：Quick Look 扩展运行在沙盒中，沙盒禁止其执行内嵌的 `7zz`（`access(X_OK)` / `Process` 启动均被拒绝，返回 EPERM），因此扩展链接 macOS 自带的 `libarchive`（`/usr/lib/libarchive.2.dylib`），在进程内直接解析原压缩包并复用同一套目录树/统计逻辑（`assembleArchiveInfo`）。支持 zip、7z、rar、tar、tar.gz/bz2/xz/zst 及单文件 gz/bz2/xz/zst 等；加密文件头的 7z 会提示需在主应用中输入密码。`archive_entry_pathname_utf8` 通过 `dlsym` 运行时查找，旧系统缺失时回退到 `archive_entry_pathname`。
- **设置存储**：`~/Library/Application Support/7ZipGUI/settings.json`（权限 0600），包含通用选项、压缩排除规则、解压/压缩密码本与当前加密密码（密码本在界面中以掩码显示；`lastCompressionOptions` 不再保存密码，旧版设置加载时会自动清除）。

## 已知限制

- 界面与资源为原创实现，仅参考 FastZip 的交互布局，不包含其任何代码或图标资源。
- Finder 扩展与快速查看扩展使用 **ad-hoc 签名**，本机自用无问题；如需对外分发，请使用 Developer ID 签名并公证（`codesign` / `notarytool`），App Store 上架则需改为沙盒主应用并补充相应 entitlements。
- RAR 仅支持解压（7-Zip 本身不支持压缩 RAR）；`.tar.gz` 等只读，不支持向其中添加/删除条目。
- 压缩包内名称含通配符字符（`*`、`?`）时，单条目提取可能按 7zz 通配符规则匹配。
- 仅支持官方 7-Zip 支持的格式；不支持 APFS 加密、DMG 写操作等。
- 文件类型关联通过 LaunchServices（`NSWorkspace.setDefaultApplication`）设置：取消勾选时若 macOS 拒绝改回系统自带应用（如归档实用工具、磁盘工具）或该类型没有其他候选应用（例如新关联的自定义动态 UTI 只有本应用一个候选），会保留勾选并在状态栏提示，可在访达「显示简介 → 打开方式」中手动更改；已添加的自定义后缀可直接删除（从本应用类型列表和识别范围移除，系统默认打开方式仍需手动更改）。Finder 右键「解压」菜单仍只识别内置压缩包类型，自定义后缀可通过双击、拖入主窗口或「用 7-Zip GUI 打开」访问。
- 密码本与当前加密密码保存在权限 0600 的 `settings.json` 中（未使用 Keychain：ad-hoc 签名下 Keychain ACL 不稳定），仅适合本机自用；密码本列表已改为掩码显示。

## 许可与致谢

- 内嵌的 7-Zip 26.06（`7zz`）版权归 Igor Pavlov 所有，以 GNU LGPL 为主许可，部分代码使用 unRAR restriction 与 BSD 许可；分发时请保留 `Contents/Resources/License-7zip.txt` 与 `readme-7zip.txt`。详见 [7-Zip 官网](https://www.7-zip.org/)。
- 界面交互设计参考 [FastZip](https://www.better365.cn/fastzip.html)（Better365）。
