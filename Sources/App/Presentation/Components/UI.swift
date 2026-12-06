import AppKit

/// The form-controls library: every control of the "All Controls" showcase (Form controls), built in
/// one place. Windows build their controls here and only here, so a control looks and behaves the same
/// in every dialog (docs/DESIGN_SYSTEM.md).
///
/// - Single controls are functions returning the plain AppKit control, already set up. They stay plain
///   AppKit (no subclasses): `SquareControls` draws them square.
/// - Controls made of several parts are their own views: `NumberField` (field and arrows), `PickerField`
///   (field and `>>`), `TextArea` (scroll view and text view), `ButtonRow` (the dialog's buttons).
/// - Anything that may need to be wider takes `width:` (exactly that wide) or `minWidth:` (at least
///   that wide). Nothing takes a height: every box is `SquareControls.boxHeight`.
enum UI {
    /// Default widths, so the same control has the same width everywhere.
    enum Width {
        /// A text field, combo box or password field in a form.
        static let field: CGFloat = 150
        /// A number field (without its arrows).
        static let number: CGFloat = 60
        /// The `>>` button beside a field.
        static let picker: CGFloat = 40
        /// An icon-only push button.
        static let iconButton: CGFloat = 32
        /// A toggle with a one-glyph title (→, =, ≠).
        static let glyphToggle: CGFloat = 34
        /// A colour well.
        static let colorWell: CGFloat = 44
        /// A help note before it wraps.
        static let note: CGFloat = 480
    }

    // MARK: - Labels

    /// A form label ("Name:") or plain text: 13 pt, `.labelColor`.
    static func label(_ text: String) -> NSTextField {
        NSTextField(labelWithString: text)
    }

    /// Text that wraps onto more lines when it does not fit.
    static func wrappingLabel(_ text: String = "") -> NSTextField {
        NSTextField(wrappingLabelWithString: text)
    }

    /// The heading of a group of controls (an Options section): 13 pt semibold.
    static func heading(_ text: String) -> NSTextField {
        let label = label(text)
        label.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        return label
    }

    /// Text of less importance: `.secondaryLabelColor`.
    static func secondaryLabel(_ text: String = "") -> NSTextField {
        let label = label(text)
        label.textColor = .secondaryLabelColor
        return label
    }

    /// Something went wrong: `AppWindows.errorText`.
    static func errorLabel(_ text: String = "") -> NSTextField {
        let label = label(text)
        label.textColor = AppWindows.errorText
        return label
    }

    /// A help note under a control: 11 pt, `.secondaryLabelColor`, wrapping at `width`.
    static func note(_ text: String, width: CGFloat = Width.note) -> NSTextField {
        let note = wrappingLabel(text)
        note.textColor = .secondaryLabelColor
        note.font = .systemFont(ofSize: 11)
        note.preferredMaxLayoutWidth = width
        return note
    }

    /// A path, hash or command shown read-only: 12 pt monospaced.
    static func monoLabel(_ text: String = "") -> NSTextField {
        let label = label(text)
        label.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        return label
    }

