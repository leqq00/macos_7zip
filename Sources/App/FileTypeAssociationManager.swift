import AppKit
import CoreServices
import UniformTypeIdentifiers

/// 系统文件关联（LaunchServices）读写与批量应用。
@MainActor
enum FileTypeAssociationManager {
    static let bundleID = Bundle.main.bundleIdentifier ?? "com.zl.7zipgui"
    static var appURL: URL { Bundle.main.bundleURL }

    static func defaultHandler(forUTI uti: String) -> String? {
        LSCopyDefaultRoleHandlerForContentType(uti as CFString, .all)?.takeRetainedValue() as String?
    }

    /// 当前默认打开某后缀的应用显示名（本应用显示 "7-Zip GUI"，无则 "无"）。
    static func currentHandlerName(for ext: String) -> String {
        guard let ut = FileTypeCatalog.contentType(for: ext) else { return L("未知") }
        return handlerName(forUTI: ut.identifier)
    }

    /// 已知 UTI 时直接查询显示名，避免列表渲染重复做后缀→UTI 转换与 LaunchServices 查询。
    static func handlerName(forUTI uti: String) -> String {
        guard let bid = defaultHandler(forUTI: uti) else { return L("无") }
        if bid == bundleID { return "7-Zip GUI" }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
            let name = (Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                ?? (Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleName") as? String)
                ?? url.deletingPathExtension().lastPathComponent
            return name
        }
        return bid
    }

    static func currentHandler(for ext: String) -> String? {
        guard let ut = FileTypeCatalog.contentType(for: ext) else { return nil }
        return defaultHandler(forUTI: ut.identifier)
    }

    /// 把某后缀的默认打开方式设为本应用。
    @MainActor
    static func associate(ext: String) async -> Bool {
        guard let ut = FileTypeCatalog.contentType(for: ext) else { return false }
        do {
            try await NSWorkspace.shared.setDefaultApplication(at: appURL, toOpen: ut)
            return true
        } catch {
            return false
        }
    }

    /// 取消关联：仅当当前默认是本应用时，尝试恢复为记录的旧应用或其他候选应用。
    /// 返回 true 表示当前已不再由本应用默认打开（含本来就不是本应用的情况）。
    @MainActor
    static func disassociate(ext: String, previousHandler: String?) async -> Bool {
        guard let ut = FileTypeCatalog.contentType(for: ext) else { return true }
        guard defaultHandler(forUTI: ut.identifier) == bundleID else { return true }
        var candidates: [String] = []
        if let prev = previousHandler, !prev.isEmpty, prev != bundleID { candidates.append(prev) }
        let all = LSCopyAllRoleHandlersForContentType(ut.identifier as CFString, .all)?.takeRetainedValue() as? [String] ?? []
        for h in all where h != bundleID && !candidates.contains(h) { candidates.append(h) }
        for bid in candidates {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) else { continue }
            do {
                try await NSWorkspace.shared.setDefaultApplication(at: url, toOpen: ut)
                return true
            } catch {
                continue
            }
        }
        return false
    }

    /// 把配置中的后缀同步给 ArchiveNaming，使拖放/最近打开等主应用判定识别自定义后缀。
    static func syncArchiveExtensions() {
        let exts = SettingsStore.shared.settings.fileTypeAssociations.map(\.ext)
        ArchiveNaming.extraArchiveExtensions = Set(exts)
    }
}
