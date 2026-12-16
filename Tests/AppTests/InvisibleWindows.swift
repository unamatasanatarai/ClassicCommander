import AppKit
import ObjectiveC

/// Tests open real windows (the code under test calls `makeKeyAndOrderFront`, `showWindow`…), but none may
/// appear on the screen or take the keyboard from whoever is working while the suite runs.
///
/// Every way of putting a window on screen (sheets and child windows too) ends in
/// `-[NSWindow orderWindow:relativeTo:]`, except `orderFrontRegardless`; in the test binary only, both
/// first make the window fully transparent and click-through. The window is still ordered in, so
/// `isVisible`, key and main window, first responder and frames behave exactly as in the app; only the
/// pixels are gone. The app's activation policy is `.prohibited`: it never becomes active (never takes
/// the keyboard from the app in front) and window managers such as yabai ignore it, so nothing is tiled.
enum InvisibleWindows {
    private static var installed = false

    static func install() {
        guard !installed else { return }
        installed = true
        NSApp.setActivationPolicy(.prohibited)   // no Dock icon, no menu bar, never activated
        swap(#selector(NSWindow.order(_:relativeTo:)), #selector(NSWindow.cc_invisibleOrder(_:relativeTo:)))
        swap(#selector(NSWindow.orderFrontRegardless), #selector(NSWindow.cc_invisibleOrderFrontRegardless))
    }

    private static func swap(_ appKit: Selector, _ ours: Selector) {
        guard let original = class_getInstanceMethod(NSWindow.self, appKit),
              let replacement = class_getInstanceMethod(NSWindow.self, ours)
        else { fatalError("NSWindow.\(appKit) not found: windows would show during tests") }
        method_exchangeImplementations(original, replacement)
    }

    /// What a window gets before it is ordered in.
    static func hide(_ window: NSWindow) {
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.hasShadow = false
        window.collectionBehavior.insert([.transient, .ignoresCycle])
        window.animationBehavior = .none
    }
}

extension NSWindow {
    @objc func cc_invisibleOrder(_ place: NSWindow.OrderingMode, relativeTo otherWin: Int) {
        if place != .out { InvisibleWindows.hide(self) }
        cc_invisibleOrder(place, relativeTo: otherWin)   // swapped: calls AppKit's original
    }

    @objc func cc_invisibleOrderFrontRegardless() {
        InvisibleWindows.hide(self)
        cc_invisibleOrderFrontRegardless()   // swapped: calls AppKit's original
    }
}
