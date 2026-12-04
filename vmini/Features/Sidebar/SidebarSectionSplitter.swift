import AppKit

/// Drag handle on the divider between the folders and storages sections; the split is kept as a fraction.
@MainActor
final class SidebarSectionSplitter: NSObject {
    static let defaultFraction: CGFloat = 0.5
    static let minimumSectionHeight: CGFloat = 60
    static let handleHeight: CGFloat = 9

    let handle = ResizeHandleView()
    let upperHeightConstraint: NSLayoutConstraint
    private let persistence: WorkspacePersistence
    private weak var container: NSView?
    private let reservedHeight: CGFloat
    private var fraction: CGFloat
    private var dragStartHeight: CGFloat = 0

    init(upperSection: NSView, container: NSView, reservedHeight: CGFloat, persistence: WorkspacePersistence) {
        self.persistence = persistence
        self.container = container
        self.reservedHeight = reservedHeight
        let stored = persistence.sidebarFoldersFraction
        fraction = stored > 0 && stored < 1 ? stored : Self.defaultFraction
        upperHeightConstraint = upperSection.heightAnchor.constraint(equalToConstant: 0)
        super.init()
        handle.translatesAutoresizingMaskIntoConstraints = false
        handle.cursor = .resizeUpDown
        handle.addGestureRecognizer(NSPanGestureRecognizer(target: self, action: #selector(handlePan(_:))))
    }

    private var availableHeight: CGFloat {
        max(0, (container?.bounds.height ?? 0) - reservedHeight)
    }

    func layout() {
        let height = Self.clamp(availableHeight * fraction, available: availableHeight)
        if abs(upperHeightConstraint.constant - height) > 0.5 {
            upperHeightConstraint.constant = height
        }
    }

    static func clamp(_ height: CGFloat, available: CGFloat) -> CGFloat {
        guard available > minimumSectionHeight * 2 else { return available / 2 }
        return min(max(height, minimumSectionHeight), available - minimumSectionHeight)
    }

    @objc
    private func handlePan(_ gesture: NSPanGestureRecognizer) {
        guard let container, availableHeight > 0 else { return }
        switch gesture.state {
        case .began:
            dragStartHeight = upperHeightConstraint.constant
        case .changed:
            let height = Self.clamp(dragStartHeight - gesture.translation(in: container).y, available: availableHeight)
            fraction = height / availableHeight
            upperHeightConstraint.constant = height
        case .ended, .cancelled:
            persistence.sidebarFoldersFraction = fraction
        default:
            break
        }
    }
}
