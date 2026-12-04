import AppKit

/// Sheet listing every storage connection, with the selected one's settings beside the list.
@MainActor
final class S3ConnectionsManagerViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    private typealias Style = S3ConnectionsSheetStyle
    private static let draftTitle = "New Connection"

    private let store: S3ConnectionsStore
    private let tableView = NSTableView()
    private let formContainer = NSView()
    private let addButton = NSButton()
    private let removeButton = NSButton()
    private let doneButton = AppButton(title: "Done", style: .secondary)
    private let emptyStateLabel = NSTextField(wrappingLabelWithString: "No storage connections.\nClick + to add one.")
    private var connections: [S3Connection] = []
    private var hasDraft = false
    private var selectedID: UUID?
    private var form: S3ConnectionFormViewController?
    private var connectionsObservation: ObservationToken?
    var onDone: (() -> Void)?

    init(store: S3ConnectionsStore, selecting connection: S3Connection?, addingNew: Bool) {
        self.store = store
        self.hasDraft = addingNew
        self.selectedID = addingNew ? nil : (connection?.id ?? store.connections.first?.id)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    static func present(selecting connection: S3Connection? = nil, addingNew: Bool = false, store: S3ConnectionsStore? = nil, attachedTo hostWindow: NSWindow) {
        guard hostWindow.attachedSheet == nil else { return }
        let store = store ?? .shared
        let controller = S3ConnectionsManagerViewController(store: store, selecting: connection, addingNew: addingNew || store.connections.isEmpty)
        let sheet = NSWindow(contentViewController: controller)
        sheet.title = "Storage Connections"
        sheet.appearance = hostWindow.appearance
        controller.onDone = { [weak hostWindow, weak sheet] in
            guard let sheet else { return }
            hostWindow?.endSheet(sheet)
        }
        hostWindow.beginSheet(sheet)
    }

    override func loadView() {
        view = NSView()
        let sidebar = makeSidebar()
        let divider = separator()
        let footerDivider = separator()
        let listButtons = makeListButtons()
        doneButton.target = self
        doneButton.action = #selector(done)

        emptyStateLabel.font = Style.Sheet.emptyStateFont
        emptyStateLabel.textColor = .secondaryLabelColor
        emptyStateLabel.alignment = .center

        for subview in [sidebar, divider, formContainer, emptyStateLabel, footerDivider, listButtons, doneButton] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        NSLayoutConstraint.activate([
            view.widthAnchor.constraint(greaterThanOrEqualToConstant: Style.Sheet.minimumWidth),
            view.heightAnchor.constraint(greaterThanOrEqualToConstant: Style.Sheet.minimumHeight),
            sidebar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            sidebar.topAnchor.constraint(equalTo: view.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: footerDivider.topAnchor),
            sidebar.widthAnchor.constraint(equalToConstant: Style.Sidebar.width),
            divider.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            divider.topAnchor.constraint(equalTo: view.topAnchor),
            divider.bottomAnchor.constraint(equalTo: footerDivider.topAnchor),
            formContainer.leadingAnchor.constraint(equalTo: divider.trailingAnchor, constant: Style.Sheet.contentHorizontalInset),
            formContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -Style.Sheet.contentHorizontalInset),
            formContainer.topAnchor.constraint(equalTo: view.topAnchor, constant: Style.Sheet.contentTopInset),
            formContainer.bottomAnchor.constraint(equalTo: footerDivider.topAnchor, constant: -Style.Sheet.contentBottomSpacing),
            emptyStateLabel.centerXAnchor.constraint(equalTo: formContainer.centerXAnchor),
            emptyStateLabel.centerYAnchor.constraint(equalTo: formContainer.centerYAnchor),
            footerDivider.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            footerDivider.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            footerDivider.bottomAnchor.constraint(equalTo: doneButton.topAnchor, constant: -Style.Sheet.footerVerticalInset),
            listButtons.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: Style.Sheet.footerHorizontalInset),
            listButtons.centerYAnchor.constraint(equalTo: doneButton.centerYAnchor),
            doneButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -Style.Sheet.footerHorizontalInset),
            doneButton.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -Style.Sheet.footerVerticalInset),
        ])
    }

    private func makeSidebar() -> NSView {
        let sidebar = NSVisualEffectView()
        sidebar.material = .sidebar
        sidebar.blendingMode = .behindWindow

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Connection"))
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.style = .sourceList
        tableView.rowHeight = Style.Sidebar.rowHeight
        tableView.backgroundColor = .clear
        tableView.dataSource = self
        tableView.delegate = self
        let scrollView = OverlayScrollView()
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        sidebar.addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: sidebar.topAnchor, constant: Style.Sidebar.topInset),
            scrollView.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor),
        ])
        return sidebar
    }

    private func makeListButtons() -> NSView {
        configure(addButton, symbol: "plus", label: "Add Connection", action: #selector(addConnection))
        configure(removeButton, symbol: "minus", label: "Remove Connection", action: #selector(removeConnection))
        let listButtons = NSStackView(views: [addButton, removeButton])
        listButtons.spacing = Style.Sidebar.buttonSpacing
        return listButtons
    }

    private func separator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        return box
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        connectionsObservation = store.observe { [weak self] connections in
            self?.connections = connections
            self?.reloadList()
        }
        showForm()
    }

    private func configure(_ button: NSButton, symbol: String, label: String, action: Selector) {
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        button.bezelStyle = .accessoryBarAction
        button.isBordered = false
        button.target = self
        button.action = action
        button.toolTip = label
        button.setAccessibilityLabel(label)
        button.widthAnchor.constraint(equalToConstant: Style.Sidebar.buttonSize.width).isActive = true
        button.heightAnchor.constraint(equalToConstant: Style.Sidebar.buttonSize.height).isActive = true
    }

    private var rowCount: Int { connections.count + (hasDraft ? 1 : 0) }

    private func reloadList() {
        tableView.reloadData()
        let row = hasDraft && selectedID == nil ? connections.count : connections.firstIndex { $0.id == selectedID }
        if let row {
            tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        } else {
            tableView.deselectAll(nil)
        }
        removeButton.isEnabled = tableView.selectedRow >= 0
    }

    private func showForm() {
        form?.view.removeFromSuperview()
        form?.removeFromParent()
        form = nil
        let isDraftSelected = hasDraft && selectedID == nil
        emptyStateLabel.isHidden = isDraftSelected || selectedID != nil
        guard emptyStateLabel.isHidden else { return }
        let form = S3ConnectionFormViewController(store: store, connection: connections.first { $0.id == selectedID })
        form.onSaved = { [weak self] connection in
            guard let self else { return }
            selectedID = connection.id
            reloadList()
            if isDraftSelected {
                hasDraft = false
                reloadList()
                showForm()
            }
        }
        addChild(form)
        form.view.translatesAutoresizingMaskIntoConstraints = false
        formContainer.addSubview(form.view)
        NSLayoutConstraint.activate([
            form.view.leadingAnchor.constraint(equalTo: formContainer.leadingAnchor),
            form.view.trailingAnchor.constraint(equalTo: formContainer.trailingAnchor),
            form.view.topAnchor.constraint(equalTo: formContainer.topAnchor),
            form.view.bottomAnchor.constraint(equalTo: formContainer.bottomAnchor),
        ])
        self.form = form
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        rowCount
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = (tableView.makeView(withIdentifier: S3ConnectionCellView.identifier, owner: self) as? S3ConnectionCellView) ?? S3ConnectionCellView()
        if row < connections.count {
            let connection = connections[row]
            cell.configure(title: connection.name, subtitle: connection.endpointURL?.host ?? connection.endpoint)
        } else {
            cell.configure(title: Self.draftTitle, subtitle: "Not saved")
        }
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = tableView.selectedRow
        removeButton.isEnabled = row >= 0
        guard row >= 0 else { return }
        let newID = row < connections.count ? connections[row].id : nil
        guard newID != selectedID else { return }
        selectedID = newID
        showForm()
    }

    @objc
    private func addConnection() {
        hasDraft = true
        selectedID = nil
        reloadList()
        showForm()
    }

    @objc
    private func removeConnection() {
        let row = tableView.selectedRow
        guard row >= 0 else { return }
        guard row < connections.count else {
            hasDraft = false
            selectedID = connections.first?.id
            reloadList()
            showForm()
            return
        }
        let connection = connections[row]
        let alert = NSAlert()
        alert.messageText = "Remove “\(connection.name)”?"
        alert.informativeText = "Its secret key is deleted from the Keychain, along with any files downloaded from it."
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        guard let window = view.window else { return }
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn, let self else { return }
            store.remove(connection)
            selectedID = connections.first?.id
            reloadList()
            showForm()
        }
    }

    @objc
    private func done() {
        onDone?()
    }

    override func cancelOperation(_ sender: Any?) {
        onDone?()
    }
}
