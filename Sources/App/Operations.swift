import AppKit

/// 压缩/解压任务调度器（主 Actor 隔离）。
/// - 任务串行执行：`active` 运行，`pending` 排队；
/// - 取消当前操作时终止当前 7zz 进程，并丢弃尚未开始的排队任务（不再触发它们的完成回调，避免继续链式排队）；
/// - 真实的子进程执行在串行 worker 队列，进度与收尾通过 `Task { @MainActor }` 回到主线程。
@MainActor
final class OperationRunner {
    static let shared = OperationRunner()

    private let panel = ProgressPanelController()
    private let worker = DispatchQueue(label: "7zipgui.operations", qos: .userInitiated)
    private var pending: [OperationRequest] = []
    private var active: OperationRequest?
    private var escMonitor: Any?

    /// 线程安全的取消令牌：关联当前 7zz 进程；取消后新注册的进程立即被终止。
    final class OperationToken: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false
        private var process: Process?

        var isCancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelled
        }

        func setProcess(_ p: Process) {
            lock.lock()
            if cancelled {
                lock.unlock()
                if p.isRunning { p.terminate() }
                return
            }
            process = p
            lock.unlock()
        }

        func clearProcess() {
            lock.lock()
            process = nil
            lock.unlock()
        }

        func cancel() {
            lock.lock()
            cancelled = true
            let p = process
            process = nil
            lock.unlock()
            if let p, p.isRunning { p.terminate() }
        }
    }

    /// 跨并发边界传递的任务描述：闭包只在主线程创建与收尾，`work` 只在串行 worker 执行。
    final class OperationRequest: @unchecked Sendable {
        let title: String
        let totalBytes: Int64
        let affectedArchive: URL?
        let token = OperationToken()
        let work: (ProgressReporter, @escaping (Process) -> Void) throws -> Void
        let onSuccess: () -> Void
        let completion: ((Result<Void, Error>) -> Void)?

        init(title: String, totalBytes: Int64, affectedArchive: URL?,
             work: @escaping (ProgressReporter, @escaping (Process) -> Void) throws -> Void,
             onSuccess: @escaping () -> Void,
             completion: ((Result<Void, Error>) -> Void)?) {
            self.title = title
            self.totalBytes = totalBytes
            self.affectedArchive = affectedArchive
            self.work = work
            self.onSuccess = onSuccess
            self.completion = completion
        }
    }

    /// 进度节流器：可在 7zz 输出读取线程调用；只用锁同步节流状态，UI 更新经 `Task { @MainActor }`。
    final class ProgressReporter: @unchecked Sendable {
        private let panel: ProgressPanelController
        private let total: Int64
        private let start = Date()
        private let lock = NSLock()
        private var lastPost = Date.distantPast
        private var lastPercent: Double = -1

        init(panel: ProgressPanelController, total: Int64) {
            self.panel = panel
            self.total = total
        }

        func report(_ update: ProgressUpdate) {
            guard let pct = update.percent else { return }
            let now = Date()
            lock.lock()
            let isFinal = pct >= 100 && lastPercent < 100
            // 统一按 80ms 节流；仅 100% 完成帧额外放行一次，避免 99.5% 附近高频刷新主线程。
            if now.timeIntervalSince(lastPost) < 0.08 && !isFinal {
                lock.unlock()
                return
            }
            lastPost = now
            lastPercent = pct
            lock.unlock()
            let elapsed = now.timeIntervalSince(start)
            var detail: String
            if total > 0 {
                let processed = Int64(Double(total) * pct / 100.0)
                detail = "\(formatBytes(processed))/\(formatBytes(total))"
                if pct > 0.5 && pct < 99.5 {
                    let remaining = elapsed * (100.0 - pct) / pct
                    detail += L(" · 大约 %@", String(describing: formatRemaining(remaining)))
                } else if pct >= 99.5 {
                    detail += L(" · 即将完成")
                }
            } else {
                detail = L("已完成 %@%%", String(describing: Int(pct)))
            }
            Task { @MainActor [panel] in
                panel.update(percent: pct, detail: detail)
            }
        }
    }

    init() {
        panel.onCancel = { [weak self] in
            MainActor.assumeIsolated { self?.cancelActive() }
        }
        // 主窗口为焦点窗口时 Esc 也能取消当前操作（对话框 / 模态面板的 Esc 不拦截）
        let handler: @MainActor (NSEvent) -> NSEvent? = { [weak self] event in
            guard let self else { return event }
            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard event.keyCode == 53, mods.isEmpty else { return event }
            if NSApp.modalWindow != nil || NSApp.keyWindow?.sheetParent != nil { return event }
            guard WindowManager.shared.keyArchiveController != nil || NSApp.keyWindow == nil else { return event }
            guard self.isRunning else { return event }
            self.cancelActive()
            return nil
        }
        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown,
                                                      handler: { handler($0) })
    }

    /// 是否有任务正在运行或排队（主线程菜单验证使用）。
    var isRunning: Bool { active != nil || !pending.isEmpty }

    /// 取消当前操作并丢弃尚未开始的排队任务。
    func cancelActive() {
        pending.removeAll()
        if let active {
            active.token.cancel()
        } else {
            panel.hide()
        }
    }

    func enqueue(title: String, totalBytes: Int64, affectedArchive: URL?,
                         work: @escaping (ProgressReporter, @escaping (Process) -> Void) throws -> Void,
                         onSuccess: @escaping () -> Void,
                         completion: ((Result<Void, Error>) -> Void)?) {
        pending.append(OperationRequest(title: title, totalBytes: totalBytes, affectedArchive: affectedArchive,
                                        work: work, onSuccess: onSuccess, completion: completion))
        if active == nil { startNext() }
    }

    private func startNext() {
        guard active == nil, !pending.isEmpty else { return }
        let request = pending.removeFirst()
        active = request
        panel.show(title: request.title)
        let reporter = ProgressReporter(panel: panel, total: request.totalBytes)
        worker.async { [weak self] in
            let register: (Process) -> Void = { p in request.token.setProcess(p) }
            var result: Result<Void, Error>
            if request.token.isCancelled {
                result = .failure(SevenZipError.cancelled)
            } else {
                do {
                    try request.work(reporter, register)
                    result = .success(())
                } catch {
                    result = .failure(error)
                }
            }
            request.token.clearProcess()
            if request.token.isCancelled, case .success = result {
                result = .failure(SevenZipError.cancelled)
            }
            Task { @MainActor [weak self] in
                self?.finish(request, result: result)
            }
        }
    }

    private func finish(_ request: OperationRequest, result rawResult: Result<Void, Error>) {
        active = nil
        var result = rawResult
        if request.token.isCancelled, case .success = result {
            result = .failure(SevenZipError.cancelled)
        }
        switch result {
        case .success:
            request.onSuccess()
            if let affected = request.affectedArchive {
                NotificationCenter.default.post(name: .archivesDidChange, object: affected)
            }
        case .failure:
            break
        }
        request.completion?(result)
        // completion 可能同步启动下一个任务（例如「分别打包」链式回调）；此时 active 已非 nil，不能再隐藏面板。
        if active == nil {
            if !pending.isEmpty {
                startNext()
            } else {
                panel.hide()
            }
        }
    }

    func extract(archive: URL, entries: [String]?, destination: URL, overwrite: OverwriteMode, password: String?,
                 title: String, totalBytes: Int64, deleteArchive: Bool, openFolder: Bool,
                 completion: ((Result<Void, Error>) -> Void)? = nil) {
        enqueue(title: title, totalBytes: totalBytes, affectedArchive: deleteArchive ? archive : nil, work: { reporter, register in
            try SevenZip.shared.extract(archive: archive, entries: entries, to: destination, password: password,
                                        overwrite: overwrite, onProgress: { reporter.report($0) }, register: register)
            // 删除原压缩包放到后台队列执行，避免大文件/网络卷场景阻塞主线程。
            if deleteArchive { try? FileManager.default.removeItem(at: archive) }
        }, onSuccess: {
            if openFolder { NSWorkspace.shared.open(destination) }
        }, completion: completion)
    }

    func compress(archive: URL, sources: [URL], options: CompressionOptions, title: String, totalBytes: Int64,
                  deleteOriginals: Bool, openFolder: Bool, completion: ((Result<Void, Error>) -> Void)? = nil) {
        enqueue(title: title, totalBytes: totalBytes, affectedArchive: archive, work: { reporter, register in
            try SevenZip.shared.add(archive: archive, sources: sources, options: options,
                                    onProgress: { reporter.report($0) }, register: register)
            if deleteOriginals {
                // 防御性过滤：绝不删除包含刚生成压缩包的源目录，也绝不删除与压缩包同路径的源；
                // 批量删除在后台队列执行，避免主线程卡顿。
                for s in sources where !CompressionTargetCheck.sourceContainsTarget(source: s, target: archive) {
                    try? FileManager.default.removeItem(at: s)
                }
            }
        }, onSuccess: {
            if openFolder { NSWorkspace.shared.open(archive.deletingLastPathComponent()) }
        }, completion: completion)
    }
}

