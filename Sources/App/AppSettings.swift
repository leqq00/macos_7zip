import Foundation

/// 应用设置（含解压/压缩密码本），保存在 ~/Library/Application Support/7ZipGUI/settings.json。
struct AppSettings: Codable {
    var openFolderAfterExtract: Bool = false
    var deleteArchiveAfterExtract: Bool = false
    var openFolderAfterCompress: Bool = false
    var addDateToArchiveName: Bool = false
    var excludeJunkWhenCompressing: Bool = true
    /// 压缩时排除的忽略文件模式（可自定义，递归匹配任意层级）。
    var compressExcludePatterns: [String] = CompressionExclusions.defaults
    var compressionThreads: Int = 0
    var autoTryPasswords: Bool = true
    var autoSavePasswords: Bool = true
    var defaultCompressionFormat: ArchiveFormat = .sevenZip
    var decompressPasswords: [String] = []
    var compressPasswords: [String] = []
    /// 「设置加密密码」保存的当前加密密码。
    var encryptPassword: String = ""
    /// 上次自定义压缩的参数。
    var lastCompressionOptions: CompressionOptions?
    /// 文件类型关联配置（后缀 + 是否关联）；为空表示尚未自定义，打开管理窗口时按系统当前状态初始化。
    var fileTypeAssociations: [FileTypeAssociation] = []
    /// 关联前各 UTI 的默认打开应用 bundle id，用于取消关联时恢复。
    var previousFileTypeHandlers: [String: String] = [:]

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        openFolderAfterExtract = try c.decodeIfPresent(Bool.self, forKey: .openFolderAfterExtract) ?? false
        deleteArchiveAfterExtract = try c.decodeIfPresent(Bool.self, forKey: .deleteArchiveAfterExtract) ?? false
        openFolderAfterCompress = try c.decodeIfPresent(Bool.self, forKey: .openFolderAfterCompress) ?? false
        addDateToArchiveName = try c.decodeIfPresent(Bool.self, forKey: .addDateToArchiveName) ?? false
        excludeJunkWhenCompressing = try c.decodeIfPresent(Bool.self, forKey: .excludeJunkWhenCompressing) ?? true
        compressExcludePatterns = try c.decodeIfPresent([String].self, forKey: .compressExcludePatterns) ?? CompressionExclusions.defaults
        compressionThreads = try c.decodeIfPresent(Int.self, forKey: .compressionThreads) ?? 0
        autoTryPasswords = try c.decodeIfPresent(Bool.self, forKey: .autoTryPasswords) ?? true
        autoSavePasswords = try c.decodeIfPresent(Bool.self, forKey: .autoSavePasswords) ?? true
        defaultCompressionFormat = try c.decodeIfPresent(ArchiveFormat.self, forKey: .defaultCompressionFormat) ?? .sevenZip
        decompressPasswords = try c.decodeIfPresent([String].self, forKey: .decompressPasswords) ?? []
        compressPasswords = try c.decodeIfPresent([String].self, forKey: .compressPasswords) ?? []
        encryptPassword = try c.decodeIfPresent(String.self, forKey: .encryptPassword) ?? ""
        var lastOptions = try c.decodeIfPresent(CompressionOptions.self, forKey: .lastCompressionOptions)
        // 旧版可能把上次压缩密码写进了 lastCompressionOptions，加载时清除，避免明文留存与对话框预填
        lastOptions?.password = ""
        lastCompressionOptions = lastOptions
        fileTypeAssociations = try c.decodeIfPresent([FileTypeAssociation].self, forKey: .fileTypeAssociations) ?? []
        previousFileTypeHandlers = try c.decodeIfPresent([String: String].self, forKey: .previousFileTypeHandlers) ?? [:]
    }
}

extension AppSettings {
    /// 以「上次压缩选项 + 通用设置」为公共默认值构造压缩参数，各压缩入口共用。
    /// 新增通用压缩设置时只需改这里，避免漏改某个入口。
    func defaultCompressionOptions() -> CompressionOptions {
        var options = lastCompressionOptions ?? CompressionOptions()
        options.threads = compressionThreads
        options.excludeJunk = excludeJunkWhenCompressing
        options.excludePatterns = compressExcludePatterns
        return options
    }
}

final class SettingsStore {
    static let shared = SettingsStore()
    static let didChangeNotification = Notification.Name("SettingsStoreDidChange")

    private(set) var settings: AppSettings
    private let fileURL: URL

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = support.appendingPathComponent("7ZipGUI", isDirectory: true)
        fileURL = dir.appendingPathComponent("settings.json")
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = decoded
        } else {
            settings = AppSettings()
        }
    }

    func update(_ mutate: (inout AppSettings) -> Void) {
        mutate(&settings)
        save()
        NotificationCenter.default.post(name: SettingsStore.didChangeNotification, object: nil)
    }

    private func save() {
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(settings) else { return }
        try? data.write(to: fileURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    /// 把密码加入解压密码本（去重）。
    func rememberDecompressPassword(_ password: String) {
        guard !password.isEmpty else { return }
        update { s in
            s.decompressPasswords.removeAll { $0 == password }
            s.decompressPasswords.insert(password, at: 0)
            if s.decompressPasswords.count > 50 { s.decompressPasswords = Array(s.decompressPasswords.prefix(50)) }
        }
    }

    /// 把密码加入压缩密码本（去重）。
    func rememberCompressPassword(_ password: String) {
        guard !password.isEmpty else { return }
        update { s in
            s.compressPasswords.removeAll { $0 == password }
            s.compressPasswords.insert(password, at: 0)
            if s.compressPasswords.count > 50 { s.compressPasswords = Array(s.compressPasswords.prefix(50)) }
        }
    }
}

extension Notification.Name {
    /// 压缩包内容或磁盘上的压缩包发生变化，打开的窗口需要刷新。
    static let archivesDidChange = Notification.Name("archivesDidChange")
}
