import AppKit

@MainActor
enum SidebarRowWidthFitting {
    static let iconWidth: CGFloat = 16
    static let iconTextSpacing: CGFloat = 6
    static let trailingInset: CGFloat = 12

    static func configure(_ tableView: NSTableView, in scrollView: NSScrollView) {
        tableView.columnAutoresizingStyle = .noColumnAutoresizing
        tableView.tableColumns.first?.resizingMask = []
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
    }

    static func fitColumn(of tableView: NSTableView, leadingInset: CGFloat, title: (Int) -> NSAttributedString?) -> Bool {
        guard let column = tableView.tableColumns.first else { return false }
        var width: CGFloat = 0
        for row in 0..<tableView.numberOfRows {
            guard let text = title(row) else { continue }
            let cellOrigin = tableView.frameOfCell(atColumn: 0, row: row).minX
            width = max(width, cellOrigin + leadingInset + iconWidth + iconTextSpacing + ceil(text.size().width) + trailingInset)
        }
        let visibleWidth = tableView.enclosingScrollView?.contentView.bounds.width ?? 0
        let columnRect = tableView.rect(ofColumn: 0)
        let padding = max(0, columnRect.minX * 2 + columnRect.width - column.width)
        let target = max(width, visibleWidth - padding)
        guard abs(column.width - target) > 0.5 else { return false }
        column.minWidth = 0
        column.width = target
        return true
    }
}

@MainActor
final class SidebarClipWidthObserver {
    private var observation: NSObjectProtocol?

    func observe(_ tableView: NSTableView) {
        observation.map(NotificationCenter.default.removeObserver)
        guard let clipView = tableView.superview as? NSClipView else { return }
        clipView.postsFrameChangedNotifications = true
        observation = NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: clipView, queue: .main) { [weak tableView] _ in
            MainActor.assumeIsolated { tableView?.tile() }
        }
    }
}

final class SidebarTableView: NSTableView {
    var rowTitle: ((Int) -> NSAttributedString?)?
    var rowLeadingInset: CGFloat = 0
    private let clipObserver = SidebarClipWidthObserver()

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        clipObserver.observe(self)
    }

    override func tile() {
        super.tile()
        if let rowTitle, SidebarRowWidthFitting.fitColumn(of: self, leadingInset: rowLeadingInset, title: rowTitle) {
            super.tile()
        }
    }
}

final class SidebarOutlineView: NSOutlineView {
    var rowTitle: ((Int) -> NSAttributedString?)?
    var rowLeadingInset: CGFloat = 0
    private let clipObserver = SidebarClipWidthObserver()

    override func reloadItem(_ item: Any?, reloadChildren: Bool) {
        super.reloadItem(item, reloadChildren: reloadChildren)
        tile()
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        clipObserver.observe(self)
    }

    override func tile() {
        super.tile()
        if let rowTitle, SidebarRowWidthFitting.fitColumn(of: self, leadingInset: rowLeadingInset, title: rowTitle) {
            super.tile()
        }
    }
}
