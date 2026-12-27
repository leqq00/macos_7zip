import AppKit

/// 工程化回归测试：数据一致性、安全校验、设置持久化与 plist 一致性。
/// 与主功能自测同样编译进独立测试二进制，通过 `SelfTest` 的 check 闭包输出 PASS/FAIL。
enum EngineeringTests {
    static func run(check: (Bool, String) -> Void) {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("7zipgui-eng-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        do {
            try fm.createDirectory(at: root, withIntermediateDirectories: true)

            // 1. 压缩失败清理只删除目标与数字分卷，不误删同前缀用户文件
            let dir = root.appendingPathComponent("cleanup", isDirectory: true)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let report = dir.appendingPathComponent("report.zip")
            for name in ["report.zip.001", "report.zip.002", "report.zip.old", "report.zip.bak", "report.zip.notes.txt"] {
                try Data("x".utf8).write(to: dir.appendingPathComponent(name))
            }
            SevenZip.shared.cleanupFailedArchiveOutputs(archive: report, existed: false)
            check(!fm.fileExists(atPath: dir.appendingPathComponent("report.zip.001").path)
                  && !fm.fileExists(atPath: dir.appendingPathComponent("report.zip.002").path),
                  "失败清理：删除数字分卷 .001/.002")
            check(fm.fileExists(atPath: dir.appendingPathComponent("report.zip.old").path)
                  && fm.fileExists(atPath: dir.appendingPathComponent("report.zip.bak").path)
                  && fm.fileExists(atPath: dir.appendingPathComponent("report.zip.notes.txt").path),
                  "失败清理：保留同前缀无关用户文件（.old/.bak/.notes.txt）")
            try Data("keep".utf8).write(to: report)
            try Data("v".utf8).write(to: dir.appendingPathComponent("report.zip.001"))
            SevenZip.shared.cleanupFailedArchiveOutputs(archive: report, existed: true)
            check(fm.fileExists(atPath: report.path) && fm.fileExists(atPath: dir.appendingPathComponent("report.zip.001").path),
                  "失败清理：目标原先已存在时不做任何删除")
            check(SevenZip.isGeneratedVolumeFile("a.7z.001", archiveName: "a.7z")
                  && !SevenZip.isGeneratedVolumeFile("a.7z.old", archiveName: "a.7z"),
                  "分卷文件名判定只接受纯数字后缀")

            // 2. 设置持久化：防抖写入 / flush / 权限 / schemaVersion
            let settingsURL = root.appendingPathComponent("settings.json")
            let store = SettingsStore(fileURL: settingsURL)
            check(store.settings.schemaVersion == AppSettings.currentSchemaVersion, "设置默认含 schemaVersion")
            store.update { s in
                s.openFolderAfterExtract = true
                s.compressExcludePatterns = ["*.tmp", "node_modules"]
                s.encryptPassword = "secret"
            }
            check(store.settings.openFolderAfterExtract && store.settings.compressExcludePatterns == ["*.tmp", "node_modules"],
                  "设置更新后内存立即生效")
            store.flush()
            check(fm.fileExists(atPath: settingsURL.path), "flush 后设置文件写盘")
            let savedData = try Data(contentsOf: settingsURL)
            let decoded = try JSONDecoder().decode(AppSettings.self, from: savedData)
            check(decoded.openFolderAfterExtract && decoded.compressExcludePatterns == ["*.tmp", "node_modules"],
                  "设置写盘后可正确解码")
            let perms = (try fm.attributesOfItem(atPath: settingsURL.path)[.posixPermissions] as? NSNumber)?.intValue
            check(perms == 0o600, "设置文件权限为 0600（实际 \(perms.map { String($0, radix: 8) } ?? "nil")）")
            check(decoded.schemaVersion == AppSettings.currentSchemaVersion, "设置 JSON 保存 schemaVersion")

            // 3. 损坏设置：备份原文件、给出提示、默认值可用且下次保存不丢备份
            let corruptURL = root.appendingPathComponent("corrupt/settings.json")
            try fm.createDirectory(at: corruptURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("{ not valid json".utf8).write(to: corruptURL)
            let recovered = SettingsStore(fileURL: corruptURL)
            let warning = recovered.consumeLoadWarning()
            check(warning != nil, "设置损坏时产生启动警告")
            check(recovered.consumeLoadWarning() == nil, "启动警告只消费一次")
            let backups = ((try? fm.contentsOfDirectory(atPath: corruptURL.deletingLastPathComponent().path)) ?? [])
                .filter { $0.hasPrefix("settings.corrupt-") && $0.hasSuffix(".json") }
            check(backups.count == 1, "设置损坏时备份原文件（实际 \(backups.count) 个）")
            if let backup = backups.first {
                let backupText = try String(contentsOf: corruptURL.deletingLastPathComponent().appendingPathComponent(backup), encoding: .utf8)
                check(backupText == "{ not valid json", "备份文件保留原始损坏内容")
            }
            recovered.update { $0.autoTryPasswords = false }
            recovered.flush()
            let recoveredDecoded = try JSONDecoder().decode(AppSettings.self, from: Data(contentsOf: corruptURL))
            check(!recoveredDecoded.autoTryPasswords && recoveredDecoded.openFolderAfterExtract == false,
                  "损坏恢复后使用默认值并可继续保存")

            // 4. URL scheme 回调安全校验
            let existing = root.appendingPathComponent("exists.txt")
            try Data("ok".utf8).write(to: existing)
            let sanitized = ActionRouter.sanitizedPaths([
                "relative/path.txt", "/nonexistent/\(UUID().uuidString)", existing.path, existing.path + "/../exists.txt",
            ])
            check(sanitized.count == 1 && sanitized.first?.path == existing.path, "回调路径过滤相对路径、不存在路径并去重标准化")
            check([FinderProtocol.Action.extractHere, .extractHereDelete, .quick7z, .quickZip, .compress7z,
                   .encrypt7z, .extractSeparate, .compress7zSeparate].allSatisfy(ActionRouter.isMutating),
                  "URL 回调写操作全部需要确认")
            check(!ActionRouter.isMutating(.open) && !ActionRouter.isMutating(.customCompress) && !ActionRouter.isMutating(.setPassword),
                  "只读/对话框动作不触发写操作确认")
            check(ActionRouter.isMutating(.extractSeparateDelete) && ActionRouter.isMutating(.encryptZipSeparate),
                  "组合写操作同样标记为需要确认")

            // 5. 单一事实源：格式目录与 plist / 版本常量一致
            let projectRoot: URL
            if let envRoot = ProcessInfo.processInfo.environment["ZIP7_PROJECT_ROOT"], !envRoot.isEmpty {
                projectRoot = URL(fileURLWithPath: envRoot)
            } else {
                // #filePath：<repo>/Tests/EngineeringTests.swift → 上两级为项目根
                projectRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            }
            let infoURL = projectRoot.appendingPathComponent("Resources/Info.plist")
            if let infoData = try? Data(contentsOf: infoURL),
               let info = try PropertyListSerialization.propertyList(from: infoData, format: nil) as? [String: Any] {
                let docTypes = info["CFBundleDocumentTypes"] as? [[String: Any]] ?? []
                let plistExts = Set((docTypes.first?["CFBundleTypeExtensions"] as? [String] ?? []).map { $0.lowercased() })
                check(plistExts == FileTypeCatalog.builtinSet,
                      "Info.plist 文档类型后缀与 FileTypeCatalog 单一事实源一致（plist \(plistExts.count) / catalog \(FileTypeCatalog.builtinSet.count)）")
                check(FileTypeCatalog.builtinExtensions == ArchiveNaming.archiveExtensionOrder,
                      "FileTypeCatalog 内置顺序来自 ArchiveNaming.archiveExtensionOrder")
                let mainVersion = info["CFBundleShortVersionString"] as? String
                let engineVersion = info["ZIP7EngineVersion"] as? String
                check(mainVersion == BuildInfo.version, "BuildInfo.version 来自 Info.plist")
                check(engineVersion == BuildInfo.engineVersion, "BuildInfo.engineVersion 来自 Info.plist")
                for plistPath in ["Sources/FinderExtension/Info.plist", "Sources/QuickLookExtension/Info.plist"] {
                    let data = try Data(contentsOf: projectRoot.appendingPathComponent(plistPath))
                    let dict = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
                    check(dict?["CFBundleShortVersionString"] as? String == mainVersion, "\(plistPath) 版本与主 Info.plist 一致")
                }
                let quickLookData = try Data(contentsOf: projectRoot.appendingPathComponent("Sources/QuickLookExtension/Info.plist"))
                let quickLook = try PropertyListSerialization.propertyList(from: quickLookData, format: nil) as? [String: Any]
                let qlTypes = (quickLook?["NSExtension"] as? [String: Any])?["NSExtensionAttributes"] as? [String: Any]
                let qlContentTypes = qlTypes?["QLSupportedContentTypes"] as? [String] ?? []
                check(qlContentTypes.contains("org.7-zip.7-zip-archive") && qlContentTypes.contains("public.zip-archive"),
                      "QuickLook 扩展声明支持内置主要压缩包 UTI")
            } else {
                check(false, "无法读取项目 Resources/Info.plist（ZIP7_PROJECT_ROOT 未设置且 #filePath 不可用）")
            }

            // 6. 归档种类文本统一取自 FileTypeCatalog
            check(kindString(forName: "demo.7z", isDirectory: false) == FileTypeCatalog.title(for: "7z"),
                  "压缩包种类文本统一取自 FileTypeCatalog")
            check(kindString(forName: "demo.rar", isDirectory: false) == FileTypeCatalog.title(for: "rar"),
                  "RAR 种类文本一致")
        } catch {
            check(false, "工程回归测试异常：\(error.localizedDescription)")
        }
    }
}