/// 高层业务流程（密码解析、对话框、进度面板的组合），主 Actor 隔离。
/// 通过 `dependencies` 可注入 7zz 列表/校验与密码交互，便于自动化测试密码候选与弹窗重试分支。
@MainActor
enum Workflow {
    struct Dependencies {
        var list: @Sendable (URL, String?, (@Sendable (Int) -> Void)?) throws -> ArchiveInfo
        var test: @Sendable (URL, String?) -> Bool
        var passwordCandidates: () -> [String]
        var autoSavePasswords: () -> Bool
        var promptPassword: (String, String) -> (password: String, remember: Bool)?
        var rememberPassword: (String) -> Void
    }

    static var dependencies = Dependencies(
        list: { archive, password, onProgress in
            try SevenZip.shared.list(archive: archive, password: password, onProgress: onProgress)
        },
        test: { archive, password in SevenZip.shared.test(archive: archive, password: password) },
        passwordCandidates: {
            let settings = SettingsStore.shared.settings
            return settings.autoTryPasswords ? settings.decompressPasswords : []
        },
        autoSavePasswords: { SettingsStore.shared.settings.autoSavePasswords },
        promptPassword: { title, message in
            Dialogs.promptPassword(title: title, message: message, initial: "", showRemember: true, remember: true)
        },
        rememberPassword: { SettingsStore.shared.rememberDecompressPassword($0) }
    )

