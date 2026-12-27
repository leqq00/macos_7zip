# 7-Zip GUI for macOS

基于**官方 7-Zip 26.06 命令行引擎（7zz）**的 macOS 图形界面，使用 Swift + AppKit 原生编写，交互与布局参考本机 FastZip 的设计。

> 官方 7-Zip 在 macOS 上只提供控制台版 `7zz`（`7z2606-mac.tar.xz`），没有 GUI。本项目把官方 `7zz`（arm64）内嵌进 App，提供主窗口归档浏览器、Finder 右键扩展与快速查看（空格预览）扩展。仅支持 Apple Silicon（arm64）Mac。

![主界面](docs/screenshot-main.png)

## 功能

### 主窗口（归档浏览器）

- **标题栏 + 工具栏**：居中显示压缩包名；五个大图标按钮 **添加 / 解压 / 全部解压 / 删除 / 清理**（清理 = 删除 `__MACOSX`、`.DS_Store`、`._*` 等系统隐藏条目）
- **文件列表**：`名称 / 大小 / 修改日期 / 种类` 四列，可点击表头排序，文件夹以树形展开，支持多选与右键菜单（解压、预览、删除、重命名、在访达中显示）；键盘方向键移动选择、←/→ 折叠展开、空格/⌘Y 预览、↩ 展开目录或预览、Delete 删除、⌘A 全选
- **过滤器**：全部 / 文件夹 / 图片 / 文档 / 音视频 / 压缩包 / 其他（快捷键 ⌃⌘1 … ⌃⌘7）
- **视图切换**：列表视图 / 网格视图（⌘1 / ⌘2）；网格视图支持方向键移动、Home / End、Page Up / Page Down
- **预览面板**：选中文件即时预览——图片（PNG/JPEG/GIF/BMP/WebP/TIFF/HEIC/ICO/SVG）、文本/源码/JSON/Markdown 等，其余显示文件信息；可点击眼睛按钮或拖动分隔条调整（显示/隐藏 ⌥⌘P）
- **状态栏**：`压缩包大小: 1.2 MB，共 7 个文件，3 个文件夹，包括 2 个系统隐藏文件 | 已选择 1 个文件`
- **拖放**：拖入压缩包直接打开；拖入普通文件/文件夹弹出压缩对话框
- **空状态欢迎页**：打开压缩包 / 压缩文件或文件夹 / 最近打开列表

### 解压

- 解压所选 / 全部解压：目标可选 **当前文件夹 / 单独文件夹（以压缩包名命名）/ 自选文件夹**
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

菜单点击通过 `sevenzip://action/<动作>?paths=<base64url>` 回调主应用执行，并弹出进度浮窗。为防止网页或其它进程伪造 URL 触发破坏性操作：回调只接受已存在的绝对路径；**所有写操作**（解压/压缩/删除原包）首次都会弹出确认；快捷解压使用自动重命名策略，不会静默覆盖已有文件。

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

### 从 GitHub Releases 下载安装（普通用户）

