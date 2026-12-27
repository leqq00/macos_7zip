# ADR 0002：密码存储与 7zz 命令行可见性取舍

- 状态：已接受（含已知残余风险）
- 日期：2026-12-27

## 背景

应用需要在本地保存解压/压缩密码本与当前加密密码，并把密码传给官方 `7zz` CLI。
实际约束：

- 官方 `7zz` 的密码开关是 `-p<password>`，没有稳定的 stdin 密码通道可用；
- 本机默认 ad-hoc 签名，Keychain ACL 在重签/未签名场景下不稳定；
- `settings.json` 是本地自用配置，需要简单可迁移。

## 决策

- 密码本与当前加密密码保存在 `~/Library/Application Support/7ZipGUI/settings.json`，目录权限 0700、文件权限 0600；界面仅以掩码显示密码本；
- `lastCompressionOptions` 永不保存密码，加载旧版设置时强制清空其中的密码字段；
- 所有密码弹窗不预填已保存密码；只有用户勾选「记住密码」且设置允许时自动保存；
- 设置写盘防抖异步（250ms）+ 退出前同步 `flush`，写盘失败提示用户；JSON 损坏时先备份 `settings.corrupt-*.json` 再回退默认值，并在启动后提示；
- 已知残余风险：密码以明文出现在 `7zz -p` 命令行参数中，本机其他进程/用户可通过 `ps` 观察；ad-hoc 签名下不接 Keychain。

## 后果

- 本机自用场景下简单可靠，不会因重签丢失密码本。
- 如果未来改为 Developer ID 正式分发，应新增 ADR：在正式签名下迁移到 Keychain（保留旧 `settings.json` 导入与回退），并评估 7zz 的密码传递方式。
- 文档（README 已知限制）明确披露命令行可见性与仅适合本机自用的边界。

## 相关文件

- `Sources/App/AppSettings.swift`
- `Sources/App/Operations.swift`（`Workflow.Dependencies` 可注入密码流程）
- `Sources/Shared/SevenZipOperations.swift` / `SevenZip.swift`
