import AppKit

/// A dialog's button row, in the one order every dialog uses (docs/DESIGN_SYSTEM.md §4.2):
///
///     [leading: other actions, a status or checkbox] — flexible space — [Cancel] [Primary]
///
/// The primary is always rightmost and Return presses it; Esc presses Cancel. Buttons are
/// `controlSpacing` apart and at least `buttonMinWidth` wide. One control: Tab visits its buttons in
/// order (`AppWindows.setTabOrder`), the leading ones first.
///
///     let row = ButtonRow(leading: [testButton], cancel: UI.cancelButton(), primary: UI.primaryButton("OK"))
final class ButtonRow: NSStackView, CompositeControl {
    let leading: [NSView]
    let cancel: NSButton?
    let primary: NSButton?

    init(leading: [NSView] = [], cancel: NSButton? = nil, primary: NSButton? = nil) {
        self.leading = leading
        self.cancel = cancel
        self.primary = primary
        super.init(frame: .zero)
        cancel?.keyEquivalent = "\u{1b}"
        primary?.keyEquivalent = "\r"
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)   // the space takes the slack, never a button
        for view in leading + [spacer] + [cancel, primary].compactMap({ $0 }) { addArrangedSubview(view) }
        orientation = .horizontal
        spacing = AppWindows.Layout.controlSpacing
        alignment = .centerY
        for button in buttons {
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: AppWindows.Layout.buttonMinWidth).isActive = true
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The push buttons of the row, left to right (a leading checkbox or label is not one).
    var buttons: [NSButton] {
        (leading + [cancel, primary].compactMap { $0 }).compactMap { $0 as? NSButton }.filter(AppWindows.isPushButton)
    }

    /// Tab: the leading controls (not labels), then Cancel, then the primary.
    var keyViews: [NSView] {
        let controls = leading.filter { view in
            guard let control = view as? NSControl else { return false }
            return (control as? NSTextField)?.isEditable ?? true
        }
        return controls + [cancel, primary].compactMap { $0 }
    }
}
