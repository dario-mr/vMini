import AppKit

@MainActor
final class CloudStorageSidebarViewController: NSViewController {
    private enum Constants {
        static let headerFontSize: CGFloat = 13
        static let sectionInset: CGFloat = 14
        static let headerTopInset: CGFloat = 4
        static let headerBottomInset: CGFloat = 3
        static let indentationPerLevel: CGFloat = 14
    }

    var onObjectDownloaded: ((URL) -> Void)? {
        didSet { outlineController.onObjectDownloaded = onObjectDownloaded }
    }

    var onConnectionsChanged: (() -> Void)?

    private let store: S3ConnectionsStore
    private let outlineController: CloudStorageOutlineController
    private let headerLabel = NSTextField(labelWithString: "STORAGES")
    private let scrollView = OverlayScrollView()
    private let outlineView = SidebarOutlineView()
    private let settingsButton = NSButton()
    private let revealSpinner = NSProgressIndicator()
    private let revealLabel = NSTextField(labelWithString: "Revealing…")
    private var pendingReveals = 0 {
        didSet {
            let isRevealing = pendingReveals > 0
            revealLabel.isHidden = !isRevealing
            isRevealing ? revealSpinner.startAnimation(nil) : revealSpinner.stopAnimation(nil)
        }
    }
    private var connectionsObservation: ObservationToken?
    private var themeObservation: ObservationToken?

    init(store: S3ConnectionsStore) {
        self.store = store
        self.outlineController = CloudStorageOutlineController(store: store)
        super.init(nibName: nil, bundle: nil)
        outlineController.onManageConnections = { [weak self] connection in
            guard let window = self?.view.window else { return }
            S3ConnectionsManagerViewController.present(selecting: connection, addingNew: connection == nil, store: store, attachedTo: window)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var hasConnections: Bool { !store.connections.isEmpty }

    func reveal(_ location: S3ObjectLocation) {
        pendingReveals += 1
        Task {
            await outlineController.reveal(location)
            pendingReveals -= 1
        }
    }

    override func loadView() {
        view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        headerLabel.translatesAutoresizingMaskIntoConstraints = false
        headerLabel.font = NSFont.systemFont(ofSize: Constants.headerFontSize, weight: .medium)

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("CloudStorageColumn"))
        column.resizingMask = .autoresizingMask
        outlineView.addTableColumn(column)
        outlineView.outlineTableColumn = column
        outlineView.headerView = nil
        outlineView.rowHeight = OpenFoldersSidebarOutlineController.Constants.rowHeight
        outlineView.intercellSpacing = .zero
        outlineView.focusRingType = .none
        outlineView.backgroundColor = .clear
        outlineView.style = .sourceList
        outlineView.indentationPerLevel = Constants.indentationPerLevel
        outlineController.attach(to: outlineView)
        outlineView.rowLeadingInset = OpenFoldersSidebarOutlineController.Constants.iconLeadingInset
        outlineView.rowTitle = { [weak self] row in self?.outlineController.attributedTitle(forRow: row) }

        settingsButton.translatesAutoresizingMaskIntoConstraints = false
        settingsButton.isBordered = false
        settingsButton.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "Storage Connections")
        settingsButton.toolTip = "Storage Connections"
        settingsButton.target = self
        settingsButton.action = #selector(showConnections)

        revealSpinner.translatesAutoresizingMaskIntoConstraints = false
        revealSpinner.style = .spinning
        revealSpinner.controlSize = .small
        revealSpinner.isDisplayedWhenStopped = false
        revealLabel.translatesAutoresizingMaskIntoConstraints = false
        revealLabel.font = NSFont.systemFont(ofSize: Constants.headerFontSize - 2)
        revealLabel.isHidden = true

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.documentView = outlineView
        SidebarRowWidthFitting.configure(outlineView, in: scrollView)

        view.addSubview(headerLabel)
        view.addSubview(settingsButton)
        view.addSubview(revealSpinner)
        view.addSubview(revealLabel)
        view.addSubview(scrollView)
        NSLayoutConstraint.activate([
            headerLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: Constants.sectionInset),
            settingsButton.leadingAnchor.constraint(equalTo: headerLabel.trailingAnchor, constant: 6),
            settingsButton.centerYAnchor.constraint(equalTo: headerLabel.centerYAnchor),
            revealSpinner.leadingAnchor.constraint(equalTo: settingsButton.trailingAnchor, constant: 8),
            revealSpinner.centerYAnchor.constraint(equalTo: headerLabel.centerYAnchor),
            revealSpinner.widthAnchor.constraint(equalToConstant: 12),
            revealSpinner.heightAnchor.constraint(equalToConstant: 12),
            revealLabel.leadingAnchor.constraint(equalTo: revealSpinner.trailingAnchor, constant: 5),
            revealLabel.centerYAnchor.constraint(equalTo: headerLabel.centerYAnchor),
            headerLabel.topAnchor.constraint(equalTo: view.topAnchor, constant: Constants.headerTopInset),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: headerLabel.bottomAnchor, constant: Constants.headerBottomInset),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        connectionsObservation = store.observe { [weak self] connections in
            self?.outlineController.apply(connections: connections)
            self?.onConnectionsChanged?()
        }
        themeObservation = ThemeManager.shared.observe { [weak self] _ in
            self?.headerLabel.textColor = AppColors.sidebarText
            self?.settingsButton.contentTintColor = AppColors.sidebarText
            self?.revealLabel.textColor = AppColors.sidebarText.withAlphaComponent(0.6)
            self?.outlineController.reload()
        }
    }

    @objc
    private func showConnections() {
        guard let window = view.window else { return }
        S3ConnectionsManagerViewController.present(store: store, attachedTo: window)
    }
}