从 [Releases](https://github.com/leqq00/macos_7zip/releases) 下载 `7ZipGUI-<版本>-arm64.zip`，解压后把 `7ZipGUI.app` 拖入 `/Applications`。

> 本项目**没有 Developer ID 证书**，Release 包使用 ad-hoc 签名，未经 Apple 公证。首次打开时 macOS Gatekeeper 可能提示「无法验证开发者」「已损坏，无法打开」或「应移到废纸篓」，这是签名/公证限制，不是应用损坏。

**用命令解除隔离（推荐）**

```bash
# 1. 清除下载隔离属性（若应用不在 /Applications，把路径换成实际位置，如 ~/Downloads/7ZipGUI.app）
xattr -dr com.apple.quarantine /Applications/7ZipGUI.app

# 2. 启动应用
open /Applications/7ZipGUI.app

# 可选：确认 ad-hoc 签名结构完整
codesign --verify --deep --strict /Applications/7ZipGUI.app
```

若提示权限不足，在命令前加 `sudo`：

```bash
sudo xattr -dr com.apple.quarantine /Applications/7ZipGUI.app
```

**图形界面放行（不执行命令时）**

- 在 Finder 中按住 Control 点按 `7ZipGUI.app` → 选择「打开」→ 在弹窗中再次点「打开」；
- 或打开 **系统设置 → 隐私与安全性 → 安全性**，在底部点击「仍要打开」，再确认打开。

**注册访达扩展 / 快速查看（若右键菜单或空格预览未出现）**

```bash
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
"$LSREGISTER" -f /Applications/7ZipGUI.app
pluginkit -a /Applications/7ZipGUI.app/Contents/PlugIns/FinderExtension.appex
pluginkit -a /Applications/7ZipGUI.app/Contents/PlugIns/QuickLookExtension.appex
pluginkit -e use -i com.zl.7zipgui.FinderExtension
pluginkit -a /Applications/7ZipGUI.app/Contents/PlugIns/QuickLookExtension.appex
qlmanage -r
killall Finder
```

如访达右键菜单仍未出现，请到 **系统设置 → 通用 → 登录项与扩展 → 访达扩展** 勾选「7-Zip GUI 访达扩展」。

### 构建

```bash
./build.sh              # 构建 arm64 版 → dist/7ZipGUI.app 与测试二进制 build/bin/7ZipGUI-tests
./build.sh --run        # 构建并启动
make lint               # 校验 plist / entitlements 语法与内置 7zz 的 SHA-256
make test               # 编译（如需要）并运行独立测试二进制
```

- 构建脚本会校验 `Resources/bin/7zz` 的架构与 SHA-256（与 `resources-7zz.sha256`、`scripts/fetch-7zz.sh` 以及 `build.sh` 中的常量一致），由 `Resources/Info.plist` 生成版本常量 `build/generated/BuildInfo.swift`，并对未改动的目标跳过重编。
- 构建只产出 `build/` 与 `dist/`，**不修改系统注册状态**（不自动 `lsregister` / `pluginkit`）；安装与注册交给 `scripts/install.sh`。
- 构建产物 `dist/7ZipGUI.app` 包含 `FinderExtension.appex`、`QuickLookExtension.appex`、`Resources/bin/7zz` 与 7-Zip 许可文件；本地默认使用 ad-hoc 签名。

### 安装与启用扩展

```bash
./scripts/install.sh          # 复制到 /Applications 并注册扩展
./scripts/install.sh --user   # 安装到 ~/Applications
./scripts/uninstall.sh        # 卸载（--purge 同时删除设置与密码本）
```

- **Finder 右键扩展**：若右键菜单未出现，打开 **系统设置 → 通用 → 登录项与扩展 → 访达扩展**（或「文件提供程序」/「扩展」区域），勾选 **7-Zip GUI 访达扩展**，然后重启访达（`killall Finder`）。也可用 `pluginkit -e use -i com.zl.7zipgui.FinderExtension` 启用。
- **快速查看**：应用注册后自动生效；若未生效可执行 `qlmanage -r` 或重新注册应用。
- **重新构建后**：扩展 UUID 会变化，重新运行 `./scripts/install.sh` 并重启访达以重新启用。
- **对外分发**：当前没有 Developer ID 证书，日常/Release 均为 ad-hoc 签名；`scripts/package-release.sh` 仅为将来取得 Developer ID 后预留（重新签名 + 公证 + staple + zip）。

### 自测与测试二进制

自测与离屏截图工具从正式 App 拆出到独立测试二进制 `build/bin/7ZipGUI-tests`（源码在 `Tests/`），不再编入 `dist/7ZipGUI.app`：

```bash
make test                                                  # 推荐：构建 + 运行全部自测
./build/bin/7ZipGUI-tests --selftest                       # 直接运行（需设置 ZIP7_7ZZ_PATH）
ZIP7_7ZZ_PATH=$PWD/Resources/bin/7zz ./build/bin/7ZipGUI-tests --selftest
```

覆盖：zip/7z/tar.gz/tar.bz2/tar.xz 压缩与解压、单文件 `.xz` 列表名称派生、目录树与系统隐藏文件统计、单个条目解压、删除/清理/重命名、加密 7z（加密文件名）与加密 zip（AES-256）的列表/校验/解压/预览、加密 7z 带密码删除/重命名、以 `-` 开头的条目/源文件名防 7zz 开关解析、压缩目标与源路径冲突检查、进度解析（含文件名百分号）、排除忽略文件、自定义排除规则与多级目录递归排除（含 tar.gz）、旧版设置 JSON 兼容与旧版明文密码清理、分卷压缩、合成父目录解析，以及共享命名规则、预览类型判定、清理根路径、展示树过滤/排序、混合加密包按所选条目判断密码、Finder 回调协议编解码、文件类型目录/后缀规范化/非归档类型提醒/自定义后缀识别/关联配置 JSON 兼容，还有快捷键表与菜单快捷键唯一性/一致性、过滤器与排序子菜单、快捷键速查面板、可聚焦控件、Tab 焦点循环（跳过禁用/隐藏控件）、空格触发按钮、表格键盘回调、编辑器 Tab 离开、对话框/设置/文件类型窗口初始焦点与菜单验证等纯逻辑与 AppKit 控件行为；工程回归测试覆盖失败清理不误删、设置损坏备份与恢复、设置异步写盘/权限、URL 回调安全校验、ActionRouter 注入确认流程、Workflow 可注入密码分支（密码本命中/弹窗重试/取消）、ListParser 上限与跨 UTF-8 分块、流式 list 进度、OperationRunner 排队任务取消、plist 与格式目录/版本单一事实源校验、本地化资源存在性，共 209 项检查。

界面离屏渲染（无需屏幕录制权限，用于目检 UI 或 CI 视觉冒烟）：

```bash
make snapshots    # 生成 build/snapshots/*.png
ZIP7_7ZZ_PATH=$PWD/Resources/bin/7zz ./build/bin/7ZipGUI-tests --snapshot path/to/archive.zip out.png [文件名关键字]
ZIP7_7ZZ_PATH=$PWD/Resources/bin/7zz ./build/bin/7ZipGUI-tests --snapshot - welcome.png
ZIP7_7ZZ_PATH=$PWD/Resources/bin/7zz ./build/bin/7ZipGUI-tests --snapshot --compress-dialog compress.png
ZIP7_7ZZ_PATH=$PWD/Resources/bin/7zz ./build/bin/7ZipGUI-tests --snapshot --extract-dialog extract.png
ZIP7_7ZZ_PATH=$PWD/Resources/bin/7zz ./build/bin/7ZipGUI-tests --snapshot --settings settings.png
ZIP7_7ZZ_PATH=$PWD/Resources/bin/7zz ./build/bin/7ZipGUI-tests --snapshot --file-types file-types.png
ZIP7_7ZZ_PATH=$PWD/Resources/bin/7zz ./build/bin/7ZipGUI-tests --snapshot --shortcuts shortcuts.png
```

## 使用说明

### 主窗口按钮

| 按钮 | 作用 |
|---|---|
| 添加 | 选择文件/文件夹追加到当前压缩包（7z / zip / tar） |
| 解压 | 将列表中选中的条目解压到指定位置 |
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
| ⌘E | 解压所选… |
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
│   │   ├── SevenZip.swift         # 7zz 进程封装核心：二进制定位、执行、退出码映射
│   │   ├── SevenZipList.swift     # 列表解析与 wrapped tar 缓存（libarchive 快速路径 + 7zz 回退）
│   │   ├── SevenZipOperations.swift # extract/add/delete/rename/test 与失败清理
│   │   ├── ProgressParser.swift   # -bsp1 进度解析
│   │   ├── LibArchiveLister.swift # 进程内 libarchive 列表（主应用列表快速路径 + Quick Look 共用）
│   │   ├── SevenZipError.swift    # 共享错误类型
│   │   ├── ArchiveModels.swift    # ArchiveNode / ArchiveInfo / 压缩选项 / 排除规则 / 目录树统计
│   │   ├── ArchiveNaming.swift    # 归档后缀规范顺序（单一事实源）、基名/唯一文件名、路径规范化
│   │   ├── FileTypeCatalog.swift  # 文件类型关联目录：由 ArchiveNaming 顺序派生，后缀规范化、UTI 映射
│   │   ├── FinderProtocol.swift   # Finder 扩展 ↔ 主应用回调动作名与路径编解码
│   │   ├── Concurrency.swift      # runInBackground / runInBackgroundResult：回调与 async 版后台执行
│   │   ├── ListParser.swift       # 流式 -slt 解析（行/条目上限，跨 UTF-8 分块）
│   │   ├── Localization.swift     # L() / L(格式, 参数…)：以中文原文为 key 的本地化与格式化
│   │   ├── Formatting.swift       # 大小/日期/种类格式化、预览类型、忽略文件判定、图标缓存
│   │   └── LabelCellFactory.swift # 表格文本单元格工厂（主应用与 Quick Look 共用）
│   ├── App/                       # 主应用（AppKit）
│   │   ├── main.swift             # 正式入口：仅启动 GUI
│   │   ├── AppDelegate.swift      # 生命周期、菜单栏与快捷键、打开最近、URL scheme、启动警告
│   │   ├── Shortcuts.swift        # 快捷键表、快捷键速查面板与可键盘滚动的帮助视图
│   │   ├── ArchiveWindowController.swift  # 主窗口核心（界面/加载/过滤排序/选择/预览/动作）
│   │   ├── ArchiveWindowController+Outline.swift / +Collection.swift / +Menu.swift  # 数据源、网格、右键菜单扩展
│   │   ├── ArchiveTreeBuilder.swift       # 展示树过滤/排序/网格条目、DisplayNode、ArchiveFilter（纯逻辑）
│   │   ├── ToolbarView.swift      # 大图标工具栏与圆形图标绘制
│   │   ├── PreviewPaneView.swift  # 预览面板（图片/文本/信息/占位）
│   │   ├── SupportViews.swift     # 拖放根视图、网格单元格、欢迎页、分隔条、Tab 焦点循环、键盘表格/文本视图
│   │   ├── FocusableControls.swift # 可聚焦按钮/弹出菜单/滑块/步进器与焦点环
│   │   ├── Dialogs.swift          # 通用提示/输入/确认框
│   │   ├── SheetBuilder.swift     # sheet 窗口与操作按钮构建
│   │   ├── ExcludeRulesEditorView.swift # 排除规则编辑器
│   │   ├── ExtractSheetController.swift # 解压对话框
│   │   ├── CompressSheetController.swift # 压缩对话框
│   │   ├── ProgressPanel.swift    # 浮动进度面板
│   │   ├── Operations.swift       # OperationRunner + Workflow（密码解析、压缩/解压流程）
│   │   ├── ActionRouter.swift     # Finder 扩展 URL 动作分发与安全校验
│   │   ├── SettingsWindowController.swift # 设置窗口 + 密码本（与外部设置变更同步）
│   │   ├── FileTypeWindowController.swift # 文件类型关联管理窗口
│   │   ├── FileTypeAssociationManager.swift # LaunchServices 关联/解除
│   │   ├── AppSettings.swift      # 设置与密码本持久化（防抖写盘、损坏备份）
│   │   └── WindowManager.swift    # 窗口管理
│   ├── FinderExtension/           # Finder Sync 扩展（右键菜单）
│   └── QuickLookExtension/        # Quick Look 预览扩展（空格预览）
│       └── PreviewViewController.swift  # 预览界面（文件列表 / 加密提示）
├── Tests/                         # 独立测试二进制（不编入正式 App）
│   ├── main.swift                 # --selftest / --snapshot 入口
│   ├── SelfTest.swift             # 功能自测
│   ├── EngineeringTests.swift     # 安全/持久化/单一事实源回归
│   └── SnapshotTool.swift         # 离屏截图工具
├── Resources/
│   ├── Info.plist                 # 主应用 Info.plist（含 ZIP7EngineVersion，版本单一事实源；zh-Hans/en 本地化声明）
│   ├── zh-Hans.lproj/Localizable.strings # 中文为源语言（key 即原文）
│   ├── en.lproj/Localizable.strings      # 英文翻译
│   ├── AppIcon.icns / AppIcon.svg
│   ├── bin/7zz                    # 官方 7-Zip（arm64，SHA-256 固定）
│   ├── License-7zip.txt
│   └── readme-7zip.txt
├── scripts/
│   ├── fetch-7zz.sh               # 下载官方 7zz（arm64）并校验 SHA-256
│   ├── make-icon.swift            # 由 AppIcon.svg 生成 .icns
│   ├── install.sh / uninstall.sh  # 安装/卸载与扩展注册（与构建分离）
│   └── package-release.sh         # Developer ID 签名 + 公证 + 打包
├── .github/workflows/ci.yml       # CI：lint / build / test / snapshots
├── docs/
│   ├── adr/                       # 0001 URL 回调安全 / 0002 密码存储与命令行可见性 / 0003 签名与分发
│   ├── release-runbook.md         # 发布步骤（签名、公证、验证、回滚）
│   └── upgrade-7zz.md             # 升级内置 7zz 的四处同步清单
├── CONTRIBUTING.md / CHANGELOG.md / LICENSE
├── resources-7zz.sha256           # 内置 7zz 哈希校验文件
├── build.sh / Makefile
├── build/                         # 构建中间产物（含 build/bin/7ZipGUI-tests）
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

- **列表解析**：普通归档用 `7zz l -slt -sccUTF-8`，解析头部（格式/物理大小/固实）与每个条目的 `Path/Folder/Size/Packed Size/Modified/Attributes/Encrypted/Method/CRC`，并补出缺失的父目录节点（标记为合成目录，不计入统计）；单文件流式压缩（`.bz2`/`.xz`/`.zst` 等）7zz 不输出 `Path`，按外层文件名去掉最后一个扩展名派生条目名。`.tar.gz` / `.tgz` / `.tar.bz2` / `.tar.xz` / `.tar.zst` 等标准复合后缀的列表优先用进程内 `libarchive`（`LibArchiveLister`）直接读取，不再为列表解压整个 tar；只有解压/预览内部条目时才把内部 tar 流式解到临时缓存（按 mtime/size 失效、最多保留 3 个最近使用缓存、退出/启动时清理）。未使用标准后缀但内容为 tar 包裹的文件（如 `data.gz`）在列表识别后同样透明展开。
- **进度解析**：`7zz -bsp1` 输出带退格符刷新的 `百分比% + 文件名` 或单独的 `0%`，`ProgressParser` 只识别这两种进度标记（忽略文件名/普通文本中的百分号），stdout/stderr 读取线程串行回调避免数据竞争；换算已处理字节/剩余时间。
- **密码**：列表失败（`Headers Error` / `Enter password`）或条目带 `Encrypted = +` 时进入统一密码流程（`openArchiveResult` / `findPasswordOrPrompt` / `promptValidPassword`，async/await 结构）：先在后台逐个校验密码本候选，全部失败再弹窗循环校验，通过后按设置记住密码；错误密码映射为 `wrongPassword` / `passwordRequired`（不会误判为“已取消”）。混合加密 zip 只解压明文条目时无需密码。所有密码弹窗都不预填已保存密码。
- **退出码与取消**：`RunOutcome` 同时记录退出码与终止原因；密码问题先于取消判定（无密码时 7zz 可能以 255 退出），信号终止（如取消时 `terminate()`）统一映射为 `.cancelled`。异常 7zz 输出流式并发读取，避免 stderr 管道写满导致死锁。
- **共享规则**：归档后缀表、基名/唯一文件名、路径规范化集中在 `ArchiveNaming`；Finder 动作名与路径编码集中在 `FinderProtocol`；错误类型在 `SevenZipError`，使快速查看扩展无需编入 7zz 子进程封装。展示树过滤/排序（`ArchiveTreeBuilder`）与清理根路径（`ArchiveInfo.junkRootPaths`）为纯逻辑，由 `--selftest` 覆盖。
- **键盘操作**：快捷键定义集中在 `Shortcuts.swift`（主菜单、按钮提示、快捷键速查共用；`--selftest` 检查无冲突且与菜单一致）。`FocusableControls.swift` 提供 `FocusableButton / FocusablePopUpButton / FocusableSlider / FocusableStepper`（重写 `acceptsFirstResponder` / `canBecomeKeyView`，不依赖系统「全键盘控制」设置；空格触发按钮；绘制统一焦点环）、`KeyLoop.connect`（手动串 Tab 循环）、`KeyTableView`（空格/回车/删除/⌘A 回调）与 `TabNavigatingTextView`（Tab 离开多行编辑器）。主窗口专属菜单动作只在 key window 是主窗口且未弹 sheet 时生效，避免在设置/对话框的文本框中误触主窗口操作；进度面板的取消由「取消当前操作」⌘. 与本地事件监视器的 Esc 共同触发。
- **tar.* 透明处理**：列表走 `libarchive` 快速路径（失败时回退到 `7zz l` 列表 + 内部 tar 列表）；解压与预览在需要内部条目时用 `7zz x -so` 流式解出内部 `.tar` 到临时缓存（按 mtime/size 失效、LRU 保留最近 3 个、退出时清理、启动时清理 24 小时前遗留文件）；修改类操作先做纯后缀判定再拒绝，不会触发无谓解包。
- **修改压缩包**：删除 / 清理 / 重命名通过 `7zz d` / `rn` 完成（仅 7z / zip / tar 等支持修改的格式；tar.gz 等会给出提示）；加密 7z 会带 `-p` 密码；所有条目/源文件名参数前统一加 `--`，防止以 `-` 开头的名称被 7zz 当作开关。
- **扩展通信与 URL 回调安全**：Finder 扩展只负责构建菜单，点击后用 `NSWorkspace.open` 打开 `sevenzip://action/<name>?paths=<base64url JSON>`（scheme 必须以字母开头，不能是 `7zipgui`）；主应用启动时通过 `LSSetDefaultHandlerForURLScheme` 注册处理者。`ActionRouter` 只接受已存在的绝对路径、标准化并去重；来自 URL 的所有写操作都要用户确认；快捷解压统一使用 `.rename` 覆盖策略，绝不静默覆盖已有文件。
- **单一事实源**：内置压缩包后缀顺序集中在 `ArchiveNaming.archiveExtensionOrder`，`FileTypeCatalog.builtin`、归档判定、过滤器与 `Formatting` 种类文本均由此派生；`Resources/Info.plist` 的 `CFBundleShortVersionString` 与 `ZIP7EngineVersion` 由 `build.sh` 生成 `BuildInfo.swift`；自测校验主 Info.plist 文档类型后缀集合与 `FileTypeCatalog` 一致、三个 plist 版本号一致。
- **并发模型**：`AppKit` 控制器、`Workflow`、`OperationRunner`、`SettingsStore` 等主 Actor 隔离；四个编译目标全部使用 **Swift 6 语言模式**（`-swift-version 6`，完整严格并发检查，零警告）。`SevenZip` 显式声明 `@unchecked Sendable`（可变 wrapped tar 缓存由 `cacheLock` 保护），`AppSettings`/`ArchiveInfo`/`ProgressUpdate` 等跨边界类型标注 `Sendable`。进度更新经锁节流后 `Task { @MainActor }` 回到面板；`OperationRunner` 串行调度 active/pending，取消当前操作时终止当前 7zz 并丢弃排队任务（避免取消后链式重启）。
- **大归档保护**：列表输出按行流式解析（`ListParser`），不再把完整 `-slt` 文本与中间字典同时驻留内存；单行上限 1MB、条目上限 300,000（含 Quick Look 路径），超限给出明确错误；`list(onProgress:)` 约每 100ms 报告已解析条目数，打开窗口时在标题栏显示「正在打开…（N 个条目）」。
- **密码与 URL 回调可测试性**：`Workflow.Dependencies` 可注入列表/校验/密码本/弹窗/记住密码，`ActionRouter.Dependencies` 可注入确认/提示/分发；测试覆盖外部确认拒绝/通过、内部不确认、只读不确认、无效路径拒绝，以及密码本命中、弹窗重试、取消记住密码等分支。
- **测试与发布分离**：自测和离屏截图工具在 `Tests/` 中独立编译为 `build/bin/7ZipGUI-tests`，正式 App 的 `main.swift` 只启动 GUI；`ZIP7_7ZZ_PATH` 环境变量覆盖仅测试/调试构建有效，正式构建只信任 App 内置 `7zz`。
- **快速查看**：Quick Look 扩展运行在沙盒中，沙盒禁止其执行内嵌的 `7zz`（`access(X_OK)` / `Process` 启动均被拒绝，返回 EPERM），因此扩展链接 macOS 自带的 `libarchive`（`/usr/lib/libarchive.2.dylib`），在进程内直接解析原压缩包并复用同一套目录树/统计逻辑（`assembleArchiveInfo`）。支持 zip、7z、rar、tar、tar.gz/bz2/xz/zst 及单文件 gz/bz2/xz/zst 等；加密文件头的 7z 会提示需在主应用中输入密码。`archive_entry_pathname_utf8` 通过 `dlsym` 运行时查找，旧系统缺失时回退到 `archive_entry_pathname`。
- **设置存储**：`~/Library/Application Support/7ZipGUI/settings.json`（权限 0600，带 `schemaVersion`），包含通用选项、压缩排除规则、解压/压缩密码本与当前加密密码（密码本在界面中以掩码显示；`lastCompressionOptions` 不再保存密码，旧版设置加载时会自动清除）。修改后内存立即生效、写盘防抖 250ms 异步执行（退出前同步 `flush`），写盘失败会提示用户；JSON 损坏时先备份为 `settings.corrupt-<时间>.json` 再使用默认设置并在启动后提示。
- **性能与界面细节**：预览选中项 120ms 防抖并终止上一次预览进程；文件图标按扩展名缓存且共享 `NSImage` 不再被改写尺寸；`ArchiveNode.kind` 按需计算一次；文件类型窗口预计算 UTI/当前默认应用显示名，应用关联时显示进度；仅成功操作才触发 `.archivesDidChange`（携带压缩包 URL 与来源窗口），避免重复/无关刷新；压缩失败的残片清理只删除目标与纯数字分卷（`.001` 等），不会误删同前缀用户文件。

## 已知限制

- 界面与资源为原创实现，仅参考 FastZip 的交互布局，不包含其任何代码或图标资源。
- 当前项目**没有 Developer ID 证书**，Finder 扩展、快速查看扩展与主应用均使用 **ad-hoc 签名**，仅适合本机/内部自用；`scripts/package-release.sh`（Developer ID + notarytool + staple）是为将来取得证书预留的流程，目前不参与日常构建。App Store 上架需另行改为沙盒主应用并补充 entitlements。
- 密码通过 `7zz -p<密码>` 命令行参数传递，本机其他进程/用户可通过 `ps` 看到（7zz CLI 的固有限制）；密码本与当前加密密码保存在权限 0600 的 `settings.json` 中（未使用 Keychain：ad-hoc 签名下 Keychain ACL 不稳定），仅适合本机自用；密码本列表以掩码显示。
- RAR 仅支持解压（7-Zip 本身不支持压缩 RAR）；`.tar.gz` 等只读，不支持向其中添加/删除条目。
- 压缩包内名称含通配符字符（`*`、`?`）时，单条目解压可能按 7zz 通配符规则匹配。
- 仅支持官方 7-Zip 支持的格式；不支持 APFS 加密、DMG 写操作等。
- 文件类型关联通过 LaunchServices（`NSWorkspace.setDefaultApplication`）设置：取消勾选时若 macOS 拒绝改回系统自带应用（如归档实用工具、磁盘工具）或该类型没有其他候选应用（例如新关联的自定义动态 UTI 只有本应用一个候选），会保留勾选并在状态栏提示，可在访达「显示简介 → 打开方式」中手动更改；已添加的自定义后缀可直接删除（从本应用类型列表和识别范围移除，系统默认打开方式仍需手动更改）。Finder 右键「解压」菜单仍只识别内置压缩包类型，自定义后缀可通过双击、拖入主窗口或「用 7-Zip GUI 打开」访问。
- 密码本与当前加密密码保存在权限 0600 的 `settings.json` 中（未使用 Keychain：ad-hoc 签名下 Keychain ACL 不稳定），仅适合本机自用；密码本列表已改为掩码显示。
- 来自 URL scheme 的写操作需要用户确认（安全策略），因此 Finder 右键执行首次会多一次确认步骤；`--snapshot` / `--selftest` 仅存在于测试二进制 `build/bin/7ZipGUI-tests`，正式 App 不提供这两个参数。
- 本地化：已接入 `L()`（中文原文为 key）+ `zh-Hans`/`en` `Localizable.strings`（约 500 条文案，英文翻译完整）；主应用、Finder 扩展与 Quick Look 扩展各自携带 `.lproj` 资源；所有源码中的用户可见中文均已通过 `L(...)` 包装（含带参数格式串 `L("…%@…", 参数)`）。
- 布局：解压对话框、压缩对话框、设置窗口与文件类型窗口均已迁移 NSStackView / NSGridView + Auto Layout（`SheetBuilder.addAutoLayoutActionButtons` 统一底部按钮）；主窗口与工具栏沿用原有布局实现。

## 许可与致谢

- 本仓库原创代码采用 MIT 许可，见根目录 `LICENSE`。
- 内嵌的 7-Zip 26.06（`7zz`）版权归 Igor Pavlov 所有，以 GNU LGPL 为主许可，部分代码使用 unRAR restriction 与 BSD 许可；分发时请保留 `Contents/Resources/License-7zip.txt` 与 `readme-7zip.txt`。详见 [7-Zip 官网](https://www.7-zip.org/)。
- 界面交互设计参考 [FastZip](https://www.better365.cn/fastzip.html)（Better365）。
