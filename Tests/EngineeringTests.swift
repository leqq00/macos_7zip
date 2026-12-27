import AppKit

/// 工程化回归测试：数据一致性、安全校验、设置持久化与 plist 一致性。
/// 与主功能自测同样编译进独立测试二进制，通过 `SelfTest` 的 check 闭包输出 PASS/FAIL。
@MainActor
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
                let zhPath = projectRoot.appendingPathComponent("Resources/zh-Hans.lproj/Localizable.strings")
                let enPath = projectRoot.appendingPathComponent("Resources/en.lproj/Localizable.strings")
                let enText = (try? String(contentsOf: enPath, encoding: .utf8)) ?? ""
                check(fm.fileExists(atPath: zhPath.path) && enText.contains("\"取消\" = \"Cancel\";")
                      && enText.contains("\"解压所选…\" = \"Extract Selected…\";"),
                      "本地化资源存在：zh-Hans 源语言 + en 核心翻译")
            } else {
                check(false, "无法读取项目 Resources/Info.plist（ZIP7_PROJECT_ROOT 未设置且 #filePath 不可用）")
            }

            // 6. ActionRouter 可注入确认器：确认流程不依赖真实弹窗
            let archiveSample = root.appendingPathComponent("sample.7z")
            try Data("x".utf8).write(to: archiveSample)
            let originalRouterDeps = ActionRouter.dependencies
            defer { ActionRouter.dependencies = originalRouterDeps }
            final class RouterProbe {
                var confirmCalls = 0
                var confirmResult = false
                var forwarded: [String] = []
                var alerts: [String] = []
            }
            let probe = RouterProbe()
            ActionRouter.dependencies = ActionRouter.Dependencies(
                confirm: { _, _, _, _ in probe.confirmCalls += 1; return probe.confirmResult },
                alert: { title, _ in probe.alerts.append(title) },
                quickCompress: { paths, format, level, encrypt, separate in
                    probe.forwarded.append("quick:\(format.rawValue):\(level):\(encrypt):\(separate):\(paths.map(\.lastPathComponent).joined(separator: ","))")
                },
                customCompress: { _ in probe.forwarded.append("custom") },
                setPassword: { probe.forwarded.append("setPassword") },
                open: { paths in probe.forwarded.append("open:\(paths.count)") },
                extractArchives: { urls, separate, delete in
                    probe.forwarded.append("extract:\(separate):\(delete):\(urls.count)")
                }
            )
            probe.confirmResult = false
            ActionRouter.handle(action: FinderProtocol.Action.quick7z.rawValue, paths: [archiveSample.path], viaURLScheme: true)
            check(probe.confirmCalls == 1 && probe.forwarded.isEmpty, "外部写操作：拒绝确认时不分发动作")
            probe.confirmResult = true
            ActionRouter.handle(action: FinderProtocol.Action.quick7z.rawValue, paths: [archiveSample.path], viaURLScheme: true)
            check(probe.confirmCalls == 2 && probe.forwarded == ["quick:7z:1:false:false:sample.7z"],
                  "外部写操作：确认后按动作参数分发（实际 \(probe.forwarded)）")
            probe.forwarded.removeAll()
            ActionRouter.handle(action: FinderProtocol.Action.extractHere.rawValue, paths: [archiveSample.path], viaURLScheme: true)
            check(probe.confirmCalls == 3 && probe.forwarded == ["extract:false:false:1"], "外部解压动作经确认后分发")
            probe.forwarded.removeAll()
            ActionRouter.handle(action: FinderProtocol.Action.extractHere.rawValue, paths: [archiveSample.path], viaURLScheme: false)
            check(probe.confirmCalls == 3 && probe.forwarded == ["extract:false:false:1"], "内部动作调用不弹外部确认")
            probe.forwarded.removeAll()
            ActionRouter.handle(action: FinderProtocol.Action.open.rawValue, paths: [archiveSample.path], viaURLScheme: true)
            check(probe.confirmCalls == 3 && probe.forwarded == ["open:1"], "只读打开动作不需要确认")
            probe.forwarded.removeAll()
            ActionRouter.handle(action: FinderProtocol.Action.quickZip.rawValue, paths: ["relative/file.zip", "/nonexistent-\(UUID().uuidString)"], viaURLScheme: true)
            check(probe.confirmCalls == 3 && probe.forwarded.isEmpty && probe.alerts.count == 1, "无效路径请求被拒绝且不弹确认")
            probe.forwarded.removeAll()
            ActionRouter.handle(action: FinderProtocol.Action.setPassword.rawValue, paths: [], viaURLScheme: true)
            check(probe.forwarded == ["setPassword"] && probe.confirmCalls == 3, "设置密码动作允许空路径且不走写操作确认")

            // 7. Workflow 密码分支：可注入引擎/密码本/弹窗；覆盖密码本命中、弹窗重试、取消
            let secretURL = root.appendingPathComponent("secret.7z")
            try Data("not-a-real-archive".utf8).write(to: secretURL)
            let dummyInfo = ArchiveInfo(url: secretURL, format: "7z", physicalSize: 1, roots: [], allNodes: [],
                                        fileCount: 0, folderCount: 0, junkCount: 0, totalSize: 0,
                                        hasEncryptedEntries: true, solid: false, method: "")
            let originalWorkflowDeps = Workflow.dependencies
            defer { Workflow.dependencies = originalWorkflowDeps }
            final class PasswordProbe: @unchecked Sendable {
                var attempts: [String?] = []
                var remembered: [String] = []
                var prompts: [String] = []
                var promptAnswers: [(String, Bool)] = []
                var candidates: [String] = []
            }
            let pwProbe = PasswordProbe()
            Workflow.dependencies = Workflow.Dependencies(
                list: { _, password, _ in
                    pwProbe.attempts.append(password)
                    if password == "good" { return dummyInfo }
                    throw SevenZipError.passwordRequired
                },
                test: { _, password in password == "good" },
                passwordCandidates: { pwProbe.candidates },
                autoSavePasswords: { true },
                promptPassword: { _, message in
                    pwProbe.prompts.append(message)
                    return pwProbe.promptAnswers.isEmpty ? nil : pwProbe.promptAnswers.removeFirst()
                },
                rememberPassword: { pwProbe.remembered.append($0) }
            )
            pwProbe.candidates = ["wrong", "good"]
            let bookResult = waitForMainActor { await Workflow.openArchiveResult(at: secretURL) }
            if case .success(let (info, pw)) = bookResult {
                check(info.format == "7z" && pw == "good", "Workflow 密码本命中：返回正确密码")
            } else {
                check(false, "Workflow 密码本命中失败：\(bookResult)")
            }
            check(pwProbe.attempts == [nil, "wrong", "good"] && pwProbe.prompts.isEmpty && pwProbe.remembered.isEmpty,
                  "Workflow 密码本按顺序尝试且成功时不弹窗（实际尝试 \(pwProbe.attempts)）")

            pwProbe.attempts.removeAll(); pwProbe.prompts.removeAll(); pwProbe.remembered.removeAll()
            pwProbe.candidates = []
            pwProbe.promptAnswers = [("bad", true), ("good", true)]
            let promptResult = waitForMainActor { await Workflow.openArchiveResult(at: secretURL) }
            if case .success(let (_, pw)) = promptResult {
                check(pw == "good", "Workflow 弹窗密码重试成功后返回密码")
            } else {
                check(false, "Workflow 弹窗密码重试失败：\(promptResult)")
            }
            check(pwProbe.attempts == [nil, "bad", "good"], "Workflow 弹窗密码按输入逐个校验（实际 \(pwProbe.attempts)）")
            check(pwProbe.prompts.count == 2 && pwProbe.prompts[1].contains("密码错误"), "Workflow 第二次弹窗提示密码错误")
            check(pwProbe.remembered == ["good"], "Workflow 勾选记住密码时保存正确密码")

            pwProbe.attempts.removeAll(); pwProbe.prompts.removeAll(); pwProbe.remembered.removeAll()
            pwProbe.candidates = ["wrong"]
            pwProbe.promptAnswers = []
            let cancelResult = waitForMainActor { await Workflow.openArchiveResult(at: secretURL) }
            if case .failure(let error) = cancelResult {
                check(Workflow.isCancelled(error), "Workflow 取消密码弹窗返回 cancelled")
            } else {
                check(false, "Workflow 取消密码弹窗应失败")
            }

            // 8. ListParser 条目数上限、分块解析与流式 list 进度
            let synthetic = "Type = zip\n--\n----------\nPath = a.txt\nSize = 1\n\nPath = b.txt\nSize = 2\n\n"
            var limitThrew = false
            do {
                _ = try SevenZip.shared.parseList(synthetic, archive: URL(fileURLWithPath: "/tmp/limit.zip"), maxEntries: 1)
            } catch { limitThrew = true }
            check(limitThrew, "ListParser 超过条目上限时拒绝解析")
            let parsedSynthetic = try SevenZip.shared.parseList(synthetic, archive: URL(fileURLWithPath: "/tmp/ok.zip"))
            check(parsedSynthetic.fileCount == 2 && parsedSynthetic.format == "zip"
                  && parsedSynthetic.allNodes.map(\.name) == ["a.txt", "b.txt"],
                  "ListParser 解析合成列表输出")
            // 流式分块：把一个 UTF-8 中文字节序列从中间切开，验证跨块缓冲
            var chunkParser = ListParser()
            let chunkText = "Type = zip\n--\n----------\nPath = 中文名.txt\nSize = 1\n\n"
            let bytes = Array(chunkText.utf8)
            let splitIndex = Array("Type = zip\n--\n----------\nPath = 中".utf8).count
            try chunkParser.feed(Data(bytes[..<splitIndex]))
            try chunkParser.feed(Data(bytes[splitIndex...]))
            let chunkInfo = try chunkParser.finish(archive: URL(fileURLWithPath: "/tmp/chunk.zip"))
            check(chunkInfo.fileCount == 1 && chunkInfo.allNodes.first?.name == "中文名.txt", "ListParser 支持任意分块（跨 UTF-8 字符边界）")

            let progressZip = root.appendingPathComponent("progress.zip")
            let progressSource = root.appendingPathComponent("progress.txt")
            try Data("hello".utf8).write(to: progressSource)
            var progressOpts = CompressionOptions()
            progressOpts.format = .zip
            progressOpts.level = 1
            progressOpts.excludeJunk = false
            try SevenZip.shared.add(archive: progressZip, sources: [progressSource], options: progressOpts)
            let reportedCounts = LockedBox<[Int]>([])
            let progressInfo = try SevenZip.shared.list(archive: progressZip, onProgress: { count in
                reportedCounts.withLock { $0.append(count) }
            })
            check(progressInfo.fileCount == 1 && reportedCounts.withLock { $0.last } == 1, "流式 list 通过 onProgress 报告条目数")

            // 9. OperationRunner 排队任务取消：取消后未开始的排队任务不再执行
            let started = DispatchSemaphore(value: 0)
            let gate = DispatchSemaphore(value: 0)
            final class RunProbe: @unchecked Sendable {
                private let lock = NSLock()
                private var _secondRan = false
                var secondRan: Bool {
                    get { lock.lock(); defer { lock.unlock() }; return _secondRan }
                    set { lock.lock(); _secondRan = newValue; lock.unlock() }
                }
            }
            let runProbe = RunProbe()
            OperationRunner.shared.enqueue(title: "first", totalBytes: 0, affectedArchive: nil, work: { _, _ in
                started.signal()
                gate.wait()
            }, onSuccess: {}, completion: nil)
            OperationRunner.shared.enqueue(title: "second", totalBytes: 0, affectedArchive: nil, work: { _, _ in
                runProbe.secondRan = true
            }, onSuccess: {}, completion: nil)
            _ = started.wait(timeout: .now() + 3)
            check(OperationRunner.shared.isRunning, "OperationRunner 运行/排队期间 isRunning 为 true")
            OperationRunner.shared.cancelActive()
            gate.signal()
            let runnerDeadline = Date().addingTimeInterval(3)
            while OperationRunner.shared.isRunning && Date() < runnerDeadline {
                RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
            }
            // 再让 worker 队列有一点时间执行（如果第二项被错误启动）
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.1))
            check(!runProbe.secondRan && !OperationRunner.shared.isRunning, "取消当前操作同时丢弃排队任务（第二项未执行）")

            // 10. 归档种类文本统一取自 FileTypeCatalog
            check(kindString(forName: "demo.7z", isDirectory: false) == FileTypeCatalog.title(for: "7z"),
                  "压缩包种类文本统一取自 FileTypeCatalog")
            check(kindString(forName: "demo.rar", isDirectory: false) == FileTypeCatalog.title(for: "rar"),
                  "RAR 种类文本一致")
        } catch {
            check(false, "工程回归测试异常：\(error.localizedDescription)")
        }
    }

    /// 在主线程 RunLoop 上等待一个 @MainActor 异步操作返回（测试专用）。
    private static func waitForMainActor<T>(_ operation: @escaping @MainActor () async -> T) -> T {
        var result: T?
        Task { @MainActor in result = await operation() }
        let deadline = Date().addingTimeInterval(5)
        while result == nil && Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
        return result!
    }
}
