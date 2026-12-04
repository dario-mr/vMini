import AppKit

/// Tunable sizes, spacings and fonts of the storage connections sheet.
enum S3ConnectionsSheetStyle {
    enum Sheet {
        static let minimumWidth: CGFloat = 1000
        static let minimumHeight: CGFloat = 800
        static let contentHorizontalInset: CGFloat = 32
        static let contentTopInset: CGFloat = 28
        static let contentBottomSpacing: CGFloat = 20
        static let footerVerticalInset: CGFloat = 12
        static let footerHorizontalInset: CGFloat = 20
        static var emptyStateFont: NSFont { .systemFont(ofSize: 13) }
    }

    enum Sidebar {
        static let width: CGFloat = 300
        static let topInset: CGFloat = 12
        static let rowHeight: CGFloat = 40
        static let buttonSize = NSSize(width: 24, height: 22)
        static let buttonSpacing: CGFloat = 2
    }

    enum Row {
        static let iconPointSize: CGFloat = 16
        static let iconWidth: CGFloat = 22
        static let iconLeadingInset: CGFloat = 4
        static let iconTextSpacing: CGFloat = 8
        static var titleFont: NSFont { .systemFont(ofSize: 13, weight: .medium) }
        static var subtitleFont: NSFont { .systemFont(ofSize: 11) }
        static let lineSpacing: CGFloat = 1
    }

    enum Header {
        static let tileSize: CGFloat = 44
        static let tileCornerRadius: CGFloat = 10
        static let iconPointSize: CGFloat = 22
        static var titleFont: NSFont { .systemFont(ofSize: 17, weight: .semibold) }
        static var subtitleFont: NSFont { .systemFont(ofSize: 12) }
        static let tileTextSpacing: CGFloat = 12
        static let lineSpacing: CGFloat = 2
    }

    enum Form {
        static let sectionSpacing: CGFloat = 22
        static var sectionTitleFont: NSFont { .systemFont(ofSize: 14, weight: .semibold) }
        static let sectionTitleSpacing: CGFloat = 10
        static let labelWidth: CGFloat = 92
        static let rowSpacing: CGFloat = 8
        static let labelFieldSpacing: CGFloat = 10
        static var helpFont: NSFont { .systemFont(ofSize: 11) }
        static let helpTopPadding: CGFloat = -4
        static let revealButtonSpacing: CGFloat = 6
    }

    enum Actions {
        static var statusFont: NSFont { .systemFont(ofSize: 12) }
        static let spacing: CGFloat = 6
        static let spacingAfterTestButton: CGFloat = 8
        static let spacingBeforeSaveButton: CGFloat = 16
    }
}