    /// The font of dates and sizes in a list's columns: the system font with digits all one width, so
    /// a column of dates or sizes lines up from row to row (the file panels use the same).
    static let columnFont = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)

    /// A date in a list's column (`columnFont`). Its column: `ListView.Column.date`.
    static func dateLabel(_ text: String) -> NSTextField {
        let label = label(text)
        label.font = columnFont
        return label
    }

    /// A size or count in a list's column: `columnFont`, right-aligned.
    static func numberLabel(_ text: String) -> NSTextField {
        let label = label(text)
        label.font = columnFont
        label.alignment = .right
        return label
    }

    /// "● Finished (3 failed)": a coloured dot, then the text in `.labelColor`.
    static func statusDot(_ text: String, colour: NSColor) -> NSTextField {
        let label = label("")
        label.attributedStringValue = statusDotText(text, colour: colour)
        return label
    }

    /// The text of a `statusDot`, for a label that changes it.
    static func statusDotText(_ text: String, colour: NSColor) -> NSAttributedString {
        let dot = NSMutableAttributedString(string: "● ", attributes: [.foregroundColor: colour])
        dot.append(NSAttributedString(string: text, attributes: [.foregroundColor: NSColor.labelColor]))
        return dot
    }

    // MARK: - Text inputs

    /// An editable text field.
    static func textField(_ text: String = "", placeholder: String? = nil,
                          width: CGFloat? = nil, minWidth: CGFloat? = nil) -> NSTextField {
        let field = NSTextField(string: text)
        field.placeholderString = placeholder
        return sized(field, width: width, minWidth: minWidth)
    }

    /// A password field (secure; `SquareSecureTextField` draws it square).
    static func secureField(width: CGFloat? = nil, minWidth: CGFloat? = nil) -> NSSecureTextField {
        sized(NSSecureTextField(), width: width, minWidth: minWidth)
    }

    /// A search field with the magnifier.
    static func searchField(placeholder: String? = nil, width: CGFloat? = nil, minWidth: CGFloat? = nil) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = placeholder
        return sized(field, width: width, minWidth: minWidth)
    }

    /// A text field with a history list (↓ opens it).
    static func comboBox(_ items: [String] = [], width: CGFloat? = nil, minWidth: CGFloat? = nil) -> NSComboBox {
        let combo = NSComboBox()
        if !items.isEmpty { combo.addItems(withObjectValues: items) }
        return sized(combo, width: width, minWidth: minWidth)
    }

    /// A date typed like text, with its calendar icon (attach it to the window's `DateFieldCalendar`).
    static func dateField() -> DateField { DateField() }

    // MARK: - Choices

    /// A pop-up of exclusive choices.
    static func select(_ titles: [String] = [], target: AnyObject? = nil, action: Selector? = nil,
                       width: CGFloat? = nil, minWidth: CGFloat? = nil) -> NSPopUpButton {
        let popup = NSPopUpButton()
        popup.addItems(withTitles: titles)
        wire(popup, target, action)
        return sized(popup, width: width, minWidth: minWidth)
    }

    /// A menu of actions under a fixed title ("Actions ⌄").
    static func pullDown(_ title: String, items: [String], target: AnyObject? = nil, action: Selector? = nil) -> NSPopUpButton {
        let popup = NSPopUpButton(frame: .zero, pullsDown: true)
        popup.addItems(withTitles: [title] + items)
        wire(popup, target, action)
        return popup
    }

    /// An on/off choice; the title says what "on" does.
    static func checkbox(_ title: String, on: Bool = false, target: AnyObject? = nil, action: Selector? = nil) -> NSButton {
        let box = NSButton(checkboxWithTitle: title, target: target, action: action)
        if on { box.state = .on }
        return box
    }

    /// One of a set of exclusive choices (a `RadioGroup` keeps them exclusive).
    static func radio(_ title: String, on: Bool = false, target: AnyObject? = nil, action: Selector? = nil) -> NSButton {
        let radio = NSButton(radioButtonWithTitle: title, target: target, action: action)
        radio.state = on ? .on : .off
        return radio
    }

    /// Side-by-side exclusive choices, one selected.
    static func segments(_ labels: [String], selected: Int = 0, target: AnyObject? = nil, action: Selector? = nil) -> NSSegmentedControl {
        let segments = NSSegmentedControl(labels: labels, trackingMode: .selectOne, target: target, action: action)
        segments.selectedSegment = selected
        return segments
    }

    // MARK: - Buttons

    /// A push button.
    static func button(_ title: String, target: AnyObject? = nil, action: Selector? = nil,
                       width: CGFloat? = nil, minWidth: CGFloat? = nil) -> NSButton {
        let button = NSButton(title: title, target: target, action: action)
        button.bezelStyle = .rounded
        return sized(button, width: width, minWidth: minWidth)
    }

    /// The dialog's main action: Return presses it.
    static func primaryButton(_ title: String, target: AnyObject? = nil, action: Selector? = nil) -> NSButton {
        let button = button(title, target: target, action: action)
        button.keyEquivalent = "\r"
        return button
    }

    /// The dialog's way out: Esc presses it.
    static func cancelButton(_ title: String = "Cancel", target: AnyObject? = nil, action: Selector? = nil) -> NSButton {
        let button = button(title, target: target, action: action)
        button.keyEquivalent = "\u{1b}"
        return button
    }

    /// The `>>` button that picks a field's value: 40 pt, its tooltip ("Choose the …") also its
    /// accessibility label. `PickerField` puts it beside its field.
    static func pickerButton(tooltip: String, target: AnyObject? = nil, action: Selector? = nil) -> NSButton {
        let button = button(">>", target: target, action: action, width: Width.picker)
        button.toolTip = tooltip
        button.setAccessibilityLabel(tooltip)
        return button
    }

    /// An icon-only push button (a square box like the other buttons).
    static func iconButton(symbol: String, tooltip: String, target: AnyObject? = nil, action: Selector? = nil,
                           width: CGFloat = Width.iconButton) -> NSButton {
        let button = NSButton(image: symbolImage(symbol, tooltip), target: target, action: action)
        button.bezelStyle = .rounded
        button.imagePosition = .imageOnly
        button.toolTip = tooltip
        return sized(button, width: width, minWidth: nil)
    }

    /// A borderless icon (a list row's cancel or retry): 16 pt symbol, no box.
    static func plainIconButton(symbol: String, tooltip: String, target: AnyObject? = nil, action: Selector? = nil) -> NSButton {
        let button = NSButton(image: symbolImage(symbol, tooltip), target: target, action: action)
        button.isBordered = false
        button.toolTip = tooltip
        button.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 16, weight: .regular)
        return button
    }

    /// A push button that stays in or out (a filter). A one-glyph title (→ = ≠) is drawn large in
    /// `colour`, its ink centred in the box (`SquareButtonCell.drawGlyph`); a word keeps the button font.
    static func toggle(_ title: String, on: Bool, colour: NSColor = .labelColor, target: AnyObject? = nil,
                       action: Selector? = nil, width: CGFloat? = nil) -> NSButton {
        let button = NSButton(title: title, target: target, action: action)
        button.setButtonType(.pushOnPushOff)
        button.bezelStyle = .rounded
        button.state = on ? .on : .off
        if title.count == 1 {
            let font = NSFont.boldSystemFont(ofSize: 15)
            button.attributedTitle = NSAttributedString(string: title, attributes: [.foregroundColor: colour, .font: font])
            return sized(button, width: width ?? Width.glyphToggle, minWidth: nil)
        }
        return sized(button, width: width, minWidth: nil)
    }

    // MARK: - Progress, colour, structure

    /// A bar from 0 to `max` (`value` nil: indeterminate, "busy").
    static func progressBar(value: Double? = 0, max: Double = 100, small: Bool = false, width: CGFloat? = nil) -> NSProgressIndicator {
        let bar = NSProgressIndicator()
        bar.isIndeterminate = value == nil
        bar.minValue = 0
        bar.maxValue = max
        bar.doubleValue = value ?? 0
        if small { bar.controlSize = .small }
        return sized(bar, width: width, minWidth: nil)
    }

    /// A small spinning wheel.
    static func spinner() -> NSProgressIndicator {
        let spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .small
        return spinner
    }

    /// A colour well, 44 × 21 (`SquareColorWell`).
    static func colorWell(_ colour: NSColor? = nil, width: CGFloat = Width.colorWell) -> SquareColorWell {
        let well = SquareColorWell()
        if let colour { well.color = colour }
        well.widthAnchor.constraint(equalToConstant: width).isActive = true
        well.heightAnchor.constraint(equalToConstant: SquareControls.boxHeight).isActive = true
        return well
    }

    /// A horizontal line between groups (`vertical`: a line between columns, as tall as its row).
    static func separator(width: CGFloat? = nil, vertical: Bool = false) -> NSBox {
        let line = NSBox()
        line.boxType = .separator
        if vertical { line.widthAnchor.constraint(equalToConstant: 1).isActive = true }
        return sized(line, width: width, minWidth: nil)
    }

    /// A box with a title over its content (8 points of space around the content).
    static func titledBox(_ title: String, content: NSView, width: CGFloat? = nil) -> NSBox {
        let box = NSBox()
        box.title = title
        content.translatesAutoresizingMaskIntoConstraints = false
        if let inside = box.contentView {
            inside.addSubview(content)
            NSLayoutConstraint.activate([
                content.leadingAnchor.constraint(equalTo: inside.leadingAnchor, constant: 8),
                content.topAnchor.constraint(equalTo: inside.topAnchor, constant: 8),
                content.bottomAnchor.constraint(equalTo: inside.bottomAnchor, constant: -8),
            ])
        }
        return sized(box, width: width, minWidth: nil)
    }

    /// Tabs with a page each (`SquareTabView`).
    static func tabView(_ pages: [(title: String, view: NSView)], width: CGFloat? = nil) -> SquareTabView {
        let tabs = SquareTabView()
        for page in pages {
            let item = NSTabViewItem(identifier: page.title)
            item.label = page.title
            item.view = page.view
            tabs.addTabViewItem(item)
        }
        return sized(tabs, width: width, minWidth: nil)
    }

    /// Controls side by side, `controlSpacing` apart.
    static func row(_ views: [NSView], spacing: CGFloat = AppWindows.Layout.controlSpacing) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.spacing = spacing
        return stack
    }

    /// A form: labels in the first column, right-aligned to their controls, rows and columns the
    /// design system's distance apart. Labels sit on their controls' text (`AppWindows.alignOnBaselines`).
    static func formGrid(_ rows: [[NSView]]) -> NSGridView {
        let grid = NSGridView(views: rows)
        grid.rowSpacing = AppWindows.Layout.formRowSpacing
        grid.columnSpacing = AppWindows.Layout.formColumnSpacing
        grid.column(at: 0).xPlacement = .trailing
        return grid
    }

    // MARK: - Helpers

    /// `view`, exactly `width` or at least `minWidth` wide.
    @discardableResult
    static func sized<V: NSView>(_ view: V, width: CGFloat?, minWidth: CGFloat?) -> V {
        if let width { view.widthAnchor.constraint(equalToConstant: width).isActive = true }
        if let minWidth { view.widthAnchor.constraint(greaterThanOrEqualToConstant: minWidth).isActive = true }
        return view
    }

    private static func wire(_ control: NSControl, _ target: AnyObject?, _ action: Selector?) {
        control.target = target
        control.action = action
    }

    private static func symbolImage(_ symbol: String, _ description: String) -> NSImage {
        NSImage(systemSymbolName: symbol, accessibilityDescription: description) ?? NSImage()
    }
}

/// A control made of several views (a field and its arrows, a field and its `>>`): Tab visits its
/// parts in order, and form rows line their labels up with its text.
protocol CompositeControl: NSView {
    /// The views Tab visits, in order.
    var keyViews: [NSView] { get }
}

extension AppWindows {
    /// Every view in `views`, a composite control as its parts (for `setTabOrder`).
    static func keyViews(_ views: [NSView]) -> [NSView] {
        views.flatMap { ($0 as? CompositeControl)?.keyViews ?? [$0] }
    }
}
