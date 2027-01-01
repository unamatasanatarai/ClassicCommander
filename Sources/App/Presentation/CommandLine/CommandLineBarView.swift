import AppKit

/// Single-line command input bar integrated at the bottom of `CommanderView` (above `FunctionKeyBar`).
public final class CommandLineBarView: NSView, NSTextFieldDelegate {
    public static let height: CGFloat = 30

    public var theme: Theme = .standard {
        didSet { applyTheme() }
    }

    public var directoryPath: String = "/" {
        didSet {
            pathLabel.stringValue = directoryPath
            needsLayout = true
        }
    }

    public var isRunning: Bool = false {
        didSet {
            stopButton.isHidden = !isRunning
            needsLayout = true
        }
    }

    public var commandText: String {
        get { inputField.stringValue }
        set { inputField.stringValue = newValue }
    }

    public var isHistoryPopoverShown: Bool = false
    public var isAutocompleteShown: Bool = false
    public var isBrowsingHistory: Bool = false
    /// Options → Shortcuts: the keys of command line actions are looked up here while typing.
    public var keyBindings: KeyBindings = .standard {
        didSet { needsLayout = true }   // the placeholder names the history key
    }

    /// A command line shortcut was pressed in the input.
    public var onAction: ((CommandAction) -> Void)?
    public var onStop: (() -> Void)?
    public var onTextEdited: (() -> Void)?

    private let pathLabel = NSTextField(labelWithString: "/")
    private let promptLabel = NSTextField(labelWithString: "›")
    public let inputField = CommandLineTextField()
    private let stopButton = NSButton(title: "Stop", target: nil, action: nil)

    public override var isFlipped: Bool { true }

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupViews()
        applyTheme()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func setupViews() {
        pathLabel.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        pathLabel.lineBreakMode = .byTruncatingHead
        pathLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        promptLabel.font = NSFont.systemFont(ofSize: 14, weight: .semibold)
        promptLabel.alignment = .center

        inputField.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        inputField.isBordered = true
        inputField.bezelStyle = .squareBezel
        inputField.focusRingType = .exterior
        inputField.usesSingleLineMode = true
        inputField.lineBreakMode = .byClipping
        inputField.delegate = self
        inputField.onSpecialKey = { [weak self] event in
            self?.handleKey(event) ?? false
        }

        stopButton.bezelStyle = .rounded
        stopButton.target = self
        stopButton.action = #selector(stopButtonClicked)
        stopButton.isHidden = true

        addSubview(pathLabel)
        addSubview(promptLabel)
        addSubview(inputField)
        addSubview(stopButton)
    }

    private func applyTheme() {
        let palette = Palette(theme)
        pathLabel.textColor = palette.chromeText
        promptLabel.textColor = palette.chromeText
        needsDisplay = true
    }

    /// Height of the etched separator along the top (it parts the bar from the panels' status lines).
    public static let separatorHeight: CGFloat = 2

    public override func draw(_ dirtyRect: NSRect) {
        let palette = Palette(theme)
        palette.chrome.setFill()
        bounds.fill()
        // Total Commander's etched line: a groove in the border colour with a light edge under it.
        palette.lines.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
        palette.chromeLight.setFill()
        NSRect(x: 0, y: 1, width: bounds.width, height: 1).fill()
    }

