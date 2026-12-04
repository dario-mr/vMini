import AppKit

@MainActor
final class OpenFilesSidebarResizer: NSObject {
    static let minimumWidth: CGFloat = 220
    static let minimumEditorWidth: CGFloat = 80
    static let defaultWidth: CGFloat = 300
    static let handleWidth: CGFloat = 12

    private let persistence: WorkspacePersistence
    private weak var view: NSView?
    private var widthConstraint: NSLayoutConstraint?
    private var dragStartWidth: CGFloat = 0

    init(persistence: WorkspacePersistence) {
        self.persistence = persistence
    }

    override convenience init() {
        self.init(persistence: .shared)
    }

    func storedWidth() -> CGFloat {
        let width = persistence.openFilesSidebarWidth
        guard width > 0 else { return Self.defaultWidth }
        return max(width, Self.minimumWidth)
    }

    func attach(to handle: ResizeHandleView, in view: NSView, widthConstraint: NSLayoutConstraint) {
        self.view = view
        self.widthConstraint = widthConstraint

        let panGesture = NSPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        handle.addGestureRecognizer(panGesture)
        handle.cursor = .resizeLeftRight
    }

    @objc
    private func handlePan(_ gestureRecognizer: NSPanGestureRecognizer) {
        guard
            let widthConstraint,
            let view
        else {
            return
        }

        switch gestureRecognizer.state {
        case .began:
            dragStartWidth = widthConstraint.constant
        case .changed:
            let translation = gestureRecognizer.translation(in: view).x
            widthConstraint.constant = clamp(dragStartWidth + translation, in: view)
        case .ended, .cancelled:
            let shownWidth = (widthConstraint.firstItem as? NSView)?.frame.width ?? widthConstraint.constant
            let finalWidth = clamp(min(widthConstraint.constant, shownWidth), in: view)
            widthConstraint.constant = finalWidth
            persistence.openFilesSidebarWidth = finalWidth
        default:
            break
        }
    }

    private func clamp(_ width: CGFloat, in view: NSView) -> CGFloat {
        let maximumWidth = max(Self.minimumWidth, view.bounds.width - Self.minimumEditorWidth)
        return min(max(width, Self.minimumWidth), maximumWidth)
    }
}