    static func resetDependencies() {
        dependencies = Dependencies(
            list: { archive, password, onProgress in
                try SevenZip.shared.list(archive: archive, password: password, onProgress: onProgress)
            },
            test: { archive, password in SevenZip.shared.test(archive: archive, password: password) },
            passwordCandidates: {
                let settings = SettingsStore.shared.settings
                return settings.autoTryPasswords ? settings.decompressPasswords : []
            },
            autoSavePasswords: { SettingsStore.shared.settings.autoSavePasswords },
            promptPassword: { title, message in
                Dialogs.promptPassword(title: title, message: message, initial: "", showRemember: true, remember: true)
            },
            rememberPassword: { SettingsStore.shared.rememberDecompressPassword($0) }
        )
    }

    private static var sheetKey: UInt8 = 0

    nonisolated static func isCancelled(_ error: Error) -> Bool {
        if case SevenZipError.cancelled = error { return true }
        return false
    }

    nonisolated static func totalSize(of urls: [URL]) -> Int64 {
        let fm = FileManager.default
        var total: Int64 = 0
        for url in urls {
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
            if values?.isDirectory == true {
                if let en = fm.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]) {
                    for case let f as URL in en {
                        if let v = try? f.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]), v.isRegularFile == true {
                            total += Int64(v.fileSize ?? 0)
                        }
                    }
                }
            } else {
                total += Int64(values?.fileSize ?? 0)
            }
        }
        return total
    }

    // MARK: - 密码交互（async/await 结构化流程）

    /// 反复弹窗要求输入密码，直到 `verify` 通过或用户取消；校验在后台队列执行。
    private static func promptValidPassword<Value: Sendable>(archive: URL, title: String,
                                                   verify: @escaping (String) async -> Result<Value, Error>) async -> Result<(Value, String), Error> {
        var wrong = false
        while true {
            let message = wrong ? L("密码错误，请重新输入。") : L("「%@」已加密，请输入密码。", String(describing: archive.lastPathComponent))
            guard let entered = dependencies.promptPassword(title, message) else {
                return .failure(SevenZipError.cancelled)
            }
            let result = await verify(entered.password)
            switch result {
            case .success(let value):
                if entered.remember && dependencies.autoSavePasswords() {
                    dependencies.rememberPassword(entered.password)
                }
                return .success((value, entered.password))
            case .failure(SevenZipError.passwordRequired):
                wrong = true
            case .failure(let error):
                return .failure(error)
            }
        }
    }

    /// 统一密码流程：先在后台逐个校验密码本候选，全部失败再弹窗循环校验。
    private static func findPasswordOrPrompt<Value: Sendable>(archive: URL, title: String, candidates: [String],
                                                    verify: @escaping (String) async -> Result<Value, Error>) async -> Result<(Value, String), Error> {
        for pw in candidates {
            if case .success(let value) = await verify(pw) {
                return .success((value, pw))
            }
        }
        return await promptValidPassword(archive: archive, title: title, verify: verify)
    }

    // MARK: - 打开压缩包（含密码）

    static func openArchive(at url: URL, window: NSWindow?, onProgress: (@Sendable (Int) -> Void)? = nil,
                            completion: @escaping (Result<(ArchiveInfo, String?), Error>) -> Void) {
        Task { @MainActor in
            let result = await openArchiveResult(at: url, onProgress: onProgress)
            completion(result)
        }
    }

    /// async 版本：供打开压缩包流程与自动化测试直接 await。
    static func openArchiveResult(at url: URL, onProgress: (@Sendable (Int) -> Void)? = nil) async -> Result<(ArchiveInfo, String?), Error> {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .failure(SevenZipError.failed(code: -1, message: L("文件不存在：%@", String(describing: url.path))))
        }
        let list = dependencies.list
        let initial = await runInBackgroundResult { try list(url, nil, onProgress) }
        switch initial {
        case .success(let info):
            return .success((info, nil))
        case .failure(let error):
            guard case SevenZipError.passwordRequired = error else { return .failure(error) }
            let candidates = dependencies.passwordCandidates()
            let passwordResult = await findPasswordOrPrompt(archive: url, title: L("请输入压缩文件的密码"), candidates: candidates) { password in
                await runInBackgroundResult { try list(url, password, onProgress) }
            }
            switch passwordResult {
            case .success(let (info, pw)): return .success((info, pw))
            case .failure(let error): return .failure(error)
            }
        }
    }

    // MARK: - 解压

    /// 弹出解压对话框，确认后执行解压。
    static func showExtractDialog(archive: URL, info: ArchiveInfo?, entries: [String]?, title: String,
                                  window: NSWindow?, knownPassword: String?, onPasswordFound: @escaping (String) -> Void) {
        guard let window else { return }
        let controller = ExtractSheetController(archiveURL: archive, title: title, settings: SettingsStore.shared.settings)
        objc_setAssociatedObject(window, &sheetKey, controller, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        window.beginSheet(controller.window) { response in
            objc_setAssociatedObject(window, &sheetKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            guard response == .OK, let result = controller.result else { return }
            extract(archive: archive, info: info, entries: entries, destination: result.destination,
                    overwrite: result.overwrite, knownPassword: knownPassword,
                    deleteArchive: result.deleteArchive, openFolder: result.openFolder,
                    window: window, onPasswordFound: onPasswordFound)
        }
    }

    /// 仅当所选条目本身（或所选目录的后代）包含加密内容时才需要密码。
    /// 混合加密的 zip 中解压未加密文件时不再被要求输入密码。
    nonisolated static func selectionNeedsPassword(info: ArchiveInfo, entries: [String]?) -> Bool {
        guard info.hasEncryptedEntries else { return false }
        guard let entries, !entries.isEmpty else { return true }
        return info.allNodes.contains { node in
            guard node.isEncrypted else { return false }
            return entries.contains { entry in node.path == entry || node.path.hasPrefix(entry + "/") }
        }
    }

    static func extract(archive: URL, info: ArchiveInfo?, entries: [String]?, destination: URL, overwrite: OverwriteMode,
                        knownPassword: String?, deleteArchive: Bool, openFolder: Bool, window: NSWindow?,
                        onPasswordFound: ((String) -> Void)? = nil,
                        completion: ((Result<Void, Error>) -> Void)? = nil) {
        let proceed: (String?) -> Void = { password in
            if let password, password != knownPassword { onPasswordFound?(password) }
            let title: String
            if let entries, !entries.isEmpty {
                title = entries.count == 1 ? L("正在解压「%@」", String(describing: (entries[0] as NSString).lastPathComponent)) : L("正在解压 %@ 个项目", String(describing: entries.count))
            } else {
                title = L("正在解压「%@」", String(describing: archive.lastPathComponent))
            }
            var total: Int64 = 0
            if let info {
                if let entries, !entries.isEmpty {
                    let set = Set(entries)
                    total = info.allNodes.filter { set.contains($0.path) && !$0.isDirectory }.reduce(0) { $0 + $1.size }
                } else {
                    total = info.totalSize
                }
            }
            OperationRunner.shared.extract(archive: archive, entries: entries, destination: destination, overwrite: overwrite,
                                           password: password, title: title, totalBytes: total, deleteArchive: deleteArchive,
                                           openFolder: openFolder) { result in
                if case .failure(let error) = result, !isCancelled(error) {
                    // 这里保持同步弹窗：completion 会驱动 Finder 队列继续处理下一个压缩包，需等用户确认错误后再继续
                    Dialogs.alert(L("解压失败"), message: error.localizedDescription)
                }
                completion?(result)
            }
        }
        let needsPassword = info.map { selectionNeedsPassword(info: $0, entries: entries) } ?? false
        guard needsPassword else { proceed(nil); return }
        if let knownPassword, !knownPassword.isEmpty { proceed(knownPassword); return }
        Task { @MainActor in
            let candidates = dependencies.passwordCandidates()
            let test = dependencies.test
            let result = await findPasswordOrPrompt(archive: archive, title: L("请输入压缩文件的密码"), candidates: candidates) { password in
                await runInBackgroundResult { () -> Result<Void, Error> in
                    if test(archive, password) { return .success(()) }
                    return .failure(SevenZipError.passwordRequired)
                }
            }
            switch result {
            case .success(let (_, password)): proceed(password)
            case .failure(let error): completion?(.failure(error))
            }
        }
    }

    // MARK: - 压缩

    static func compress(archive: URL, sources: [URL], options: CompressionOptions, deleteOriginals: Bool,
                         openFolder: Bool, completion: ((Result<Void, Error>) -> Void)? = nil) {
        let total = totalSize(of: sources)
        let title: String
        if sources.count == 1, let first = sources.first {
            title = L("正在压缩「%@」成「%@」", String(describing: first.lastPathComponent), String(describing: archive.lastPathComponent))
        } else {
            title = L("正在压缩 %@ 个项目成「%@」", String(describing: sources.count), String(describing: archive.lastPathComponent))
        }
        OperationRunner.shared.compress(archive: archive, sources: sources, options: options, title: title,
                                        totalBytes: total, deleteOriginals: deleteOriginals, openFolder: openFolder) { result in
            if case .failure(let error) = result, !isCancelled(error) {
                Dialogs.alert(L("压缩失败"), message: error.localizedDescription)
            }
            completion?(result)
        }
    }

    /// 弹出「自定义压缩」对话框。
    static func showCompressDialog(sources: [URL], window: NSWindow?, suggestedName: String? = nil,
                                   suggestedDir: URL? = nil, completion: ((CompressDialogResult?) -> Void)? = nil) {
        guard let window else { return }
        let controller = CompressSheetController(sources: sources, settings: SettingsStore.shared.settings,
                                                 suggestedName: suggestedName, suggestedDir: suggestedDir)
        objc_setAssociatedObject(window, &sheetKey, controller, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        window.beginSheet(controller.window) { response in
            let result = response == .OK ? controller.result : nil
            objc_setAssociatedObject(window, &sheetKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            guard let result else {
                completion?(nil)
                return
            }
            compress(archive: result.archiveURL, sources: sources, options: result.options,
                     deleteOriginals: result.deleteOriginals, openFolder: result.openFolder) { _ in
                completion?(result)
            }
        }
    }

    /// Finder 右键 / 快速动作：压缩为 7z / zip（可加密、可单独打包）。
    static func quickCompress(paths: [URL], format: ArchiveFormat, level: Int, encrypt: Bool, separate: Bool) {
        guard !paths.isEmpty else { return }
        let settings = SettingsStore.shared.settings
        var options = settings.defaultCompressionOptions()
        options.format = format
        options.level = level
        options.solid = true
        options.volumeSize = ""
        options.encryptNames = false
        if encrypt {
            var pw = settings.encryptPassword
            if pw.isEmpty {
                guard let entered = Dialogs.promptPassword(title: L("设置加密密码"), message: L("请输入用于加密压缩的密码。"),
                                                           initial: "", showRemember: true, remember: true), !entered.password.isEmpty else { return }
                pw = entered.password
                SettingsStore.shared.update { $0.encryptPassword = pw }
                if entered.remember { SettingsStore.shared.rememberCompressPassword(pw) }
            }
            options.password = pw
        } else {
            options.password = ""
        }

        if separate {
            var queue = paths
            func next() {
                guard !queue.isEmpty else { return }
                let item = queue.removeFirst()
                let base = ArchiveNaming.baseName(for: item)
                let target = ArchiveNaming.uniqueFileURL(for: item.deletingLastPathComponent().appendingPathComponent("\(base).\(format.fileExtension)"))
                compress(archive: target, sources: [item], options: options, deleteOriginals: false,
                         openFolder: settings.openFolderAfterCompress) { _ in next() }
            }
            next()
        } else {
            let dir = paths[0].deletingLastPathComponent()
            let target = ArchiveNaming.uniqueFileURL(for: dir.appendingPathComponent(L("归档.%@", String(describing: format.fileExtension))))
            compress(archive: target, sources: paths, options: options, deleteOriginals: false,
                     openFolder: settings.openFolderAfterCompress)
        }
    }
}
