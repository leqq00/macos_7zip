import Foundation

/// 以中文原文为 key 的本地化辅助：中文环境 / 无本地化资源（如测试二进制）时回退为 key 本身，
/// 英文等语言由 `Resources/en.lproj/Localizable.strings` 提供翻译。
func L(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}

/// 带位置占位符（`%@`）的本地化格式化：参数统一按字符串传入，避免不同语言语序/数字格式差异；
/// 翻译文件中的 `%@` 数量必须与调用方参数一致。
func L(_ format: String, _ args: String...) -> String {
    let localized = NSLocalizedString(format, comment: "")
    guard !args.isEmpty else { return localized }
    return String(format: localized, arguments: args.map { $0 as NSString })
}
