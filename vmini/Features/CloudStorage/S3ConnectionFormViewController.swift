import AppKit

/// Edits one storage connection; embedded in the connections manager.
@MainActor
final class S3ConnectionFormViewController: NSViewController, NSTextFieldDelegate {
    private typealias Style = S3ConnectionsSheetStyle

    var onSaved: ((S3Connection) -> Void)?

    private let store: S3ConnectionsStore
    private let existingConnection: S3Connection?
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let nameField = NSTextField()
    private let endpointField = NSTextField()
    private let regionField = NSTextField()
    private let accessKeyField = NSTextField()
    private let secretKeyField = NSSecureTextField()
    private let revealedSecretKeyField = NSTextField()
    private let revealButton = NSButton()
    private let statusSpinner = NSProgressIndicator()
    private let statusIcon = NSImageView()
    private let statusLabel = NSTextField(labelWithString: "")
    private let testButton = AppButton(title: "Test Connection", style: .secondary)
    private let saveButton = AppButton(title: "Save", style: .primary)
    private var savedValues: [String] = []
    private var testTask: Task<Void, Never>?

    init(store: S3ConnectionsStore, connection: S3Connection?) {
        self.store = store
        self.existingConnection = connection
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        testTask?.cancel()
    }

    override func loadView() {
        view = NSView()
        configureFields()

        let stack = NSStackView(views: [
            makeHeader(),
            makeSection("Connection", rows: [
                ("Name", nameField, nil),
                ("Endpoint", endpointField, nil),
                ("Region", regionField, "Leave empty to sign requests for us-east-1."),
            ]),
            makeSection("Credentials", rows: [
                ("Access key", accessKeyField, nil),
                ("Secret key", makeSecretKeyRow(), nil),
            ]),
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = Style.Form.sectionSpacing
        for row in stack.arrangedSubviews {
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        let actions = makeActions()
        for subview in [stack, actions] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: view.topAnchor),
            actions.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            actions.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            actions.topAnchor.constraint(greaterThanOrEqualTo: stack.bottomAnchor, constant: Style.Form.sectionSpacing),
            actions.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        savedValues = fieldValues
        refreshHeaderAndSaveState()
    }

    private func configureFields() {
        nameField.placeholderString = "My storage"
        endpointField.placeholderString = "https://s3.example.com"
        regionField.placeholderString = "us-east-1"
        accessKeyField.placeholderString = "Access key ID"
        secretKeyField.placeholderString = "Secret access key"
        revealedSecretKeyField.placeholderString = secretKeyField.placeholderString
        let monospaced = NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        for field in [accessKeyField, secretKeyField, revealedSecretKeyField] {
            field.font = monospaced
        }
        for field in [nameField, endpointField, regionField, accessKeyField, secretKeyField, revealedSecretKeyField] {
            field.delegate = self
            field.lineBreakMode = .byTruncatingTail
            field.usesSingleLineMode = true
        }
        if let existingConnection {
            nameField.stringValue = existingConnection.name
            endpointField.stringValue = existingConnection.endpoint
            regionField.stringValue = existingConnection.region
            accessKeyField.stringValue = existingConnection.accessKey
            secretKeyField.stringValue = store.secretKey(for: existingConnection)
        }
    }

    private func makeHeader() -> NSView {
        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: "externaldrive.connected.to.line.below", accessibilityDescription: nil)
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: Style.Header.iconPointSize, weight: .regular)
        icon.contentTintColor = .white
        let tile = NSView()
        tile.wantsLayer = true
        tile.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
        tile.layer?.cornerRadius = Style.Header.tileCornerRadius
        icon.translatesAutoresizingMaskIntoConstraints = false
        tile.addSubview(icon)
        NSLayoutConstraint.activate([
            tile.widthAnchor.constraint(equalToConstant: Style.Header.tileSize),
            tile.heightAnchor.constraint(equalToConstant: Style.Header.tileSize),
            icon.centerXAnchor.constraint(equalTo: tile.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: tile.centerYAnchor),
        ])

        titleLabel.font = Style.Header.titleFont
        titleLabel.lineBreakMode = .byTruncatingTail
        subtitleLabel.font = Style.Header.subtitleFont
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.lineBreakMode = .byTruncatingMiddle
        let labels = NSStackView(views: [titleLabel, subtitleLabel])
        labels.orientation = .vertical
        labels.alignment = .leading
        labels.spacing = Style.Header.lineSpacing
        labels.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let header = NSStackView(views: [tile, labels])
        header.spacing = Style.Header.tileTextSpacing
        return header
    }

