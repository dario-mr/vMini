import AppKit
import XCTest
@testable import vmini

@MainActor
final class SidebarPerformanceTests: XCTestCase {
    private final class Tree: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate {
        final class Node {
            let title: String
            let children: [Node]
            init(_ title: String, _ children: [Node] = []) { self.title = title; self.children = children }
        }

        let roots: [Node]

        init(folders: Int, filesPerFolder: Int) {
            roots = (0..<folders).map { folder in
                Node("module-\(folder)", (0..<filesPerFolder).map { Node("Component\(folder)_\($0)_ViewController.swift") })
            }
        }

        func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
            (item as? Node)?.children.count ?? roots.count
        }

        func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
            (item as? Node)?.children[index] ?? roots[index]
        }

        func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
            !((item as? Node)?.children.isEmpty ?? true)
        }

        func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
            NSTextField(labelWithString: (item as? Node)?.title ?? "")
        }
    }

    func testLargeExpandedTreeResize() throws {
        guard ProcessInfo.processInfo.environment["VMINI_RUN_PERFORMANCE_BENCHMARK"] == "1" else {
            throw XCTSkip("Run scripts/benchmark-performance.sh to measure sidebar layout")
        }
        _ = NSApplication.shared
        let tree = Tree(folders: 50, filesPerFolder: 100)
        let scrollView = OverlayScrollView(frame: NSRect(x: 0, y: 0, width: 260, height: 800))
        let outlineView = SidebarOutlineView()
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Column"))
        outlineView.addTableColumn(column)
        outlineView.outlineTableColumn = column
        outlineView.headerView = nil
        outlineView.style = .sourceList
        outlineView.dataSource = tree
        outlineView.delegate = tree
        // Builds a fresh attributed title per row, as the folders sidebar does.
        outlineView.rowTitle = { row in
            (outlineView.item(atRow: row) as? Tree.Node).map {
                NSAttributedString(string: $0.title, attributes: [
                    .font: NSFont.systemFont(ofSize: 13, weight: $0.children.isEmpty ? .regular : .medium),
                    .foregroundColor: NSColor.labelColor,
                ])
            }
        }
        scrollView.documentView = outlineView
        SidebarRowWidthFitting.configure(outlineView, in: scrollView)
        outlineView.reloadData()
        tree.roots.forEach { outlineView.expandItem($0) }
        XCTAssertEqual(outlineView.numberOfRows, 5_050)

        // Widths straddle the longest title, so the column alternates between filling the view and overflowing it.
        let widths: [CGFloat] = [180, 420, 260, 520]
        var samples: [Double] = []
        for sample in 0..<(PerformanceBenchmark.warmSampleCount + 3) {
            let width = widths[sample % widths.count]
            let start = DispatchTime.now().uptimeNanoseconds
            scrollView.frame.size.width = width
            outlineView.tile()
            if sample >= 3 { samples.append(PerformanceBenchmark.elapsedMilliseconds(since: start)) }
            XCTAssertGreaterThanOrEqual(outlineView.frame.width, scrollView.contentView.bounds.width - 0.5)
        }
        PerformanceBenchmark.emit("sidebar.resize.5000-rows", classification: "sidebar-layout",
            boundary: "width-change-to-column-refit", inputUTF16Length: 0, samples: samples, includeP95: true)
    }
}
