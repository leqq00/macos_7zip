import Foundation

/// 压缩引擎与解析器共用的错误类型。
/// 独立于 SevenZip.swift：快速查看扩展只需要该类型，无需把 7zz 子进程封装编进沙盒扩展。
enum SevenZipError: LocalizedError, Sendable {
    case toolNotFound
    case passwordRequired
    case wrongPassword
    case cancelled
    case failed(code: Int32, message: String)

    var errorDescription: String? {
        switch self {
        case .toolNotFound:
            return L("找不到内置的 7-Zip 引擎（7zz）")
        case .passwordRequired:
            return L("压缩包已加密，需要输入密码")
        case .wrongPassword:
            return L("密码错误")
        case .cancelled:
            return L("操作已取消")
        case .failed(let code, let message):
            return message.isEmpty ? L("7-Zip 执行失败（退出码 %@）", String(describing: code)) : message
        }
    }
}

/// 7zz 输出中的密码问题特征串（各命令提示略有差异，统一在这里维护）。
/// 放在 SevenZipError 同文件中，供主应用、列表解析器与快速查看扩展共用。
func sevenZipOutputIndicatesPasswordIssue(_ output: String) -> Bool {
    output.contains("Wrong password") || output.contains("Headers Error")
        || output.contains("Enter password") || output.contains("Can not open encrypted archive")
}