    private func makeSection(_ title: String, rows: [(label: String, control: NSView, help: String?)]) -> NSView {
        let heading = NSTextField(labelWithString: title)
        heading.font = Style.Form.sectionTitleFont
        heading.textColor = .secondaryLabelColor

        var gridRows: [[NSView]] = []
        var helpRows: [Int] = []
        for row in rows {
            let label = NSTextField(labelWithString: row.label)
            label.alignment = .right
            gridRows.append([label, row.control])
            if let help = row.help {
                let helpLabel = NSTextField(wrappingLabelWithString: help)
                helpLabel.font = Style.Form.helpFont
                helpLabel.textColor = .secondaryLabelColor
                helpRows.append(gridRows.count)
                gridRows.append([NSGridCell.emptyContentView, helpLabel])
            }
        }
        let grid = NSGridView(views: gridRows)
        grid.rowSpacing = Style.Form.rowSpacing
        grid.columnSpacing = Style.Form.labelFieldSpacing
        grid.rowAlignment = .firstBaseline
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 0).width = Style.Form.labelWidth
        grid.column(at: 1).xPlacement = .fill
        for index in helpRows {
            grid.row(at: index).topPadding = Style.Form.helpTopPadding
        }

        let section = NSStackView(views: [heading, grid])
        section.orientation = .vertical
        section.alignment = .leading
        section.spacing = Style.Form.sectionTitleSpacing
        grid.widthAnchor.constraint(equalTo: section.widthAnchor).isActive = true
        return section
    }

    private func makeSecretKeyRow() -> NSView {
        revealedSecretKeyField.isHidden = true
        revealButton.bezelStyle = .accessoryBarAction
        revealButton.isBordered = false
        revealButton.target = self
        revealButton.action = #selector(toggleSecretKeyVisibility)
        updateRevealButton()
        let row = NSStackView(views: [secretKeyField, revealedSecretKeyField, revealButton])
        row.spacing = Style.Form.revealButtonSpacing
        row.setHuggingPriority(.defaultLow, for: .horizontal)
        return row
    }

    private func makeActions() -> NSView {
        statusSpinner.style = .spinning
        statusSpinner.controlSize = .small
        statusSpinner.isDisplayedWhenStopped = false
        statusSpinner.isHidden = true
        statusIcon.isHidden = true
        statusLabel.font = Style.Actions.statusFont
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        statusLabel.setContentHuggingPriority(.init(1), for: .horizontal)

        testButton.target = self
        testButton.action = #selector(testConnection)
        saveButton.target = self
        saveButton.action = #selector(save)
        saveButton.keyEquivalent = "\r"

        let row = NSStackView(views: [testButton, statusSpinner, statusIcon, statusLabel, saveButton])
        row.distribution = .fill
        row.spacing = Style.Actions.spacing
        row.setCustomSpacing(Style.Actions.spacingAfterTestButton, after: testButton)
        row.setCustomSpacing(Style.Actions.spacingBeforeSaveButton, after: statusLabel)
        return row
    }

    private var secretKey: String {
        revealedSecretKeyField.isHidden ? secretKeyField.stringValue : revealedSecretKeyField.stringValue
    }

    private var fieldValues: [String] {
        [nameField, endpointField, regionField, accessKeyField].map(\.stringValue) + [secretKey]
    }

    private func refreshHeaderAndSaveState() {
        let name = nameField.stringValue.trimmingCharacters(in: .whitespaces)
        titleLabel.stringValue = name.isEmpty ? (existingConnection == nil ? "New Connection" : "Unnamed") : name
        let endpoint = endpointField.stringValue.trimmingCharacters(in: .whitespaces)
        let host = URL(string: endpoint)?.host ?? endpoint
        subtitleLabel.stringValue = host.isEmpty ? "Not connected to an endpoint yet" : host
        saveButton.isEnabled = fieldValues != savedValues
    }

    func controlTextDidChange(_ notification: Notification) {
        refreshHeaderAndSaveState()
    }

    @objc
    private func toggleSecretKeyVisibility() {
        let reveal = revealedSecretKeyField.isHidden
        if reveal {
            revealedSecretKeyField.stringValue = secretKeyField.stringValue
        } else {
            secretKeyField.stringValue = revealedSecretKeyField.stringValue
        }
        revealedSecretKeyField.isHidden = !reveal
        secretKeyField.isHidden = reveal
        updateRevealButton()
        view.window?.makeFirstResponder(reveal ? revealedSecretKeyField : secretKeyField)
    }

    private func updateRevealButton() {
        let isRevealed = !revealedSecretKeyField.isHidden
        let label = isRevealed ? "Hide Secret Key" : "Show Secret Key"
        revealButton.image = NSImage(systemSymbolName: isRevealed ? "eye.slash" : "eye", accessibilityDescription: label)
        revealButton.toolTip = label
    }

    private func connectionFromFields() throws -> S3Connection {
        let trimmed = { (field: NSTextField) in field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }
        var connection = existingConnection ?? S3Connection(name: "", endpoint: "", region: "", accessKey: "")
        connection.name = trimmed(nameField).isEmpty ? (URL(string: trimmed(endpointField))?.host ?? "Storage") : trimmed(nameField)
        connection.endpoint = trimmed(endpointField)
        connection.region = trimmed(regionField)
        connection.accessKey = trimmed(accessKeyField)
        guard connection.endpointURL != nil else { throw S3Error(message: "Enter an endpoint URL such as https://s3.example.com") }
        guard !connection.accessKey.isEmpty, !secretKey.isEmpty else { throw S3Error(message: "Enter the access key and secret key") }
        return connection
    }

    private enum Status {
        case progress(String)
        case success(String)
        case failure(String)
    }

    private func showStatus(_ status: Status) {
        let text: String
        switch status {
        case let .progress(message):
            text = message
            statusSpinner.isHidden = false
            statusSpinner.startAnimation(nil)
            statusIcon.isHidden = true
        case let .success(message), let .failure(message):
            text = message
            statusSpinner.stopAnimation(nil)
            statusSpinner.isHidden = true
            let isSuccess = if case .success = status { true } else { false }
            statusIcon.image = NSImage(systemSymbolName: isSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill", accessibilityDescription: nil)
            statusIcon.contentTintColor = isSuccess ? .systemGreen : .systemRed
            statusIcon.isHidden = false
        }
        statusLabel.stringValue = text
        statusLabel.toolTip = text
        statusLabel.textColor = if case .failure = status { .systemRed } else { .secondaryLabelColor }
    }

    @objc
    private func testConnection() {
        testTask?.cancel()
        do {
            let client = S3Client(connection: try connectionFromFields(), secretKey: secretKey)
            showStatus(.progress("Connecting…"))
            testTask = Task { @MainActor [weak self] in
                do {
                    let buckets = try await client.listBuckets()
                    guard !Task.isCancelled else { return }
                    self?.showStatus(.success("Connected: \(buckets.count) bucket\(buckets.count == 1 ? "" : "s") visible"))
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.showStatus(.failure(error.localizedDescription))
                }
            }
        } catch {
            showStatus(.failure(error.localizedDescription))
        }
    }

    @objc
    private func save() {
        do {
            let connection = try connectionFromFields()
            try store.save(connection, secretKey: secretKey)
            savedValues = fieldValues
            refreshHeaderAndSaveState()
            showStatus(.success("Saved"))
            onSaved?(connection)
        } catch {
            showStatus(.failure(error.localizedDescription))
        }
    }
}
