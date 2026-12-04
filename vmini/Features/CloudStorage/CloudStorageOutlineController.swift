import AppKit

@MainActor
final class CloudStorageOutlineController: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate, NSMenuDelegate {
    var onObjectDownloaded: ((URL) -> Void)?
    var onManageConnections: ((S3Connection?) -> Void)?

    private let store: S3ConnectionsStore
    private let makeClient: (S3Connection) -> S3Client
    private weak var outlineView: NSOutlineView?
    private var rootNodes: [CloudStorageNode] = []

    init(store: S3ConnectionsStore, makeClient: ((S3Connection) -> S3Client)? = nil) {
        self.store = store
        self.makeClient = makeClient ?? { store.client(for: $0) }
    }

    func attach(to outlineView: NSOutlineView) {
        self.outlineView = outlineView
        outlineView.delegate = self
        outlineView.dataSource = self
        outlineView.target = self
        outlineView.action = #selector(toggleClickedContainer)
        outlineView.doubleAction = #selector(openClickedObject)
        let menu = NSMenu()
        menu.delegate = self
        outlineView.menu = menu
    }

    func apply(connections: [S3Connection]) {
        let previous = Dictionary(uniqueKeysWithValues: rootNodes.map { ($0.connection.id, $0) })
        rootNodes = connections.map { connection in
            if let node = previous[connection.id], node.connection == connection { return node }
            return CloudStorageNode(connection: connection, kind: .connection, title: connection.name)
        }
        outlineView?.reloadData()
    }

