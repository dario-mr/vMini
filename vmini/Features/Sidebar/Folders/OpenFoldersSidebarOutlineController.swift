import AppKit

@MainActor
final class OpenFoldersSidebarOutlineController: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate, NSMenuDelegate {
    enum Constants {
        static let rowFontSize: CGFloat = 13
        static let rowHeight: CGFloat = rowFontSize * 2
        static let iconLeadingInset: CGFloat = 2
    }

    var onFileSelected: ((URL) -> Void)?
    var onFileDoubleClicked: ((URL) -> Void)?

    private let folderStore: OpenFoldersStore
    private let treeProvider: FolderTreeProvider
    private weak var outlineView: NSOutlineView?
    private var rootNodes: [FolderTreeNode] = []
    private var iconsByPath: [String: NSImage] = [:]
    private var isApplyingExpansionState = false
    private var isApplyingSelection = false
    private var observedState: OpenFoldersStore.State?
    private lazy var expansionController = FolderSidebarExpansionController(outlineView: outlineView!, store: folderStore)
    private lazy var selectionController = FolderSidebarSelectionController(outlineView: outlineView!, store: folderStore)

    init(folderStore: OpenFoldersStore, treeProvider: FolderTreeProvider) {
        self.folderStore = folderStore
        self.treeProvider = treeProvider
    }

    func attach(to outlineView: NSOutlineView) {
        self.outlineView = outlineView
        treeProvider.onChildrenLoaded = { [weak self] url in
            self?.reloadChildren(at: url)
        }
        outlineView.delegate = self
        outlineView.dataSource = self
        outlineView.target = self
        outlineView.action = #selector(activateSelectedItem)
        outlineView.doubleAction = #selector(keepSelectedFileOpen)

        let menu = NSMenu()
        menu.delegate = self
        outlineView.menu = menu
    }

    func apply(state: OpenFoldersStore.State) {
        let previousState = observedState
        observedState = state

        if previousState?.folderURLs != state.folderURLs {
            let previousPaths = Set(previousState?.folderURLs.map(\.standardizedFileURL.path) ?? [])
            let currentPaths = Set(state.folderURLs.map(\.standardizedFileURL.path))
            invalidateTreeAndIcons(at: previousPaths.subtracting(currentPaths), removingRoots: true)
            reloadFolders()
            return
        }

        if previousState?.contentVersion != state.contentVersion {
            refreshFolders(changedPaths: state.refreshedFolderPaths)
            return
        }

        if previousState?.expandedFolderPaths != state.expandedFolderPaths {
            applyExpansionState()
        }

        if previousState?.selectedURL != state.selectedURL {
            applySelection()
        }
    }

    func applyTheme() {
        outlineView?.reloadData()
        outlineView?.needsDisplay = true
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        node(for: item)?.children.count ?? rootNodes.count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        node(for: item)?.children[index] ?? rootNodes[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        node(for: item)?.isDirectory == true
    }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        return Constants.rowHeight
    }

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        let rowView = SidebarSelectionRowView()
        rowView.selectionStrength = 0.25
        return rowView
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = node(for: item) else { return nil }

        let identifier = NSUserInterfaceItemIdentifier("FolderTreeCell")
        let cellView = (outlineView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView)
            ?? makeCellView(identifier: identifier)