    public override func layout() {
        super.layout()
        let pad: CGFloat = 6
        let top = Self.separatorHeight
        let stopW: CGFloat = stopButton.isHidden ? 0 : 60
        let stopGap: CGFloat = stopButton.isHidden ? 0 : 4
        let promptW: CGFloat = 14

        let maxPathW = min(260, floor(bounds.width * 0.3))
        let measuredPath = ceil(pathLabel.attributedStringValue.size().width) + 4
        let pathW = min(maxPathW, max(40, measuredPath))

        let rightControlsW = stopW + stopGap + pad
        let fieldY = top + 3
        let fieldH = SquareControls.boxHeight   // as tall as every other field
        let pathH = Self.lineHeight(pathLabel), promptH = Self.lineHeight(promptLabel)
        pathLabel.frame = NSRect(x: pad, y: 0, width: pathW, height: pathH)
        promptLabel.frame = NSRect(x: pathLabel.frame.maxX + 2, y: 0, width: promptW, height: promptH)
        let inputX = promptLabel.frame.maxX + 2
        let inputW = max(80, bounds.width - inputX - rightControlsW)
        inputField.frame = NSRect(x: inputX, y: fieldY, width: inputW, height: fieldH)
        // The path, the prompt and the typed text share one baseline.
        let baseline = Self.baseline(of: inputField)
        for label in [pathLabel, promptLabel] {
            label.frame.origin.y = (label.frame.origin.y + baseline - Self.baseline(of: label)).rounded()
        }
        inputField.placeholderAttributedString = placeholder(width: inputW)
        if !stopButton.isHidden {
            stopButton.frame = stopButton.frame(forAlignmentRect: NSRect(x: inputField.frame.maxX + stopGap, y: inputField.frame.minY,
                                                                         width: stopW, height: inputField.frame.height))
            // Its box (placed by its title's baseline) level with the field's.
            let box = convert(SquareControls.bezelRect(stopButton.bounds, in: stopButton), from: stopButton)
            stopButton.frame.origin.y += inputField.frame.minY - box.minY
        }
    }

    /// "Command or path · ⌃J to focus", and at the field's right edge the keys that open the history
    /// ("⌥F8 / ⌃↓ history"). Each key part is left out when nothing is bound to it.
    /// A placeholder shows only while the line is empty; with no key bound there is no hint.
    func placeholder(width: CGFloat) -> NSAttributedString {
        func keys(_ action: CommandAction) -> String { keyBindings.keys(for: action).map(\.displayName).joined(separator: " / ") }
        var text = L10n.tr("Command or path")
        let focus = keys(.focusCommandLine), history = keys(.showCommandHistory)
        if !focus.isEmpty { text += " · " + focus + " " + L10n.tr("to focus") }
        if !history.isEmpty { text += "\t" + history + " " + L10n.tr("history") }
        let style = NSMutableParagraphStyle()
        let padding = (inputField.cell?.drawingRect(forBounds: NSRect(x: 0, y: 0, width: width, height: 30)).minX ?? 2) * 2
        style.tabStops = [NSTextTab(textAlignment: .right, location: max(0, width - padding - 10))]
        return NSAttributedString(string: text, attributes: [
            .font: inputField.font ?? NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
            .foregroundColor: NSColor.placeholderTextColor, .paragraphStyle: style,
        ])
    }

    /// A label's height: one line of its font.
    static func lineHeight(_ field: NSTextField) -> CGFloat {
        ceil(field.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: 1e4, height: 1e4)).height ?? 18)
    }

    /// Where a single-line field's text sits, in its superview (flipped): its first line's baseline.
    static func baseline(of field: NSTextField) -> CGFloat {
        let font = field.font ?? .systemFont(ofSize: NSFont.systemFontSize)
        let text = field.cell?.drawingRect(forBounds: field.bounds) ?? field.bounds
        let lineHeight = ceil(font.ascender - font.descender + font.leading)
        let top = field.isFlipped ? text.minY : field.bounds.height - text.maxY
        return field.frame.minY + top + (lineHeight - (font.ascender - font.descender)) / 2 + font.ascender
    }

    public func focusInput() {
        window?.makeFirstResponder(inputField)
        if let editor = inputField.currentEditor() {
            let len = (inputField.stringValue as NSString).length
            editor.selectedRange = NSRange(location: len, length: 0)
        }
    }

    public var cursorUTF16Offset: Int {
        if let editor = inputField.currentEditor() {
            return editor.selectedRange.location
        }
        return (inputField.stringValue as NSString).length
    }

    public func setText(_ text: String, cursorUTF16Offset: Int? = nil) {
        inputField.stringValue = text
        let targetOffset = cursorUTF16Offset ?? (text as NSString).length
        if let editor = inputField.currentEditor() {
            let clamped = max(0, min(targetOffset, (text as NSString).length))
            editor.selectedRange = NSRange(location: clamped, length: 0)
        }
    }

    /// Inserts `text` at the current caret (or appends if not editing) without executing.
    public func insertAtCursor(_ text: String) {
        if let editor = inputField.currentEditor() {
            let range = editor.selectedRange
            let current = inputField.stringValue as NSString
            let insertion = Self.separated(text, after: current.substring(to: range.location))
            inputField.stringValue = current.replacingCharacters(in: range, with: insertion)
            let newPos = range.location + (insertion as NSString).length
            editor.selectedRange = NSRange(location: newPos, length: 0)
        } else {
            let current = inputField.stringValue
            inputField.stringValue = current + Self.separated(text, after: current)
        }
        onTextEdited?()
    }

    /// `text` with a space in front when it would otherwise run into the word before it.
    private static func separated(_ text: String, after prefix: String) -> String {
        let needsLeadingSpace = !prefix.isEmpty && !prefix.hasSuffix(" ") && !prefix.hasSuffix("\t")
        return (needsLeadingSpace ? " " : "") + text
    }

    public var anchorViewForPopovers: NSView { inputField }


    @objc private func stopButtonClicked() {
        onStop?()
    }

    // MARK: - NSTextFieldDelegate & Key Handling

    public func controlTextDidChange(_ obj: Notification) {
        onTextEdited?()
    }

    /// Keys the input didn't take as shortcuts. Return, and Esc, would end editing and drop the focus,
    /// so they do nothing while unbound; the rest (↑ ↓ ⇥ …) keep their usual text field meaning.
    public func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        [#selector(NSResponder.insertNewline(_:)), #selector(NSResponder.cancelOperation(_:))].contains(commandSelector)
    }

    /// Runs the command line action bound (Options → Shortcuts) to the key; false when none is.
    @discardableResult
    public func handleKey(_ event: NSEvent) -> Bool {
        handle(KeyCombo(event))
    }

    @discardableResult
    public func handle(_ combo: KeyCombo) -> Bool {
        guard let action = keyBindings.action(for: combo, in: .commandLine) else { return false }
        onAction?(action)
        return true
    }
}

