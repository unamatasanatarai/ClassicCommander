import AppKit

/// A small square popup (a calendar, …) instead of AppKit's rounded popover: a borderless panel with
/// the controls' one-pixel border, right under the view it opens from, as wide as its content.
/// Esc or a click elsewhere closes it.
final class SquarePopup: NSObject, NSWindowDelegate {
    static let padding: CGFloat = 6

    let content: NSView
    let panel: ListPopupPanel
    private weak var anchorWindow: NSWindow?
    private var escMonitor: Any?

    var isShown: Bool { panel.isVisible }

    init(content: NSView) {
        self.content = content
        panel = ListPopupPanel(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
                               styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        super.init()
        panel.level = .popUpMenu
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = true
        panel.delegate = self
        let box = ListPopupBox()
        box.addSubview(content)
        panel.contentView = box
    }

    /// Opens under `anchor` (over it when there is no room below), its left edge on the anchor's.
    func show(below anchor: NSView) {
        guard place(below: anchor) else { return }
        panel.orderFront(nil)
        panel.makeKey()
        if escMonitor == nil {
            escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self = self, event.window === self.panel, event.keyCode == KeyCode.escape else { return event }
                self.close()
                return nil
            }
        }
    }

    /// Sizes and places the panel under `anchor` without showing it (false: the anchor is in no window).
    @discardableResult
    func place(below anchor: NSView) -> Bool {
        guard let window = anchor.window else { return false }
        anchorWindow = window
        let size = content.fittingSize
        content.frame = NSRect(x: Self.padding, y: Self.padding, width: size.width, height: size.height)
        let frameSize = NSSize(width: size.width + Self.padding * 2, height: size.height + Self.padding * 2)
        let field = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? field.insetBy(dx: 0, dy: -1e4)
        let below = field.minY - 1 - frameSize.height
        let y = below >= visible.minY ? below : field.maxY + 1
        let x = min(max(field.minX, visible.minX), visible.maxX - frameSize.width)
        panel.appearance = anchor.effectiveAppearance
        panel.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: frameSize), display: false)
        panel.contentView?.needsDisplay = true
        return true
    }

    /// Closes it and gives the keyboard back to the window it opened from.
    func close() {
        guard isShown else { return }
        panel.orderOut(nil)
        anchorWindow?.makeKey()
        removeMonitor()
    }

    /// A click elsewhere: it closes, the keyboard stays where it went.
    func windowDidResignKey(_ notification: Notification) {
        panel.orderOut(nil)
        removeMonitor()
    }

    private func removeMonitor() {
        if let monitor = escMonitor { NSEvent.removeMonitor(monitor) }
        escMonitor = nil
    }
}