        cellView.imageView?.image = icon(for: node)
        cellView.imageView?.alphaValue = node.isDirectory ? 1 : 0.82
        cellView.textField?.attributedStringValue = attributedTitle(for: node)
        cellView.toolTip = node.title
        return cellView
    }

    func attributedTitle(forRow row: Int) -> NSAttributedString? {
        (outlineView?.item(atRow: row) as? FolderTreeNode).map(attributedTitle(for:))
    }

    private func attributedTitle(for node: FolderTreeNode) -> NSAttributedString {
        NSAttributedString(string: node.title, attributes: [
            .font: NSFont.systemFont(ofSize: Constants.rowFontSize, weight: node.isDirectory ? .medium : .regular),
            .foregroundColor: AppColors.folderSidebarText.withAlphaComponent(node.isDirectory ? 1 : 0.86),
        ])
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard !isApplyingSelection else { return }
        guard let outlineView, outlineView.selectedRow >= 0, let node = outlineView.item(atRow: outlineView.selectedRow) as? FolderTreeNode else { return }
        folderStore.select(node.url)
    }

    func outlineViewItemWillExpand(_ notification: Notification) {
        guard !isApplyingExpansionState, let node = notification.userInfo?["NSObject"] as? FolderTreeNode else { return }
        folderStore.setExpanded(true, for: node.url)
    }

    func outlineViewItemDidExpand(_ notification: Notification) {
        guard !isApplyingExpansionState, let node = notification.userInfo?["NSObject"] as? FolderTreeNode else { return }
        folderStore.setExpanded(true, for: node.url)
    }

    func outlineViewItemDidCollapse(_ notification: Notification) {
        guard !isApplyingExpansionState, let node = notification.userInfo?["NSObject"] as? FolderTreeNode else { return }
        folderStore.setExpanded(false, for: node.url)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        guard let outlineView else { return }
        let row = outlineView.clickedRow
        guard row >= 0, let node = outlineView.item(atRow: row) as? FolderTreeNode else { return }
        guard isRootNode(node) else { return }

        let item = NSMenuItem(title: "Remove Folder", action: #selector(removeFolder(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = node.url
        menu.addItem(item)
    }

    @objc
    private func activateSelectedItem() {
        guard let outlineView, let node = outlineView.item(atRow: outlineView.clickedRow) as? FolderTreeNode else { return }

        folderStore.select(node.url)
        applySelection()

        if node.isDirectory {
            toggleExpansion(of: node, in: outlineView)
        } else {
            onFileSelected?(node.url)
        }
    }

    private func toggleExpansion(of node: FolderTreeNode, in outlineView: NSOutlineView) {
        if outlineView.isItemExpanded(node) {
            outlineView.animator().collapseItem(node)
        } else {
            outlineView.animator().expandItem(node)
        }
    }

    @objc
    private func keepSelectedFileOpen() {
        guard let outlineView, let node = outlineView.item(atRow: outlineView.clickedRow) as? FolderTreeNode else { return }
        if node.isDirectory {
            toggleExpansion(of: node, in: outlineView)
        } else {
            onFileDoubleClicked?(node.url)
        }
    }

    @objc
    private func removeFolder(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        folderStore.remove(url)
    }

    private func reloadFolders() {
        guard let outlineView else { return }

        AppPerformanceProfiler.measure("SidebarRootReload") {
            rootNodes = treeProvider.rootNodes(for: folderStore.folderURLs)
            outlineView.reloadData()
            applyExpansionState()
            applySelection()
        }
    }

    private func reloadChildren(at url: URL) {
        guard let outlineView,
              let node = nodeMatchingPath(url.standardizedFileURL.path, in: rootNodes) else { return }

        let directoryPath = url.standardizedFileURL.path
        for path in iconsByPath.keys.filter({ $0 == directoryPath || $0.hasPrefix(directoryPath + "/") }) {
            iconsByPath.removeValue(forKey: path)
        }

        node.invalidateChildren()
        outlineView.reloadItem(node, reloadChildren: true)
        applyExpansionState()
    }

    private func refreshFolders(changedPaths: Set<String>) {
        AppPerformanceProfiler.measure("SidebarRefresh") {
            guard !changedPaths.isEmpty else {
                reloadFolders()
                return
            }

            for path in changedPaths.sorted(by: { $0.count > $1.count }) {
                treeProvider.refreshChildren(for: URL(fileURLWithPath: path, isDirectory: true))
            }
        }
    }

    private func applyExpansionState() {
        guard outlineView != nil else { return }

        isApplyingExpansionState = true
        expansionController.applyExpansionState(to: rootNodes)
        isApplyingExpansionState = false
        applySelection()
    }

    private func applySelection() {
        isApplyingSelection = true
        selectionController.applySelection(in: rootNodes)
        isApplyingSelection = false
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
        textField.font = NSFont.systemFont(ofSize: Constants.rowFontSize)

        cellView.imageView = imageView
        cellView.textField = textField
        cellView.addSubview(imageView)
        cellView.addSubview(textField)

        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: cellView.leadingAnchor, constant: Constants.iconLeadingInset),
            imageView.centerYAnchor.constraint(equalTo: cellView.centerYAnchor),
            imageView.widthAnchor.constraint(equalToConstant: 16),
            imageView.heightAnchor.constraint(equalToConstant: 16),

            textField.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 6),
            textField.trailingAnchor.constraint(equalTo: cellView.trailingAnchor, constant: -SidebarRowWidthFitting.trailingInset),
            textField.centerYAnchor.constraint(equalTo: cellView.centerYAnchor),
        ])

        return cellView
    }

    private func icon(for node: FolderTreeNode) -> NSImage {
        let path = node.url.path
        if let cachedIcon = iconsByPath[path] {
            return cachedIcon
        }

        let icon = NSWorkspace.shared.icon(forFile: node.url.path)
        let iconSize: CGFloat = node.isDirectory ? 16 : 14
        icon.size = NSSize(width: iconSize, height: iconSize)
        iconsByPath[path] = icon
        return icon
    }

    private func invalidateTreeAndIcons(at paths: Set<String>, removingRoots: Bool = false) {
        guard !paths.isEmpty else { return }
        let invalidatedPaths = treeProvider.invalidateContents(
            at: paths.map { URL(fileURLWithPath: $0, isDirectory: true) },
            removingRoots: removingRoots
        )
        for path in invalidatedPaths {
            iconsByPath.removeValue(forKey: path)
        }
    }

    private func node(for item: Any?) -> FolderTreeNode? {
        item as? FolderTreeNode
    }

    private func isRootNode(_ node: FolderTreeNode) -> Bool {
        rootNodes.contains { $0 === node }
    }

    private func nodeMatchingPath(_ path: String, in nodes: [FolderTreeNode]) -> FolderTreeNode? {
        for node in nodes {
            let nodePath = node.url.standardizedFileURL.path
            if nodePath == path {
                return node
            }

            if outlineView?.isItemExpanded(node) == true,
               let childNode = nodeMatchingPath(path, in: node.children) {
                return childNode
            }
        }

        return nil
    }
}