/// `NSTextField` whose field editor offers every key to `CommandLineBarView` first, so the
/// command line's shortcuts (all of them set in Options → Shortcuts) win over text editing.
public final class CommandLineTextField: NSTextField {
    var onSpecialKey: ((NSEvent) -> Bool)?

    public override class var cellClass: AnyClass? {
        get { CommandLineTextFieldCell.self }
        set { _ = newValue }
    }

    /// ⌃ and ⌘ keys arrive here before the menus and the field editor see them.
    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let editor = currentEditor(), window?.firstResponder === editor, onSpecialKey?(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
}

/// Gives the command line its own field editor (the window's shared one can't be subclassed).
final class CommandLineTextFieldCell: SquareTextFieldCell {
    private lazy var editor: CommandLineFieldEditor = {
        let editor = CommandLineFieldEditor()
        editor.isFieldEditor = true
        return editor
    }()

    /// How far the text moves down so its capitals' middle is on the field's middle (AppKit puts it near the top).
    func centringShift(in rect: NSRect) -> CGFloat {
        let font = self.font ?? .systemFont(ofSize: 12)
        let top = (rect.midY - font.ascender + font.capHeight / 2).rounded()
        return max(0, top - super.drawingRect(forBounds: rect).minY)
    }

    /// Typing: the field editor goes in this rectangle.
    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        var r = super.drawingRect(forBounds: rect)
        let shift = centringShift(in: rect)
        r.origin.y += shift
        r.size.height -= shift
        return r
    }

    /// Showing (not typing): AppKit draws the text without asking `drawingRect`, so it moves here.
    override func drawInterior(withFrame frame: NSRect, in controlView: NSView) {
        var r = frame
        let shift = centringShift(in: frame)
        if controlView.isFlipped { r.origin.y += shift }   // the top comes down; the bottom stays inside the border
        r.size.height -= shift
        super.drawInterior(withFrame: r, in: controlView)
    }

    override func fieldEditor(for controlView: NSView) -> NSTextView? {
        editor.field = controlView as? CommandLineTextField
        return editor
    }
}

/// Plain keys (↩ ⇥ ↑ ↓ Esc) only ever reach the field editor's keyDown: ask the shortcuts first.
final class CommandLineFieldEditor: NSTextView {
    weak var field: CommandLineTextField?

    override func keyDown(with event: NSEvent) {
        if field?.onSpecialKey?(event) == true { return }
        super.keyDown(with: event)
    }
}
