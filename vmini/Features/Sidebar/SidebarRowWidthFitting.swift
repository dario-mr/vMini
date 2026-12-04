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

    static func contentWidth(of tableView: NSTableView, leadingInset: CGFloat, title: (Int) -> NSAttributedString?) -> CGFloat {
        var width: CGFloat = 0
        for row in 0..<tableView.numberOfRows {
            guard let text = title(row) else { continue }
            let cellOrigin = tableView.frameOfCell(atColumn: 0, row: row).minX
            width = max(width, cellOrigin + leadingInset + iconWidth + iconTextSpacing + ceil(text.size().width) + trailingInset)
        }
        return width
    }

    static func fitColumn(of tableView: NSTableView, contentWidth: CGFloat) -> Bool {
        guard let column = tableView.tableColumns.first else { return false }
        let visibleWidth = tableView.enclosingScrollView?.contentView.bounds.width ?? 0
        let columnRect = tableView.rect(ofColumn: 0)
        let padding = max(0, columnRect.minX * 2 + columnRect.width - column.width)
        let target = max(contentWidth, visibleWidth - padding)
        guard abs(column.width - target) > 0.5 else { return false }
        column.minWidth = 0
        column.width = target
        return true
    }
}

/// Remembers the widest row so resizing the sidebar does not re-measure every title.
/// Reloads clear it; expanding or collapsing changes the row count, which also re-measures.
@MainActor
struct SidebarContentWidthCache {
    private var width: CGFloat?
    private var rowCount = 0

    mutating func invalidate() {
        width = nil
    }

    mutating func width(of tableView: NSTableView, leadingInset: CGFloat, title: (Int) -> NSAttributedString?) -> CGFloat {
        if let width, rowCount == tableView.numberOfRows { return width }
        let measured = SidebarRowWidthFitting.contentWidth(of: tableView, leadingInset: leadingInset, title: title)
        width = measured
        rowCount = tableView.numberOfRows
        return measured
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
    var rowTitle: ((Int) -> NSAttributedString?)? {
        didSet { contentWidth.invalidate() }
    }
    var rowLeadingInset: CGFloat = 0 {
        didSet { contentWidth.invalidate() }
    }
    private var contentWidth = SidebarContentWidthCache()
    private let clipObserver = SidebarClipWidthObserver()

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        clipObserver.observe(self)
    }

    override func reloadData() {
        contentWidth.invalidate()
        super.reloadData()
    }

    override func reloadData(forRowIndexes rowIndexes: IndexSet, columnIndexes: IndexSet) {
        contentWidth.invalidate()
        super.reloadData(forRowIndexes: rowIndexes, columnIndexes: columnIndexes)
        tile()
    }

    override func tile() {
        super.tile()
        guard let rowTitle else { return }
        let width = contentWidth.width(of: self, leadingInset: rowLeadingInset, title: rowTitle)
        if SidebarRowWidthFitting.fitColumn(of: self, contentWidth: width) {
            super.tile()
        }
    }
}

final class SidebarOutlineView: NSOutlineView {
    var rowTitle: ((Int) -> NSAttributedString?)? {
        didSet { contentWidth.invalidate() }
    }
    var rowLeadingInset: CGFloat = 0 {
        didSet { contentWidth.invalidate() }
    }
    private var contentWidth = SidebarContentWidthCache()
    private let clipObserver = SidebarClipWidthObserver()

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        clipObserver.observe(self)
    }

    override func reloadData() {
        contentWidth.invalidate()
        super.reloadData()
    }

    override func reloadData(forRowIndexes rowIndexes: IndexSet, columnIndexes: IndexSet) {
        contentWidth.invalidate()
        super.reloadData(forRowIndexes: rowIndexes, columnIndexes: columnIndexes)
        tile()
    }

    override func reloadItem(_ item: Any?, reloadChildren: Bool) {
        contentWidth.invalidate()
        super.reloadItem(item, reloadChildren: reloadChildren)
        tile()
    }

    override func reloadItem(_ item: Any?) {
        contentWidth.invalidate()
        super.reloadItem(item)
        tile()
    }

    override func tile() {
        super.tile()
        guard let rowTitle else { return }
        let width = contentWidth.width(of: self, leadingInset: rowLeadingInset, title: rowTitle)
        if SidebarRowWidthFitting.fitColumn(of: self, contentWidth: width) {
            super.tile()
        }
    }
}
