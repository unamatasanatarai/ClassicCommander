import AppKit

/// The one button of a dialog that Return presses, drawn with a single crisp accent outline.
///
/// - When a window opens, its main action (the button with the Return key equivalent) is active.
/// - Tab, Shift-Tab, the arrows or a click onto a push button make that button active.
/// - Focus moving to a text field, checkbox or list leaves the active button where it was.
/// - Return (and Enter) presses the active button from anywhere in the dialog, except a list
///   (lists use Return themselves) and a multi-line text area, where ⌘Return does it.
/// - A disabled active button stays active (outline grey) and Return does nothing; Tab and the
///   arrows still move on from it.
/// There is no separate "default button" look: the outline only ever marks the active button.
enum ActiveButton {
    /// The button chosen in each window (weak both ways: closing a window forgets it).
    private static let chosen = NSMapTable<NSWindow, NSButton>.weakToWeakObjects()

    /// The active button of `window`: the one last moved to, or else its main action.
    static func active(in window: NSWindow) -> NSButton? {
        if let button = chosen.object(forKey: window), button.window === window, !button.isHiddenOrHasHiddenAncestor {
            return button
        }
        guard let root = window.contentView else { return nil }
        return mainAction(in: root)
    }

    /// The button with the Return key equivalent (the dialog's main action), if any.
    static func mainAction(in view: NSView) -> NSButton? {
        guard !view.isHidden else { return nil }
        if let b = view as? NSButton, b.keyEquivalent == "\r", AppWindows.isPushButton(b) { return b }
        for sub in view.subviews {
            if let found = mainAction(in: sub) { return found }
        }
        return nil
    }

    static func isActive(_ button: NSButton) -> Bool {
        guard let window = button.window else { return false }
        return active(in: window) === button
    }

    /// Makes `button` its window's active button and redraws the old and the new one.
    static func setActive(_ button: NSButton) {
        guard let window = button.window, AppWindows.isPushButton(button) else { return }
        let old = active(in: window)
        chosen.setObject(button, forKey: window)
        old?.needsDisplay = true
        button.needsDisplay = true
    }

    /// Forgets the choice, so the window opens next time on its main action again.
    static func reset(in window: NSWindow) {
        let old = chosen.object(forKey: window)
        chosen.removeObject(forKey: window)
        old?.needsDisplay = true
    }

    /// When a window opens with the focus on some other push button (an alert focuses Cancel, say),
    /// the focus moves to the active button, so Space and Return press the same, one outlined button.
    static func focusActive(in window: NSWindow) {
        guard let focused = window.firstResponder as? NSButton, AppWindows.isPushButton(focused),
              let button = active(in: window), button !== focused, button.canBecomeKeyView else { return }
        window.makeFirstResponder(button)
        focused.needsDisplay = true
    }

    /// After a key moved the focus (Tab, Shift-Tab): a push button that now has it becomes active.
    static func followFocus(in window: NSWindow) {
        guard let button = window.firstResponder as? NSButton, AppWindows.isPushButton(button) else { return }
        setActive(button)
    }

    /// Return / Enter: presses the active button. False when the key is left to the focused control.
    static func handleReturn(_ event: NSEvent, in window: NSWindow) -> Bool {
        guard event.keyCode == KeyCode.returnKey || event.keyCode == KeyCode.keypadEnter else { return false }
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if keyIsLeft(to: window.firstResponder, modifiers: mods) { return false }
        guard let button = active(in: window) else { return false }
        if button.isEnabled { button.performClick(nil) }
        return true
    }

    /// Return with these modifiers belongs to the focused control: a list's, a text area's (a new
    /// line; ⌘Return still presses the button), or any modified Return elsewhere.
    private static func keyIsLeft(to responder: NSResponder?, modifiers mods: NSEvent.ModifierFlags) -> Bool {
        if responder is NSTableView { return true }
        if let text = responder as? NSTextView, !text.isFieldEditor { return mods != [.command] }
        return !mods.isEmpty
    }
}
