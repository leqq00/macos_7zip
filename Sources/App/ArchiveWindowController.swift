import AppKit

/// 主窗口：归档浏览器（对应 FastZip 主界面）。
final class ArchiveWindowController: NSWindowController, NSWindowDelegate, NSOutlineViewDataSource, NSOutlineViewDelegate,
    NSMenuDelegate, NSCollectionViewDataSource, NSCollectionViewDelegate {

    var archiveURL: URL?
    var archiveInfo: ArchiveInfo?
    var archivePassword: String?
    var loadingArchive = false

    private(set) var filter: ArchiveFilter = .all
    private(set) var sortColumn = "name"
    private(set) var sortAscending = true
    private var displayRoots: [DisplayNode] = []
    private var gridItems: [ArchiveNode] = []
    private var expandedPaths: Set<String> = []
    private var previewShown = true
    private var previewGeneration = 0
    private var didSetInitialSplit = false
    private var viewMode: ViewMode = .list
    private var observers: [NSObjectProtocol] = []

    enum ViewMode { case list, grid }

    let rootView = RootDropView(frame: NSRect(x: 0, y: 0, width: 1080, height: 700))
    private let backgroundEffect = NSVisualEffectView()
    private let headerEffect = NSVisualEffectView()
    let toolbarView = ToolbarView()
    let outlineView = ArchiveOutlineView()
    private let outlineScroll = NSScrollView()
    private let gridScroll = NSScrollView()
    private let gridView = ArchiveCollectionView()
    private let contentContainer = NSView()
    private let contentArea = NSView()
    private let divider = SplitDividerView()
    private var previewWidthConstraint: NSLayoutConstraint?
    private var dividerWidthConstraint: NSLayoutConstraint?
    private var savedPreviewWidth: CGFloat = 360
    let previewPane = PreviewPaneView()
    private let statusBar = NSView()
    private let statusSeparator = NSBox()
    private let statusLabel = NSTextField(labelWithString: "")
    let welcomeView = WelcomeView()

    init() {
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 700),
                           styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                           backing: .buffered, defer: false)
        win.title = "7-Zip GUI"
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        win.minSize = NSSize(width: 860, height: 540)
        win.center()
        super.init(window: win)
        win.delegate = self
        setupUI()
        observers.append(NotificationCenter.default.addObserver(forName: .archivesDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.handleArchivesDidChange()
        })
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        for o in observers { NotificationCenter.default.removeObserver(o) }
    }

    // MARK: - 界面搭建

    private func setupUI() {
        guard let win = window else { return }
        win.contentView = rootView

        backgroundEffect.material = .underWindowBackground
        backgroundEffect.blendingMode = .behindWindow
        backgroundEffect.state = .active
        rootView.wantsLayer = true
        rootView.addSubview(backgroundEffect)

        headerEffect.material = .headerView
        headerEffect.blendingMode = .withinWindow
        headerEffect.state = .active
        rootView.addSubview(headerEffect)
        rootView.addSubview(toolbarView)

        // 内容区：左侧列表/网格 + 可拖动分隔条 + 右侧预览
        contentArea.translatesAutoresizingMaskIntoConstraints = false
        rootView.addSubview(contentArea)

        contentContainer.translatesAutoresizingMaskIntoConstraints = false
        contentContainer.addSubview(outlineScroll)
        contentContainer.addSubview(gridScroll)
        outlineScroll.frame = contentContainer.bounds
        outlineScroll.autoresizingMask = [.width, .height]
        gridScroll.frame = contentContainer.bounds
        gridScroll.autoresizingMask = [.width, .height]
        gridScroll.isHidden = true

        divider.translatesAutoresizingMaskIntoConstraints = false
        previewPane.translatesAutoresizingMaskIntoConstraints = false

        contentArea.addSubview(contentContainer)
        contentArea.addSubview(divider)
        contentArea.addSubview(previewPane)

        rootView.addSubview(welcomeView)

        statusBar.translatesAutoresizingMaskIntoConstraints = false
        rootView.addSubview(statusBar)

        for v: NSView in [backgroundEffect, headerEffect, toolbarView, welcomeView, statusBar, contentArea] {
            v.translatesAutoresizingMaskIntoConstraints = false
        }

        let previewWidth = previewPane.widthAnchor.constraint(equalToConstant: savedPreviewWidth)
        previewWidth.priority = .init(999)
        previewWidthConstraint = previewWidth
        let dividerWidth = divider.widthAnchor.constraint(equalToConstant: 5)
        dividerWidthConstraint = dividerWidth

        statusSeparator.boxType = .separator
        statusSeparator.translatesAutoresizingMaskIntoConstraints = false
        statusBar.addSubview(statusSeparator)
        statusLabel.font = NSFont.systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.alignment = .center
        statusLabel.lineBreakMode = .byTruncatingMiddle
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusBar.addSubview(statusLabel)

        NSLayoutConstraint.activate([
            backgroundEffect.topAnchor.constraint(equalTo: rootView.topAnchor),
            backgroundEffect.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),
            backgroundEffect.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            backgroundEffect.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),

            headerEffect.topAnchor.constraint(equalTo: rootView.topAnchor),
            headerEffect.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            headerEffect.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            headerEffect.heightAnchor.constraint(equalToConstant: 108),

            toolbarView.topAnchor.constraint(equalTo: rootView.topAnchor),
            toolbarView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            toolbarView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            toolbarView.heightAnchor.constraint(equalToConstant: 108),

            statusBar.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),
            statusBar.heightAnchor.constraint(equalToConstant: 28),

            statusSeparator.topAnchor.constraint(equalTo: statusBar.topAnchor),
            statusSeparator.leadingAnchor.constraint(equalTo: statusBar.leadingAnchor),
            statusSeparator.trailingAnchor.constraint(equalTo: statusBar.trailingAnchor),

            statusLabel.centerXAnchor.constraint(equalTo: statusBar.centerXAnchor),
            statusLabel.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
            statusLabel.leadingAnchor.constraint(greaterThanOrEqualTo: statusBar.leadingAnchor, constant: 12),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: statusBar.trailingAnchor, constant: -12),

            contentArea.topAnchor.constraint(equalTo: toolbarView.bottomAnchor),
            contentArea.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            contentArea.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            contentArea.bottomAnchor.constraint(equalTo: statusBar.topAnchor),

            contentContainer.topAnchor.constraint(equalTo: contentArea.topAnchor),
            contentContainer.leadingAnchor.constraint(equalTo: contentArea.leadingAnchor),
            contentContainer.bottomAnchor.constraint(equalTo: contentArea.bottomAnchor),
            contentContainer.trailingAnchor.constraint(equalTo: divider.leadingAnchor),

            divider.topAnchor.constraint(equalTo: contentArea.topAnchor),
            divider.bottomAnchor.constraint(equalTo: contentArea.bottomAnchor),
            divider.leadingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            divider.trailingAnchor.constraint(equalTo: previewPane.leadingAnchor),
            dividerWidth,

            previewPane.topAnchor.constraint(equalTo: contentArea.topAnchor),
            previewPane.bottomAnchor.constraint(equalTo: contentArea.bottomAnchor),
            previewPane.trailingAnchor.constraint(equalTo: contentArea.trailingAnchor),
            previewWidth,

            welcomeView.topAnchor.constraint(equalTo: toolbarView.bottomAnchor),
            welcomeView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            welcomeView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            welcomeView.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
        ])

        setupOutlineView()
        setupGridView()

        // 回调
        toolbarView.onAction = { [weak self] action in self?.handleToolbarAction(action) }
        toolbarView.onFilterChange = { [weak self] index in
            self?.setFilter(ArchiveFilter(rawValue: index) ?? .all)
        }
        toolbarView.onViewModeChange = { [weak self] index in
            self?.setViewMode(index == 1 ? .grid : .list)
        }
        toolbarView.onTogglePreview = { [weak self] in self?.togglePreview() }
        previewPane.onTogglePreview = { [weak self] in self?.togglePreview() }
        divider.onDragStart = { [weak self] in self?.savedPreviewWidth ?? 360 }
        divider.onDrag = { [weak self] newWidth in
            guard let self else { return }
            let maxWidth = max(220, self.rootView.bounds.width - 380)
            let clamped = max(180, min(maxWidth, newWidth))
            self.savedPreviewWidth = clamped
            self.previewWidthConstraint?.constant = clamped
        }
        welcomeView.onOpenArchive = { [weak self] in self?.openPanel() }
        welcomeView.onCompressFiles = { [weak self] in self?.compressPanel() }
        welcomeView.onOpenRecent = { [weak self] url in
            guard let self else { return }
            if self.archiveURL == nil && !self.loadingArchive { self.loadArchive(url) } else { WindowManager.shared.openArchive(at: url) }
        }
        rootView.onDropFiles = { [weak self] urls in self?.handleOpenURLs(urls) }
        rootView.onDropHighlight = { [weak self] hot in
            self?.rootView.layer?.borderWidth = hot ? 3 : 0
            self?.rootView.layer?.borderColor = hot ? NSColor.controlAccentColor.cgColor : nil
        }
        outlineView.onDeleteKey = { [weak self] in self?.deleteSelected() }
        outlineView.onPreviewKey = { [weak self] in self?.previewSelected() }
        outlineView.onActivateKey = { [weak self] in self?.activateSelected() }
        gridView.onDeleteKey = { [weak self] in self?.deleteSelected() }
        gridView.onPreviewKey = { [weak self] in self?.activateSelected() }
        gridView.onSelectAll = { [weak self] in self?.selectAllAction() }

        toolbarView.setEnabled(false)
        contentArea.isHidden = true
        welcomeView.updateRecent(NSDocumentController.shared.recentDocumentURLs.filter { ArchiveNaming.isArchiveFile($0) })
        window?.layoutIfNeeded()
    }

    private func setupOutlineView() {
        outlineScroll.hasVerticalScroller = true
        outlineScroll.autohidesScrollers = true
        outlineScroll.drawsBackground = false
        outlineScroll.borderType = .noBorder
        outlineScroll.documentView = outlineView
        outlineView.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        outlineView.autoresizingMask = [.width]

        func makeColumn(_ id: String, _ title: String, width: CGFloat, minWidth: CGFloat) -> NSTableColumn {
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            col.title = title
            col.width = width
            col.minWidth = minWidth
            col.resizingMask = id == "name" ? [.autoresizingMask, .userResizingMask] : [.userResizingMask]
            col.sortDescriptorPrototype = NSSortDescriptor(key: id, ascending: true)
            return col
        }
        let nameCol = makeColumn("name", "名称", width: 300, minWidth: 150)
        let sizeCol = makeColumn("size", "大小", width: 90, minWidth: 60)
        let dateCol = makeColumn("date", "修改日期", width: 140, minWidth: 100)
        let kindCol = makeColumn("kind", "种类", width: 110, minWidth: 70)
        outlineView.addTableColumn(nameCol)
        outlineView.addTableColumn(sizeCol)
        outlineView.addTableColumn(dateCol)
        outlineView.addTableColumn(kindCol)
        outlineView.outlineTableColumn = nameCol
        outlineView.headerView = NSTableHeaderView()
        outlineView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        outlineView.rowHeight = 26
        outlineView.intercellSpacing = NSSize(width: 0, height: 0)
        outlineView.indentationPerLevel = 16
        outlineView.usesAlternatingRowBackgroundColors = true
        outlineView.backgroundColor = .clear
        outlineView.gridStyleMask = []
        outlineView.allowsMultipleSelection = true
        outlineView.allowsEmptySelection = true
        outlineView.selectionHighlightStyle = .regular
        outlineView.style = .plain
        outlineView.dataSource = self
        outlineView.delegate = self
        outlineView.target = self
        outlineView.doubleAction = #selector(outlineDoubleClicked)
        outlineView.sortDescriptors = [NSSortDescriptor(key: "name", ascending: true)]
        let menu = NSMenu()
        menu.delegate = self
        outlineView.menu = menu
    }

    private func setupGridView() {
        let layout = NSCollectionViewFlowLayout()
        layout.itemSize = NSSize(width: 96, height: 106)
        layout.minimumInteritemSpacing = 8
        layout.minimumLineSpacing = 10
        layout.sectionInset = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        gridView.collectionViewLayout = layout
        gridView.dataSource = self
        gridView.delegate = self
        gridView.isSelectable = true
        gridView.allowsMultipleSelection = false
        gridView.backgroundColors = [.clear]
        gridView.register(GridItem.self, forItemWithIdentifier: GridItem.identifier)
        gridScroll.hasVerticalScroller = true
        gridScroll.autohidesScrollers = true
        gridScroll.drawsBackground = false
        gridScroll.borderType = .noBorder
        gridScroll.documentView = gridView
        gridView.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        gridView.autoresizingMask = [.width]
        let gridMenu = NSMenu()
        gridMenu.delegate = self
        gridView.menu = gridMenu
    }

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        window?.layoutIfNeeded()
        if !didSetInitialSplit, let w = window {
            didSetInitialSplit = true
            let pw = (w.frame.width * 0.34).rounded()
            savedPreviewWidth = pw
            previewWidthConstraint?.constant = pw
        }
        if archiveURL == nil && !loadingArchive { focusWelcome() }
    }

    /// 欢迎页：把「打开 / 压缩 / 最近打开」按钮串成 Tab 循环，并聚焦第一个按钮。
    private func focusWelcome() {
        guard let window, !welcomeView.isHidden else { return }
        KeyLoop.connect(welcomeView.focusableViews, in: window, initial: welcomeView.initialFocusView)
        window.makeFirstResponder(welcomeView.initialFocusView)
    }

    /// 内容区：加载完成或切换视图后让列表 / 网格接管键盘焦点。
    private func focusContent() {
        guard let window, !contentArea.isHidden else { return }
        let target: NSView = viewMode == .grid ? gridView : outlineView
        window.initialFirstResponder = target
        window.makeFirstResponder(target)
    }

    // MARK: - 打开 / 加载压缩包

    func openPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = "打开"
        panel.message = "请选择要打开的压缩包"
        if panel.runModal() == .OK { handleOpenURLs(panel.urls) }
    }

    func compressPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "压缩"
        panel.message = "请选择需要压缩的文件或文件夹"
        guard panel.runModal() == .OK, !panel.urls.isEmpty, let w = window else { return }
        Workflow.showCompressDialog(sources: panel.urls, window: w)
    }

    private func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
    }

    func handleOpenURLs(_ urls: [URL]) {
        let archives = urls.filter { ArchiveNaming.isArchiveFile($0) && !isDirectory($0) }
        let others = urls.filter { !(ArchiveNaming.isArchiveFile($0) && !isDirectory($0)) }
        if let first = archives.first {
            if archiveURL == nil && !loadingArchive {
                loadArchive(first)
                for extra in archives.dropFirst() { WindowManager.shared.openArchive(at: extra) }
            } else {
                for a in archives { WindowManager.shared.openArchive(at: a) }
            }
        }
        if !others.isEmpty, let w = window {
            Workflow.showCompressDialog(sources: others, window: w)
        }
    }

    func loadArchive(_ url: URL) {
        let target = url.standardizedFileURL
        loadingArchive = true
        window?.title = target.lastPathComponent
        toolbarView.titleLabel.stringValue = "正在打开…"
        Workflow.openArchive(at: target, window: window) { [weak self] result in
            guard let self else { return }
            self.loadingArchive = false
            switch result {
            case .success(let (info, password)):
                self.archiveURL = target
                self.archiveInfo = info
                self.archivePassword = password
                self.applyLoadedArchive(resetExpansion: true, selecting: [])
                NSDocumentController.shared.noteNewRecentDocumentURL(target)
                self.welcomeView.updateRecent(NSDocumentController.shared.recentDocumentURLs.filter { ArchiveNaming.isArchiveFile($0) })
            case .failure(let error):
                if self.archiveInfo == nil {
                    self.window?.title = "7-Zip GUI"
                    self.toolbarView.titleLabel.stringValue = "7-Zip GUI"
                } else {
                    self.toolbarView.titleLabel.stringValue = self.archiveInfo?.displayName ?? "7-Zip GUI"
                }
                if !Workflow.isCancelled(error) {
                    Dialogs.alert("无法打开压缩包", message: "「\(target.lastPathComponent)」：\(error.localizedDescription)", window: self.window)
                }
            }
        }
    }

    private func applyLoadedArchive(resetExpansion: Bool, selecting paths: Set<String>) {
        guard let info = archiveInfo else { return }
        window?.title = info.displayName
        window?.representedURL = info.url
        toolbarView.titleLabel.stringValue = info.displayName
        toolbarView.setEnabled(true)
        welcomeView.isHidden = true
        contentArea.isHidden = false
        if resetExpansion {
            expandedPaths.removeAll()
            if info.allNodes.count <= 300 {
                for n in info.allNodes where n.isDirectory { expandedPaths.insert(n.path) }
            } else {
                for n in info.roots where n.isDirectory { expandedPaths.insert(n.path) }
            }
        }
        rebuildDisplay()
        if !paths.isEmpty { selectPaths(paths) }
        updateStatus()
        let nodes = selectedNodes()
        updatePreview(for: nodes.first(where: { !$0.isDirectory }) ?? nodes.first)
        focusContent()
    }

    /// 欢迎页最近打开列表刷新（打开压缩包、清除最近菜单后调用）。
    func refreshWelcomeRecent() {
        welcomeView.updateRecent(NSDocumentController.shared.recentDocumentURLs.filter { ArchiveNaming.isArchiveFile($0) })
        if archiveURL == nil && !loadingArchive { focusWelcome() }
    }

    private func resetToWelcome() {
        archiveURL = nil
        archiveInfo = nil
        archivePassword = nil
        displayRoots = []
        gridItems = []
        expandedPaths = []
        outlineView.reloadData()
        gridView.reloadData()
        toolbarView.setEnabled(false)
        toolbarView.titleLabel.stringValue = "7-Zip GUI"
        window?.title = "7-Zip GUI"
        window?.representedURL = nil
        contentArea.isHidden = true
        welcomeView.isHidden = false
        statusLabel.stringValue = ""
        previewPane.showPlaceholder()
        welcomeView.updateRecent(NSDocumentController.shared.recentDocumentURLs.filter { ArchiveNaming.isArchiveFile($0) })
        focusWelcome()
    }

    private func handleArchivesDidChange() {
        guard archiveURL != nil, !loadingArchive, window?.isVisible == true else { return }
        refreshArchive(selecting: Set(selectedNodes().map(\.path)))
    }

    func refreshArchive(selecting paths: Set<String>) {
        guard let url = archiveURL else { return }
        let pw = archivePassword
        runInBackground({ try SevenZip.shared.list(archive: url, password: pw) }) { [weak self] result in
            guard let self, self.archiveURL == url else { return }
            switch result {
            case .success(let info):
                self.archiveInfo = info
                self.applyLoadedArchive(resetExpansion: false, selecting: paths)
            case .failure(let error):
                if !FileManager.default.fileExists(atPath: url.path) {
                    self.resetToWelcome()
                } else {
                    self.statusLabel.stringValue = "刷新失败：\(error.localizedDescription)"
                }
            }
        }
    }

    // MARK: - 过滤 / 排序 / 树构建

    private func rebuildDisplay() {
        guard let info = archiveInfo else {
            displayRoots = []
            gridItems = []
            outlineView.reloadData()
            gridView.reloadData()
            return
        }
        let builder = ArchiveTreeBuilder(filter: filter, sortColumn: sortColumn, sortAscending: sortAscending)
        displayRoots = builder.build(info.roots)
        gridItems = builder.gridItems(from: displayRoots)

        // 重建后行号/索引可能指向不同条目，先清空选择，由调用方按路径恢复
        outlineView.deselectAll(nil)
        gridView.selectionIndexPaths = []
        outlineView.reloadData()
        restoreExpansion(displayRoots)
        gridView.reloadData()
        updateStatus()
    }

    private func restoreExpansion(_ list: [DisplayNode]) {
        for d in list {
            if expandedPaths.contains(d.node.path) && !d.children.isEmpty {
                outlineView.expandItem(d)
            }
            restoreExpansion(d.children)
        }
    }

    private func selectPaths(_ paths: Set<String>) {
        guard !paths.isEmpty else { return }
        func find(_ list: [DisplayNode], _ path: String) -> DisplayNode? {
            for d in list {
                if d.node.path == path { return d }
                if let hit = find(d.children, path) { return hit }
            }
            return nil
        }
        var rows = IndexSet()
        for p in paths {
            if let d = find(displayRoots, p) {
                let row = outlineView.row(forItem: d)
                if row >= 0 { rows.insert(row) }
            }
        }
        if !rows.isEmpty {
            outlineView.selectRowIndexes(rows, byExtendingSelection: false)
            outlineView.scrollRowToVisible(rows.first!)
        }
        // 同步网格视图的选择（刷新 / 排序 / 过滤后保持选中项）
        var gridSelection = IndexSet()
        for p in paths {
            if let idx = gridItems.firstIndex(where: { $0.path == p }) { gridSelection.insert(idx) }
        }
        if !gridSelection.isEmpty {
            let indexPaths = Set(gridSelection.map { IndexPath(item: $0, section: 0) })
            gridView.selectionIndexPaths = indexPaths
            if viewMode == .grid, let first = gridSelection.first {
                gridView.scrollToItems(at: [IndexPath(item: first, section: 0)], scrollPosition: .centeredVertically)
            }
            if viewMode == .grid {
                updateStatus()
                let nodes = selectedNodes()
                updatePreview(for: nodes.first(where: { !$0.isDirectory }) ?? nodes.first)
            }
        }
    }

    private func setViewMode(_ mode: ViewMode) {
        // 两个视图各自维护选择，切换时把当前选中项带到目标视图，避免状态栏/预览与操作对象丢失
        let keep = Set(selectedNodes().map(\.path))
        viewMode = mode
        outlineScroll.isHidden = mode != .list
        gridScroll.isHidden = mode != .grid
        toolbarView.viewSegment.selectedSegment = mode == .grid ? 1 : 0
        if mode == .grid {
            gridView.reloadData()
            gridView.selectionIndexPaths = Set(gridItems.indices.filter { keep.contains(gridItems[$0].path) }.map { IndexPath(item: $0, section: 0) })
        } else if !keep.isEmpty {
            selectPaths(keep)
        }
        updateStatus()
        let nodes = selectedNodes()
        updatePreview(for: nodes.first(where: { !$0.isDirectory }) ?? nodes.first)
        focusContent()
    }

    // MARK: - 菜单快捷键操作（过滤 / 排序 / 预览）

    /// 切换文件类型过滤器（工具栏弹出菜单与「显示 → 过滤器」菜单共用）。
    func setFilter(_ newFilter: ArchiveFilter) {
        guard newFilter != filter else { return }
        let keep = Set(selectedNodes().map(\.path))
        filter = newFilter
        let index = ArchiveFilter.allCases.firstIndex(of: newFilter) ?? 0
        toolbarView.filterPopup.selectItem(at: index)
        rebuildDisplay()
        if !keep.isEmpty { selectPaths(keep) }
    }

    /// 按指定列排序：同列再次触发则切换升序 / 降序，不同列默认升序。
    func setSort(column: String) {
        guard archiveInfo != nil else { return }
        let ascending = sortColumn == column ? !sortAscending : true
        applySort(column: column, ascending: ascending)
    }

    func toggleSortDirection() {
        guard archiveInfo != nil else { return }
        applySort(column: sortColumn, ascending: !sortAscending)
    }

    private func applySort(column: String, ascending: Bool) {
        guard column != sortColumn || ascending != sortAscending else { return }
        let keep = Set(selectedNodes().map(\.path))
        sortColumn = column
        sortAscending = ascending
        let alreadyApplied = outlineView.sortDescriptors.first.map { $0.key == column && $0.ascending == ascending } ?? false
        if !alreadyApplied {
            // 触发 sortDescriptorsDidChange，表头排序箭头同步；delegate 回调因状态已更新直接返回
            outlineView.sortDescriptors = [NSSortDescriptor(key: column, ascending: ascending)]
        }
        rebuildDisplay()
        if !keep.isEmpty { selectPaths(keep) }
    }

    private func togglePreview() {
        previewShown.toggle()
        previewPane.isHidden = !previewShown
        divider.isHidden = !previewShown
        toolbarView.setPreviewShown(previewShown)
        previewWidthConstraint?.constant = previewShown ? savedPreviewWidth : 0
        dividerWidthConstraint?.constant = previewShown ? 5 : 0
        if previewShown {
            let nodes = selectedNodes()
            updatePreview(for: nodes.first(where: { !$0.isDirectory }) ?? nodes.first)
        }
    }

    // MARK: - 选择 / 状态栏

    private func selectedDisplayNodes() -> [DisplayNode] {
        outlineView.selectedRowIndexes.compactMap { outlineView.item(atRow: $0) as? DisplayNode }
    }

    private func selectedNodes() -> [ArchiveNode] {
        if viewMode == .grid {
            return gridView.selectionIndexPaths.sorted().compactMap { indexPath in
                indexPath.item < gridItems.count ? gridItems[indexPath.item] : nil
            }
        }
        return selectedDisplayNodes().map(\.node)
    }

    private func updateStatus() {
        guard let info = archiveInfo else {
            statusLabel.stringValue = ""
            return
        }
        var text = "压缩包大小: \(formatBytes(info.physicalSize))，共 \(info.fileCount) 个文件，\(info.folderCount) 个文件夹"
        if info.junkCount > 0 { text += "，包括 \(info.junkCount) 个系统隐藏文件" }
        let nodes = selectedNodes()
        if !nodes.isEmpty {
            let files = nodes.filter { !$0.isDirectory }.count
            let folders = nodes.filter { $0.isDirectory }.count
            if folders == 0 {
                text += " | 已选择 \(files) 个文件"
            } else if files == 0 {
                text += " | 已选择 \(folders) 个文件夹"
            } else {
                text += " | 已选择 \(files) 个文件和 \(folders) 个文件夹"
            }
        }
        statusLabel.stringValue = text
    }

    // MARK: - 预览

    private func updatePreview(for node: ArchiveNode?) {
        guard previewShown else { return }
        previewGeneration &+= 1
        let generation = previewGeneration
        guard let node, !node.isDirectory else {
            previewPane.showPlaceholder()
            return
        }
        let kind = previewKind(forName: node.name, size: node.size)
        guard kind != .info else {
            previewPane.showInfo(node: node)
            return
        }
        if node.isEncrypted && (archivePassword ?? "").isEmpty {
            previewPane.showMessage("此文件已加密，需要密码才能预览")
            return
        }
        if node.size > 32 * 1024 * 1024 {
            previewPane.showInfo(node: node)
            return
        }
        guard let url = archiveURL else { return }
        let password = archivePassword
        previewPane.showLoading()
        runInBackground({ try SevenZip.shared.extractData(archive: url, entry: node.path, password: password) }) { [weak self] result in
            guard let self, self.previewGeneration == generation else { return }
            guard case .success(let data) = result else {
                self.previewPane.showInfo(node: node)
                return
            }
            if kind == .image, let image = NSImage(data: data) {
                self.previewPane.showImage(image, name: node.name)
            } else if let text = String(data: data, encoding: .utf8) {
                self.previewPane.showText(text)
            } else if let text = String(data: data, encoding: .isoLatin1) {
                self.previewPane.showText(text)
            } else {
                self.previewPane.showInfo(node: node)
            }
        }
    }

    // MARK: - NSOutlineViewDataSource / Delegate

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        if let d = item as? DisplayNode { return d.children.count }
        return displayRoots.count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        if let d = item as? DisplayNode { return d.children[index] }
        return displayRoots[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        guard let d = item as? DisplayNode else { return false }
        return !d.children.isEmpty
    }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat { 26 }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let d = item as? DisplayNode, let colID = tableColumn?.identifier.rawValue else { return nil }
        let node = d.node
        if colID == "name" {
            let id = NSUserInterfaceItemIdentifier("NameCell")
            let cell: NameCellView
            if let reused = outlineView.makeView(withIdentifier: id, owner: nil) as? NameCellView {
                cell = reused
            } else {
                cell = NameCellView(frame: .zero)
                cell.identifier = id
            }
            cell.configure(node: node)
            return cell
        }
        let id = NSUserInterfaceItemIdentifier("TextCell")
        let cell: NSTableCellView
        if let reused = outlineView.makeView(withIdentifier: id, owner: nil) as? NSTableCellView {
            cell = reused
        } else {
            cell = NSTableCellView(frame: .zero)
            cell.identifier = id
            let tf = NSTextField(labelWithString: "")
            tf.translatesAutoresizingMaskIntoConstraints = false
            tf.lineBreakMode = .byTruncatingMiddle
            tf.font = NSFont.systemFont(ofSize: 12)
            cell.addSubview(tf)
            cell.textField = tf
            NSLayoutConstraint.activate([
                tf.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                tf.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                tf.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
        }
        switch colID {
        case "size":
            cell.textField?.stringValue = node.isDirectory ? "--" : formatBytes(node.size)
            cell.textField?.alignment = .right
        case "date":
            cell.textField?.stringValue = formatDate(node.modified)
            cell.textField?.alignment = .left
        case "kind":
            cell.textField?.stringValue = node.kind
            cell.textField?.alignment = .left
        default:
            break
        }
        cell.textField?.textColor = node.isJunk ? .secondaryLabelColor : .labelColor
        return cell
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        // 网格视图下列表是隐藏的，其选择变化不应覆盖当前网格选择的状态栏与预览
        guard viewMode == .list else { return }
        updateStatus()
        let nodes = selectedNodes()
        updatePreview(for: nodes.first(where: { !$0.isDirectory }) ?? nodes.first)
    }

    func outlineViewItemDidExpand(_ notification: Notification) {
        if let d = notification.userInfo?["NSObject"] as? DisplayNode {
            expandedPaths.insert(d.node.path)
        }
    }

    func outlineViewItemDidCollapse(_ notification: Notification) {
        if let d = notification.userInfo?["NSObject"] as? DisplayNode {
            expandedPaths.remove(d.node.path)
        }
    }

    func outlineView(_ outlineView: NSOutlineView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        guard let sd = outlineView.sortDescriptors.first, let key = sd.key else { return }
        applySort(column: key, ascending: sd.ascending)
    }

    @objc private func outlineDoubleClicked() {
        let row = outlineView.clickedRow
        guard row >= 0, let d = outlineView.item(atRow: row) as? DisplayNode else { return }
        if d.node.isDirectory {
            if outlineView.isItemExpanded(d) { outlineView.collapseItem(d) } else { outlineView.expandItem(d) }
        }
    }

    // MARK: - NSCollectionViewDataSource / Delegate

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        gridItems.count
    }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: GridItem.identifier, for: indexPath) as! GridItem
        if indexPath.item < gridItems.count {
            item.configure(node: gridItems[indexPath.item])
        }
        return item
    }

    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        updateStatus()
        guard let idx = indexPaths.first?.item, idx < gridItems.count else { return }
        updatePreview(for: gridItems[idx])
    }

    func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) {
        updateStatus()
    }

    // MARK: - 右键菜单

    private func contextItem(_ title: String, _ action: Selector, _ shortcut: KeyCombo? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: shortcut?.key ?? "")
        if let shortcut { item.keyEquivalentModifierMask = shortcut.modifiers }
        item.target = self
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let nodes = selectedNodes()
        if !nodes.isEmpty {
            menu.addItem(contextItem("提取…", #selector(extractSelectedAction), Shortcuts.extract))
            if nodes.count == 1, let n = nodes.first, !n.isDirectory {
                menu.addItem(contextItem("预览", #selector(previewSelectedAction), Shortcuts.preview))
            }
            menu.addItem(.separator())
            menu.addItem(contextItem("删除", #selector(deleteSelectedAction), Shortcuts.delete))
            if nodes.count == 1 {
                menu.addItem(contextItem("重命名…", #selector(renameSelectedAction), Shortcuts.rename))
            }
            menu.addItem(.separator())
        }
        menu.addItem(contextItem("全部解压…", #selector(extractAllAction), Shortcuts.extractAll))
        menu.addItem(contextItem("在访达中显示压缩包", #selector(revealArchiveAction), Shortcuts.reveal))
    }

    // MARK: - 工具栏动作

    private func handleToolbarAction(_ action: ToolbarAction) {
        switch action {
        case .add: addFiles()
        case .extract: extractSelected()
        case .extractAll: extractAll()
        case .delete: deleteSelected()
        case .clean: cleanJunk()
        }
    }

    @objc func extractSelectedAction() { extractSelected() }
    @objc func extractAllAction() { extractAll() }
    @objc func deleteSelectedAction() { deleteSelected() }
    @objc func renameSelectedAction() { renameSelected() }
    @objc func revealArchiveAction() { revealArchive() }
    @objc func addFilesAction() { addFiles() }
    @objc func cleanJunkAction() { cleanJunk() }

    @objc private func previewSelectedAction() { previewSelected() }

    /// 预览所选文件（⌘Y / 空格）：若预览面板隐藏则先显示。
    func previewSelected() {
        let nodes = selectedNodes()
        guard let n = nodes.first(where: { !$0.isDirectory }) else { return }
        if !previewShown { togglePreview() }
        updatePreview(for: n)
    }

    /// 回车键：列表视图下展开 / 折叠目录，其余情况预览所选条目。
    func activateSelected() {
        let nodes = selectedNodes()
        guard let node = nodes.first else { return }
        if viewMode == .list, node.isDirectory,
           let row = outlineView.selectedRowIndexes.first,
           let d = outlineView.item(atRow: row) as? DisplayNode {
            if outlineView.isItemExpanded(d) { outlineView.collapseItem(d) } else { outlineView.expandItem(d) }
            return
        }
        if !previewShown { togglePreview() }
        updatePreview(for: node)
    }

    @objc func openArchiveAction() { openPanel() }
    @objc func newArchiveAction() { compressPanel() }
    @objc func refreshAction() { refreshArchive(selecting: Set(selectedNodes().map(\.path))) }
    @objc func togglePreviewAction() { togglePreview() }
    override func selectAll(_ sender: Any?) { selectAllAction() }
    @objc func selectAllAction() {
        if viewMode == .grid {
            gridView.selectionIndexPaths = Set(gridItems.indices.map { IndexPath(item: $0, section: 0) })
            updateStatus()
            let nodes = selectedNodes()
            updatePreview(for: nodes.first(where: { !$0.isDirectory }) ?? nodes.first)
        } else {
            outlineView.selectAll(nil)
        }
    }
    @objc func toggleListAction() { setViewMode(.list) }
    @objc func toggleGridAction() { setViewMode(.grid) }

    /// 选中节点对应的真实归档条目路径。
    /// 合成目录（归档中没有显式目录条目、由程序补出的父目录）不能直接传给 7zz，展开为其非合成后代路径。
    private func realEntryPaths(for nodes: [ArchiveNode]) -> [String] {
        var result: [String] = []
        func collect(_ node: ArchiveNode) {
            if node.isSynthetic {
                for child in node.children { collect(child) }
            } else {
                result.append(node.path)
            }
        }
        for node in nodes { collect(node) }
        var seen = Set<String>()
        let unique = result.filter { seen.insert($0).inserted }
        // 去掉已被其他选中路径覆盖的子路径，避免向 7zz 重复传参
        return unique.filter { path in
            !unique.contains { other in other != path && path.hasPrefix(other + "/") }
        }
    }

    func extractSelected() {
        guard let info = archiveInfo, let url = archiveURL else { return }
        let nodes = selectedNodes()
        guard !nodes.isEmpty else {
            Dialogs.alert("请选择要提取的文件", message: "请先在列表中选择需要提取的文件或文件夹。", style: .informational, window: window)
            return
        }
        let entries = realEntryPaths(for: nodes)
        guard !entries.isEmpty else { return }
        Workflow.showExtractDialog(archive: url, info: info, entries: entries, title: "提取",
                                   window: window, knownPassword: archivePassword) { [weak self] pw in
            self?.archivePassword = pw
        }
    }

    func extractAll() {
        guard let info = archiveInfo, let url = archiveURL else { return }
        Workflow.showExtractDialog(archive: url, info: info, entries: nil, title: "全部解压",
                                   window: window, knownPassword: archivePassword) { [weak self] pw in
            self?.archivePassword = pw
        }
    }

    private func addFiles() {
        guard let info = archiveInfo, let url = archiveURL else { return }
        let fmt = info.format.lowercased()
        guard fmt == "7z" || fmt == "zip" || fmt == "tar" else {
            Dialogs.alert("不支持添加", message: "\(info.format) 格式不支持向压缩包内添加文件。", window: window)
            return
        }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "添加"
        panel.message = "请选择需要添加的文件"
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }

        var password = archivePassword
        if info.hasEncryptedEntries && (password ?? "").isEmpty {
            guard let entered = Dialogs.promptPassword(title: "请输入压缩包的密码", message: "该压缩包已加密，添加文件需要密码。", showRemember: false) else { return }
            password = entered.password
        }
        let settings = SettingsStore.shared.settings
        var options = settings.defaultCompressionOptions()
        switch fmt {
        case "zip": options.format = .zip
        case "7z": options.format = .sevenZip
        case "tar": options.format = .tar
        default: break
        }
        options.level = 5
        options.password = password ?? ""
        options.encryptNames = false
        options.volumeSize = ""
        options.solid = true

        let sources = panel.urls
        let total = Workflow.totalSize(of: sources)
        OperationRunner.shared.compress(archive: url, sources: sources, options: options,
                                        title: "正在向「\(info.displayName)」添加 \(sources.count) 个项目",
                                        totalBytes: total, deleteOriginals: false, openFolder: false) { [weak self] result in
            if case .failure(let error) = result, !Workflow.isCancelled(error) {
                Dialogs.alert("添加失败", message: error.localizedDescription, window: self?.window)
            }
            self?.refreshArchive(selecting: [])
        }
    }

    private func deleteSelected() {
        guard let url = archiveURL else { return }
        let nodes = selectedNodes()
        guard !nodes.isEmpty else { return }
        let paths = realEntryPaths(for: nodes)
        guard !paths.isEmpty else { return }
        guard Dialogs.confirm("确定删除所选条目？", message: "选择的文件将会从压缩包中删除，且不可恢复，是否确定删除？", okTitle: "删除", destructive: true) else { return }
        performDelete(archive: url, paths: paths)
    }

    private func cleanJunk() {
        guard let info = archiveInfo, let url = archiveURL else { return }
        let junk = info.junkRootPaths
        guard !junk.isEmpty else {
            Dialogs.alert("没有可清理的文件", message: "压缩包内没有发现系统隐藏文件（__MACOSX、.DS_Store、._* 等）。", style: .informational, window: window)
            return
        }
        guard Dialogs.confirm("确定清理系统隐藏文件？", message: "将从压缩包中删除 \(junk.count) 个系统隐藏条目，且不可恢复。", okTitle: "清理", destructive: true) else { return }
        performDelete(archive: url, paths: junk)
    }

    /// 在后台修改压缩包内容（删除 / 重命名共用）：成功后刷新列表并通知其他窗口，失败弹窗提示。
    private func mutateArchive(selecting paths: Set<String> = [], failureTitle: String,
                               work: @escaping () throws -> Void) {
        runInBackground(work) { [weak self] result in
            switch result {
            case .success:
                self?.refreshArchive(selecting: paths)
                NotificationCenter.default.post(name: .archivesDidChange, object: nil)
            case .failure(let error):
                Dialogs.alert(failureTitle, message: error.localizedDescription, window: self?.window)
            }
        }
    }

    private func performDelete(archive: URL, paths: [String]) {
        // 加密 7z 的删除需要密码（archivePassword 在打开加密包时已获得）
        let password = archivePassword
        mutateArchive(failureTitle: "删除失败") {
            try SevenZip.shared.deleteEntries(archive: archive, entries: paths, password: password)
        }
    }

    private func renameSelected() {
        guard let url = archiveURL, let node = selectedNodes().first(where: { !$0.isSynthetic }) else { return }
        guard let newName = Dialogs.promptText(title: "重命名", message: "请输入新的名称：", initial: node.name, placeholder: "新名称"),
              newName != node.name, newName != ".", newName != "..", !newName.contains("/"), !newName.contains(":") else { return }
        let parentPath = (node.path as NSString).deletingLastPathComponent
        let newPath = parentPath.isEmpty ? newName : parentPath + "/" + newName
        let password = archivePassword
        mutateArchive(selecting: [newPath], failureTitle: "重命名失败") {
            try SevenZip.shared.renameEntry(archive: url, from: node.path, to: newPath, password: password)
        }
    }

    private func revealArchive() {
        guard let url = archiveURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: - 截图辅助（--snapshot 使用）

    func selectFirstFileForSnapshot(preferring substring: String? = nil) {
        func allFiles(_ list: [DisplayNode]) -> [DisplayNode] {
            var out: [DisplayNode] = []
            for d in list {
                if !d.node.isDirectory { out.append(d) }
                out.append(contentsOf: allFiles(d.children))
            }
            return out
        }
        let files = allFiles(displayRoots)
        var preferred: DisplayNode?
        if let substring, !substring.isEmpty {
            preferred = files.first(where: { $0.node.path.localizedCaseInsensitiveContains(substring) })
        }
        if preferred == nil {
            preferred = files.first(where: { previewImageExtensions.contains(($0.node.name as NSString).pathExtension.lowercased()) }) ?? files.first
        }
        if let d = preferred {
            let row = outlineView.row(forItem: d)
            if row >= 0 {
                outlineView.selectRowIndexes([row], byExtendingSelection: false)
                outlineView.scrollRowToVisible(row)
            }
        }
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        WindowManager.shared.controllerClosed(self)
    }
}
