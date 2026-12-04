import AppKit

/// Two-line row of the connections list: name above the endpoint host.
final class S3ConnectionCellView: NSTableCellView {
    private typealias Style = S3ConnectionsSheetStyle.Row
    static let identifier = NSUserInterfaceItemIdentifier("S3ConnectionCell")

    private let subtitleField = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        identifier = Self.identifier

        let iconView = NSImageView()
        iconView.image = NSImage(systemSymbolName: "externaldrive.connected.to.line.below", accessibilityDescription: nil)
        iconView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: Style.iconPointSize, weight: .regular)
        iconView.contentTintColor = .controlAccentColor
        imageView = iconView

        let titleField = NSTextField(labelWithString: "")
        titleField.font = Style.titleFont
        titleField.lineBreakMode = .byTruncatingTail
        textField = titleField

        subtitleField.font = Style.subtitleFont
        subtitleField.textColor = .secondaryLabelColor
        subtitleField.lineBreakMode = .byTruncatingMiddle

        let labels = NSStackView(views: [titleField, subtitleField])
        labels.orientation = .vertical
        labels.alignment = .leading
        labels.spacing = Style.lineSpacing
        for subview in [iconView, labels] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            addSubview(subview)
        }
        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Style.iconLeadingInset),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: Style.iconWidth),
            labels.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: Style.iconTextSpacing),
            labels.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -Style.iconLeadingInset),
            labels.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet {
            let isEmphasized = backgroundStyle == .emphasized
            subtitleField.textColor = isEmphasized ? .alternateSelectedControlTextColor.withAlphaComponent(0.75) : .secondaryLabelColor
            imageView?.contentTintColor = isEmphasized ? .alternateSelectedControlTextColor : .controlAccentColor
        }
    }

    func configure(title: String, subtitle: String) {
        textField?.stringValue = title
        subtitleField.stringValue = subtitle
    }
}
