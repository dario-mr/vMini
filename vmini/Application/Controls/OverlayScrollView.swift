import AppKit

/// Scrollers stay hidden until scrolling, whatever the system scroll bar setting.
final class OverlayScrollView: NSScrollView {
    // With a mouse attached and "Show scroll bars: Automatic", AppKit resets scroll views made before launch finished to legacy.
    override var scrollerStyle: NSScroller.Style {
        get { super.scrollerStyle }
        set { super.scrollerStyle = .overlay }
    }
}
