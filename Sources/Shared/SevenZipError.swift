import Foundation

/// 压缩引擎与解析器共用的错误类型。
/// 独立于 SevenZip.swift：快速查看扩展只需要该类型，无需把 7zz 子进程封装编进沙盒扩展。
enum SevenZipError: LocalizedError {
    case toolNotFound
    case passwordRequired
    case wrongPassword
    case cancelled
    case failed(code: Int32, message: String)

    var errorDescription: String? {
        switch self {
        case .toolNotFound:
            return "找不到内置的 7-Zip 引擎（7zz）"
        case .passwordRequired:
            return "压缩包已加密，需要输入密码"
        case .wrongPassword:
            return "密码错误"
        case .cancelled:
            return "操作已取消"
        case .failed(let code, let message):
            return message.isEmpty ? "7-Zip 执行失败（退出码 \(code)）" : message
        }
    }
}
