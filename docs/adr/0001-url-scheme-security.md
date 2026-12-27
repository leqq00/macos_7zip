# ADR 0001：Finder 扩展与 `sevenzip://` URL 回调安全策略

- 状态：已接受
- 日期：2026-12-27

## 背景

Finder 右键扩展运行在沙盒中，通过 `NSWorkspace.open("sevenzip://action/<name>?paths=<base64url JSON>")` 把动作和选中路径交给主应用执行。
URL scheme 是系统级公开入口：网页、脚本或其它应用都可以构造同样的 URL。早期实现只对「解压并删除原压缩包」弹确认，其余写操作（解压覆盖、压缩、设置密码）无确认，且解压冲突默认覆盖已有文件。

## 决策

1. **路径校验**：`ActionRouter.sanitizedPaths` 只接受 `/` 开头的绝对路径，标准化、去重，并要求文件当前存在；相对路径、不存在路径、空字节一律丢弃。
2. **写操作确认**：来自 URL（`viaURLScheme == true`）的所有写操作（`extract*`、`quick*`、`compress*`、`encrypt*`）在分发前调用可注入的 `dependencies.confirm`；只读打开、打开自定义压缩对话框、设置密码对话框不要求写确认。
3. **不静默覆盖**：Finder 快捷解压固定使用 `.rename` 覆盖策略（7zz `-aot`），不覆盖已有文件；主窗口对话框仍允许用户显式选择覆盖策略。
4. **密码不预填**：所有密码弹窗 `initial` 为空串，避免外部触发弹窗时显示已保存的当前加密密码。
5. **可测试性**：`ActionRouter.dependencies` 注入确认/提示/分发闭包，`EngineeringTests` 验证确认拒绝不执行、确认通过才分发、内部调用不确认、只读动作不确认、无效路径拒绝。

## 后果

- 优点：伪造 URL 最多只能弹出确认框，无法在用户不知情时写文件或删除原压缩包。
- 代价：Finder 右键动作首次多一次确认（安全与一键体验的取舍）；确认弹窗由主应用呈现。
- 后续可选：正式签名后使用 App Group / Keychain 共享一次性令牌，在不削弱安全性的前提下减少正常 Finder 流程的确认次数。

## 相关文件

- `Sources/App/ActionRouter.swift`
- `Sources/Shared/FinderProtocol.swift`
- `Tests/EngineeringTests.swift`
