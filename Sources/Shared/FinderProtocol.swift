import Foundation

/// Finder 扩展与主应用之间的回调协议：`sevenzip://action/<name>?paths=<base64url JSON>`。
/// 两端共用动作名与路径编解码，避免字符串协议在菜单与分发处各写一份而漂移。
enum FinderProtocol {
    static let scheme = "sevenzip"
    static let host = "action"

    /// Finder 右键菜单动作（rawValue 即 URL 中的 action 名）。
    enum Action: String, CaseIterable {
        case extractSeparate
        case extractSeparateDelete
        case extractHere
        case extractHereDelete

        case quick7z
        case quickZip
        case quick7zSeparate
        case quickZipSeparate

        case compress7z
        case compressZip
        case compress7zSeparate
        case compressZipSeparate

        case encrypt7z
        case encryptZip
        case encrypt7zSeparate
        case encryptZipSeparate

        case customCompress
        case setPassword
        case open
    }

    /// 把路径数组编码为 URL 安全的 base64（无填充）。
    static func encodePaths(_ paths: [String]) -> String {
        guard let data = try? JSONEncoder().encode(paths) else { return "" }
        return data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func decodePaths(_ value: String) -> [String] {
        guard !value.isEmpty else { return [] }
        var b = value.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b.count % 4 != 0 { b += "=" }
        guard let data = Data(base64Encoded: b), let paths = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return paths
    }

    /// 生成回调 URL：`sevenzip://action/<action>?paths=<base64url>`。
    static func url(for action: Action, paths: [String]) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.path = "/" + action.rawValue
        components.queryItems = [URLQueryItem(name: "paths", value: encodePaths(paths))]
        return components.url
    }
}