    func reload() {
        outlineView?.reloadData()
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        guard let node = item as? CloudStorageNode else { return rootNodes.count }
        return node.children?.count ?? 0
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        guard let node = item as? CloudStorageNode else { return rootNodes[index] }
        return node.children![index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        (item as? CloudStorageNode)?.isContainer == true
    }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        OpenFoldersSidebarOutlineController.Constants.rowHeight
    }

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        let rowView = SidebarSelectionRowView()
        rowView.selectionStrength = 0.25
        return rowView
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? CloudStorageNode else { return nil }
        let identifier = NSUserInterfaceItemIdentifier("CloudStorageCell")
        let cellView = (outlineView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView) ?? makeCellView(identifier: identifier)
        cellView.imageView?.image = NSImage(systemSymbolName: symbolName(for: node), accessibilityDescription: nil)
        cellView.imageView?.contentTintColor = AppColors.folderSidebarText.withAlphaComponent(0.8)
        cellView.textField?.attributedStringValue = attributedTitle(for: node)
        if case let .object(size) = node.kind {
            cellView.toolTip = "\(node.key)\n\(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))"
        } else {
            cellView.toolTip = node.key.isEmpty ? node.title : node.key
        }
        return cellView
    }

    func attributedTitle(forRow row: Int) -> NSAttributedString? {
        (outlineView?.item(atRow: row) as? CloudStorageNode).map(attributedTitle(for:))
    }

    private func attributedTitle(for node: CloudStorageNode) -> NSAttributedString {
        NSAttributedString(string: node.isBusy ? "\(node.title) — downloading…" : node.title, attributes: [
            .font: NSFont.systemFont(ofSize: OpenFoldersSidebarOutlineController.Constants.rowFontSize, weight: node.isContainer ? .medium : .regular),
            .foregroundColor: AppColors.folderSidebarText.withAlphaComponent(node.kind == .message || node.isBusy ? 0.55 : 0.9),
        ])
    }

    func outlineViewItemWillExpand(_ notification: Notification) {
        guard let node = notification.userInfo?["NSObject"] as? CloudStorageNode, node.children == nil else { return }
        load(node)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let outlineView else { return }
        let node = outlineView.clickedRow >= 0 ? outlineView.item(atRow: outlineView.clickedRow) as? CloudStorageNode : nil

        switch node?.kind {
        case .none:
            addItem(to: menu, title: "Add Connection…", action: #selector(addConnection(_:)), node: nil)
        case .connection:
            addItem(to: menu, title: "Refresh", action: #selector(refresh(_:)), node: node)
            addItem(to: menu, title: "Edit Connection…", action: #selector(editConnection(_:)), node: node)
            addItem(to: menu, title: "Remove Connection", action: #selector(removeConnection(_:)), node: node)
            menu.addItem(.separator())
            addItem(to: menu, title: "Add Connection…", action: #selector(addConnection(_:)), node: nil)
        case .bucket, .folder:
            addItem(to: menu, title: "Refresh", action: #selector(refresh(_:)), node: node)
        case .object:
            addItem(to: menu, title: "Open", action: #selector(open(_:)), node: node)
            addItem(to: menu, title: "Download…", action: #selector(downloadToChosenLocation(_:)), node: node)
        case .message:
            break
        }
    }

    private func addItem(to menu: NSMenu, title: String, action: Selector, node: CloudStorageNode?) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.representedObject = node
        menu.addItem(item)
    }

    /// Expands the tree down to an object and selects it; stops at the deepest level that still exists.
    func reveal(_ location: S3ObjectLocation) async {
        guard var node = rootNodes.first(where: { $0.connection.id == location.connectionID }) else { return }
        var steps: [(CloudStorageNode) -> Bool] = [{ $0.kind == .bucket && $0.bucket == location.bucket }]
        var prefix = ""
        for folder in location.key.split(separator: "/").dropLast() {
            prefix += folder + "/"
            let folderKey = prefix
            steps.append { $0.kind == .folder && $0.key == folderKey }
        }
        steps.append { !$0.isContainer && $0.kind != .message && $0.key == location.key }

        for matches in steps {
            if node.children == nil || node.loadTask != nil {
                await loadTask(for: node).value
            }
            outlineView?.expandItem(node)
            guard let child = node.children?.first(where: matches) else { break }
            node = child
        }
        guard let outlineView else { return }
        let row = outlineView.row(forItem: node)
        guard row >= 0 else { return }
        outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        outlineView.scrollRowToVisible(row)
    }

    private func load(_ node: CloudStorageNode) {
        _ = loadTask(for: node)
    }

    /// Joins a listing already in flight, so a reveal never races an expand into replacing the children it walks.
    private func loadTask(for node: CloudStorageNode) -> Task<Void, Never> {
        if let loadTask = node.loadTask { return loadTask }
        node.children = [node.message("Loading…")]
        let client = makeClient(node.connection)
        let loadTask = Task { @MainActor [weak self] in
            do {
                let children = try await node.loadChildren(using: client)
                node.children = children.isEmpty ? [node.message("Empty")] : children
            } catch {
                node.children = [node.message(error.localizedDescription)]
            }
            node.loadTask = nil
            self?.outlineView?.reloadItem(node, reloadChildren: true)
        }
        node.loadTask = loadTask
        return loadTask
    }

    private func clickedNode() -> CloudStorageNode? {
        guard let outlineView, outlineView.clickedRow >= 0 else { return nil }
        return outlineView.item(atRow: outlineView.clickedRow) as? CloudStorageNode
    }

    @objc
    private func toggleClickedContainer() {
        guard let outlineView, let node = clickedNode(), node.isContainer else { return }
        if outlineView.isItemExpanded(node) {
            outlineView.animator().collapseItem(node)
        } else {
            outlineView.animator().expandItem(node)
        }
    }

    @objc
    private func openClickedObject() {
        guard let node = clickedNode() else { return }
        openObject(node)
    }

    @objc private func open(_ sender: NSMenuItem) { (sender.representedObject as? CloudStorageNode).map(openObject) }
    @objc private func addConnection(_ sender: NSMenuItem) { onManageConnections?(nil) }
    @objc private func editConnection(_ sender: NSMenuItem) { (sender.representedObject as? CloudStorageNode).map { onManageConnections?($0.connection) } }

    @objc
    private func downloadToChosenLocation(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? CloudStorageNode, let window = outlineView?.window else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = node.title
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let destination = panel.url else { return }
            self?.fetch(node) { client, bucket in
                try await client.download(bucket: bucket, key: node.key, to: destination)
                return nil
            }
        }
    }

    @objc
    private func removeConnection(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? CloudStorageNode else { return }
        store.remove(node.connection)
    }

    @objc
    private func refresh(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? CloudStorageNode else { return }
        load(node)
        outlineView?.reloadItem(node, reloadChildren: true)
        outlineView?.expandItem(node)
    }

    private func openObject(_ node: CloudStorageNode) {
        if let bucket = node.bucket,
           let localURL = try? S3DownloadCache.localURL(connectionID: node.connection.id, bucket: bucket, key: node.key),
           NSDocumentController.shared.document(for: localURL) != nil {
            onObjectDownloaded?(localURL)
            return
        }
        fetch(node) { client, bucket in
            try await S3DownloadCache.download(bucket: bucket, key: node.key, client: client)
        }
    }

    /// Runs a download for an object row, showing progress on the row; a returned URL is opened.
    private func fetch(_ node: CloudStorageNode, _ operation: @escaping (S3Client, String) async throws -> URL?) {
        guard case .object = node.kind, let bucket = node.bucket, !node.isBusy else { return }
        node.isBusy = true
        outlineView?.reloadItem(node)
        let client = makeClient(node.connection)
        Task { @MainActor [weak self] in
            defer {
                node.isBusy = false
                self?.outlineView?.reloadItem(node)
            }
            do {
                if let url = try await operation(client, bucket) {
                    self?.onObjectDownloaded?(url)
                }
            } catch {
                self?.present(error)
            }
        }
    }

    private func present(_ error: Error) {
        guard let window = outlineView?.window else { return }
        NSAlert(error: error).beginSheetModal(for: window, completionHandler: nil)
    }

    private func symbolName(for node: CloudStorageNode) -> String {
        switch node.kind {
        case .connection: "externaldrive.connected.to.line.below"
        case .bucket: "archivebox"
        case .folder: "folder"
        case .object: "doc"
        case .message: "info.circle"
        }
    }

    private func makeCellView(identifier: NSUserInterfaceItemIdentifier) -> NSTableCellView {
        let cellView = NSTableCellView()
        cellView.identifier = identifier
        let imageView = NSImageView()
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.imageScaling = .scaleProportionallyDown
        let textField = NSTextField(labelWithString: "")
        textField.translatesAutoresizingMaskIntoConstraints = false
        textField.usesSingleLineMode = true
        textField.lineBreakMode = .byClipping
        cellView.imageView = imageView
        cellView.textField = textField
        cellView.addSubview(imageView)
        cellView.addSubview(textField)
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: cellView.leadingAnchor, constant: OpenFoldersSidebarOutlineController.Constants.iconLeadingInset),
            imageView.centerYAnchor.constraint(equalTo: cellView.centerYAnchor),
            imageView.widthAnchor.constraint(equalToConstant: SidebarRowWidthFitting.iconWidth),
            imageView.heightAnchor.constraint(equalToConstant: 15),
            textField.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: SidebarRowWidthFitting.iconTextSpacing),
            textField.trailingAnchor.constraint(equalTo: cellView.trailingAnchor, constant: -SidebarRowWidthFitting.trailingInset),
            textField.centerYAnchor.constraint(equalTo: cellView.centerYAnchor),
        ])
        return cellView
    }
}
