import AppKit
import XCTest
@testable import vmini

@MainActor
final class SidebarRowWidthFittingTests: XCTestCase {
    private final class Rows: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        func numberOfRows(in tableView: NSTableView) -> Int { 3 }
        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            NSTextField(labelWithString: "row")
        }
    }

    func testListGrowsPastTheVisibleWidthForLongNamesAndFillsItOtherwise() {
        _ = NSApplication.shared
        let rows = Rows()
        let scrollView = OverlayScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 300))
        let tableView = SidebarTableView()
        tableView.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Column")))
        tableView.headerView = nil
        tableView.style = .sourceList
        tableView.dataSource = rows
        tableView.delegate = rows
        var title = String(repeating: "long-name-", count: 10)
        tableView.rowTitle = { _ in NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 13)]) }
        scrollView.documentView = tableView
        SidebarRowWidthFitting.configure(tableView, in: scrollView)
        tableView.reloadData()

        XCTAssertGreaterThan(tableView.frame.width, 600, "long names make the list scroll horizontally")
        XCTAssertEqual(scrollView.horizontalScroller?.scrollerStyle, .overlay, "scrollers hide when not scrolling")
        XCTAssertEqual(scrollView.verticalScroller?.scrollerStyle, .overlay)

        title = "short"
        scrollView.frame.size.width = 1200
        tableView.reloadData()
        XCTAssertEqual(tableView.frame.width, scrollView.contentView.bounds.width, accuracy: 0.5, "short names fill the sidebar without a scrollbar")
    }

    func testResizingReusesMeasuredWidthsButRowReloadsRefit() {
        _ = NSApplication.shared
        let rows = Rows()
        let scrollView = OverlayScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 300))
        let tableView = SidebarTableView()
        tableView.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Column")))
        tableView.headerView = nil
        tableView.dataSource = rows
        tableView.delegate = rows
        var title = "short"
        var measuredRows = 0
        tableView.rowTitle = { _ in
            measuredRows += 1
            return NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 13)])
        }
        scrollView.documentView = tableView
        SidebarRowWidthFitting.configure(tableView, in: scrollView)
        tableView.reloadData()
        tableView.tile()

        measuredRows = 0
        for width: CGFloat in [180, 420, 260] {
            scrollView.frame.size.width = width
            tableView.tile()
            XCTAssertEqual(tableView.frame.width, scrollView.contentView.bounds.width, accuracy: 0.5)
        }
        XCTAssertEqual(measuredRows, 0, "resizing alone must not re-measure row titles")

        title = String(repeating: "renamed-", count: 12)
        tableView.reloadData(forRowIndexes: IndexSet(integer: 1), columnIndexes: IndexSet(integer: 0))
        XCTAssertGreaterThan(tableView.frame.width, 600, "a renamed row with the same row count must still refit")
    }

    func testExpandingAndCollapsingRefitsTheColumn() {
        _ = NSApplication.shared
        let tree = Tree()
        tree.root.children = [Tree.Node(String(repeating: "long-object-name-", count: 8))]
        let scrollView = OverlayScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 300))
        let outlineView = SidebarOutlineView()
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Column"))
        outlineView.addTableColumn(column)
        outlineView.outlineTableColumn = column
        outlineView.headerView = nil
        outlineView.dataSource = tree
        outlineView.delegate = tree
        outlineView.rowTitle = { row in
            (outlineView.item(atRow: row) as? Tree.Node).map { NSAttributedString(string: $0.title, attributes: [.font: NSFont.systemFont(ofSize: 13)]) }
        }
        scrollView.documentView = outlineView
        SidebarRowWidthFitting.configure(outlineView, in: scrollView)
        outlineView.reloadData()
        XCTAssertEqual(outlineView.frame.width, scrollView.contentView.bounds.width, accuracy: 0.5)

        outlineView.expandItem(tree.root)
        XCTAssertGreaterThan(outlineView.frame.width, 600, "expanding a long child must widen the list")

        outlineView.collapseItem(tree.root)
        XCTAssertEqual(outlineView.frame.width, scrollView.contentView.bounds.width, accuracy: 0.5, "collapsing it must shrink the list back")
    }

    func testOverlayScrollViewIgnoresTheLegacyStyleAppKitAppliesAfterLaunch() {
        let scrollView = OverlayScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .legacy
        XCTAssertEqual(scrollView.scrollerStyle, .overlay)
        XCTAssertEqual(scrollView.verticalScroller?.scrollerStyle, .overlay)
    }

    private final class Tree: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate {
        final class Node {
            let title: String
            var children: [Node]
            init(_ title: String, _ children: [Node] = []) { self.title = title; self.children = children }
        }

        let root = Node("bucket", [Node("Loading…")])

        func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int { (item as? Node)?.children.count ?? 1 }
        func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any { (item as? Node)?.children[index] ?? root }
        func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool { item as AnyObject === root }
        func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
            NSTextField(labelWithString: (item as? Node)?.title ?? "")
        }
    }

    func testOutlineRefitsWhenLazilyLoadedChildrenReplaceAPlaceholder() {
        _ = NSApplication.shared
        let tree = Tree()
        let scrollView = OverlayScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 300))
        let outlineView = SidebarOutlineView()
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Column"))
        outlineView.addTableColumn(column)
        outlineView.outlineTableColumn = column
        outlineView.headerView = nil
        outlineView.style = .sourceList
        outlineView.dataSource = tree
        outlineView.delegate = tree
        outlineView.rowTitle = { row in
            (outlineView.item(atRow: row) as? Tree.Node).map { NSAttributedString(string: $0.title, attributes: [.font: NSFont.systemFont(ofSize: 13)]) }
        }
        scrollView.documentView = outlineView
        SidebarRowWidthFitting.configure(outlineView, in: scrollView)
        outlineView.reloadData()
        outlineView.expandItem(tree.root)
        XCTAssertEqual(outlineView.frame.width, scrollView.contentView.bounds.width, accuracy: 0.5)

        tree.root.children = [Tree.Node(String(repeating: "long-object-name-", count: 8)), Tree.Node("short")]
        outlineView.reloadItem(tree.root, reloadChildren: true)

        XCTAssertGreaterThan(outlineView.frame.width, 600, "a long name loaded after expanding must make the list scroll")
    }
}
