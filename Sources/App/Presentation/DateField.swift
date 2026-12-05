import AppKit

/// A date field that types like a text field: no part is highlighted. The caret stays in the
/// day, month and year parts: digits fill the part under it and move on when it is full; ↑/↓ step
/// it. Tab and Shift-Tab move between fields, as in any text field. A whole date pasted replaces it. The order,
/// padding and separator are those of Options → Formats. The calendar icon inside on the right
/// opens a calendar under the field (`DateFieldCalendar`).
final class DateField: NSView, NSTextFieldDelegate {
    let textField = NSTextField(string: "")
    let calendarButton: NSButton
    /// The parts and separator, from Options → Formats.
    let formats: DisplayFormats
    weak var target: AnyObject?
    var action: Selector?
    /// The icon was clicked (`DateFieldCalendar.attach` opens the calendar).
    var onOpenCalendar: ((DateField) -> Void)?
    /// The part the caret reached by itself (entering, or a full part); the first digit typed there replaces it.
    private(set) var fresh: (segment: Int, caret: Int)?
    private var lastDate = Date()
    private var responderObservation: NSKeyValueObservation?

    static let iconSize: CGFloat = 16
    /// Space between the box and the text or the icon.
    static let inset: CGFloat = 4

    init(formats: DisplayFormats = EntryFormatter.shared.formats) {
        self.formats = formats
        let image = NSImage(systemSymbolName: "calendar", accessibilityDescription: "Open the calendar") ?? NSImage()
        calendarButton = NSButton(image: image, target: nil, action: nil)
        super.init(frame: NSRect(x: 0, y: 0, width: 120, height: SquareControls.boxHeight))
        textField.isBordered = false
        textField.isBezeled = false
        textField.drawsBackground = false
        textField.focusRingType = .none
        textField.lineBreakMode = .byClipping
        textField.cell?.isScrollable = true
        textField.formatter = DateEntryFormatter(field: self)
        textField.delegate = self
        calendarButton.isBordered = false
        calendarButton.imagePosition = .imageOnly
        calendarButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        calendarButton.contentTintColor = .tertiaryLabelColor
        calendarButton.refusesFirstResponder = true
        calendarButton.toolTip = "Open the calendar"
        calendarButton.target = self
        calendarButton.action = #selector(openCalendar)
        for view in [textField, calendarButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            textField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.inset),   // where a text field's text starts
            textField.centerYAnchor.constraint(equalTo: centerYAnchor),
            calendarButton.leadingAnchor.constraint(equalTo: textField.trailingAnchor, constant: 2),
            calendarButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.inset),
            calendarButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            calendarButton.widthAnchor.constraint(equalToConstant: Self.iconSize),
            calendarButton.heightAnchor.constraint(equalToConstant: Self.iconSize),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        dateValue = Date()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: Value

    /// The date shown; while the text is not a whole date yet, the last whole one.
    var dateValue: Date {
        get { entry.date() ?? lastDate }
        set {
            lastDate = newValue
            textField.stringValue = DateEntry(date: newValue, parts: formats.dateParts, separator: separator).text
        }
    }

    var separator: String { formats.dateSeparator ?? DisplayFormats.defaultDateSeparator }

    /// The text as typed so far (the field editor's while typing).
    var entry: DateEntry {
        DateEntry(text: textField.currentEditor()?.string ?? textField.stringValue, parts: formats.dateParts, separator: separator)
    }

    var isEnabled: Bool {
        get { textField.isEnabled }
        set {
            textField.isEnabled = newValue
            calendarButton.isEnabled = newValue
            needsDisplay = true
        }
    }

    func sendAction() {
        if let action = action { NSApp.sendAction(action, to: target, from: self) }
    }

    @objc func openCalendar() {
        guard isEnabled else { return }
        onOpenCalendar?(self)
    }

    // MARK: Size and drawing

    /// The widest date in the format (28.12.2088), the text field's padding, and the icon.
    override var intrinsicContentSize: NSSize {
        let sample = Calendar.current.date(from: DateComponents(year: 2088, month: 12, day: 28)) ?? Date()
        let text = DateEntry(date: sample, parts: formats.dateParts, separator: separator).text
        let width = (text as NSString).size(withAttributes: [.font: textField.font ?? .systemFont(ofSize: NSFont.systemFontSize)]).width
        // The text, the cell's 2-point margins, the gaps around the icon and the icon.
        let chrome: CGFloat = 4 + Self.inset + 2 + Self.iconSize + Self.inset + 4
        return NSSize(width: ceil(width) + chrome, height: SquareControls.boxHeight)
    }

    /// The text's baseline, so a form lines its label up with the date as with any text field.
    /// (The text is centred in a box as tall as a text field's: a text field's baseline.)
    override var firstBaselineOffsetFromTop: CGFloat { SquareControls.fieldBaseline(for: textField.font) }

    override var lastBaselineOffsetFromBottom: CGFloat { SquareControls.boxHeight - firstBaselineOffsetFromTop }

    /// Typing in the field (its field editor has the focus, in the key window).
    var isFocused: Bool {
        guard let window = window, window.isKeyWindow else { return false }
        return ((window.firstResponder as? NSText)?.delegate as? NSTextField) === textField
    }

    override func draw(_ dirtyRect: NSRect) {
        SquareControls.drawBox(bounds, fill: .textBackgroundColor, border: SquareControls.border(focused: isFocused && isEnabled))
    }

    /// A click on the box (outside the text) types in the field, as in a text field.
    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        window?.makeFirstResponder(textField)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        responderObservation = window?.observe(\.firstResponder, options: [.new]) { [weak self] _, _ in
            self?.focusChanged()
        }
    }

    /// Focus came (or went): redraw the border; coming in, the caret goes to the first part, fresh,
    /// instead of AppKit selecting all the text.
    func focusChanged() {
        needsDisplay = true
        // AppKit selects all the text once the field editor is in: put the caret in after that.
        RunLoop.main.perform(inModes: [.common, .modalPanel]) { [weak self] in self?.placeCaretOnEntry() }
    }

    /// All the text selected (as AppKit leaves it on entry): the caret at the start, the first part fresh.
    func placeCaretOnEntry() {
        guard let editor = textField.currentEditor(), editor.selectedRange.length > 0,
              editor.selectedRange.length == (editor.string as NSString).length else { return }
        editor.selectedRange = NSRange(location: 0, length: 0)
        fresh = (0, 0)
    }

    // MARK: Editing

    /// An edit proposed by the field editor, as `DateEntry` makes it: the new text and caret.
    func edit(original: String, selected: NSRange, proposed: String, proposedSelection: NSRange) -> (text: String, caret: Int) {
        var entry = DateEntry(text: original, parts: formats.dateParts, separator: separator)
        let originalLength = (original as NSString).length, proposedLength = (proposed as NSString).length
        // Typing over all of it (selected on entry): into the first part, afresh, the rest kept.
        if selected.location == 0, selected.length == originalLength, originalLength > 0, proposedSelection.location > 0 {
            let typed = (proposed as NSString).substring(to: proposedSelection.location)
            let result = entry.replace(NSRange(location: 0, length: 0), with: typed, fresh: 0)
            fresh = result.fresh.map { ($0, result.caret) }
            return (entry.text, result.caret)
        }
        let start = min(selected.location, proposedSelection.location)
        let typedLength = max(0, proposedSelection.location - start)
        let replaced = NSRange(location: start, length: max(0, originalLength - (proposedLength - typedLength)))
        let typed = typedLength > 0 ? (proposed as NSString).substring(with: NSRange(location: start, length: typedLength)) : ""
        let wasFresh = fresh.flatMap { $0.caret == selected.location && selected.length == 0 ? $0.segment : nil }
        let result = entry.replace(NSRange(location: replaced.location, length: min(replaced.length, originalLength - replaced.location)),
                                   with: typed, fresh: wasFresh)
        fresh = result.fresh.map { ($0, result.caret) }
        return (entry.text, result.caret)
    }

    /// ↑/↓ step the part under the caret. Tab and Shift-Tab are AppKit's: they move between fields.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        var entry = self.entry
        let here = entry.position(of: textView.selectedRange.location).segment
        switch commandSelector {
        case #selector(NSResponder.moveUp(_:)), #selector(NSResponder.moveDown(_:)):
            entry.step(here, by: commandSelector == #selector(NSResponder.moveUp(_:)) ? 1 : -1)
            textView.string = entry.text
            moveCaret(to: here, in: textView, entry: entry)
            return true
        default:
            return false
        }
    }

    private func moveCaret(to segment: Int, in textView: NSTextView, entry: DateEntry) {
        let caret = entry.start(of: segment)
        textView.selectedRange = NSRange(location: caret, length: 0)
        fresh = (segment, caret)
    }

    /// Leaving the field: a whole date is kept (written out in the format) and, when it is another
    /// day, the target told; anything else goes back to the last whole date.
    func controlTextDidEndEditing(_ obj: Notification) {
        guard !ending else { return }   // writing the date out ends the editing again
        ending = true
        defer { ending = false }
        fresh = nil
        let typed = entry.date(), before = lastDate
        dateValue = typed ?? before
        needsDisplay = true
        if let day = typed, !Calendar.current.isDate(day, inSameDayAs: before) { sendAction() }   // only a new day is news
    }

    private var ending = false
}

/// Lets `DateField` rewrite every edit: digits into the parts, separators kept, the caret placed.
final class DateEntryFormatter: Formatter {
    private weak var field: DateField?

    init(field: DateField) {
        self.field = field
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func string(for obj: Any?) -> String? { obj as? String }

    override func getObjectValue(_ obj: AutoreleasingUnsafeMutablePointer<AnyObject?>?, for string: String,
                                 errorDescription error: AutoreleasingUnsafeMutablePointer<NSString?>?) -> Bool {
        obj?.pointee = string as NSString
        return true
    }

    override func isPartialStringValid(_ partialStringPtr: AutoreleasingUnsafeMutablePointer<NSString>,
                                       proposedSelectedRange proposedSelRangePtr: NSRangePointer?,
                                       originalString origString: String, originalSelectedRange origSelRange: NSRange,
                                       errorDescription error: AutoreleasingUnsafeMutablePointer<NSString?>?) -> Bool {
        guard let field = field else { return true }
        let proposed = partialStringPtr.pointee as String
        let selection = proposedSelRangePtr?.pointee ?? NSRange(location: (proposed as NSString).length, length: 0)
        let result = field.edit(original: origString, selected: origSelRange, proposed: proposed, proposedSelection: selection)
        if result.text == proposed && selection == NSRange(location: result.caret, length: 0) { return true }
        partialStringPtr.pointee = result.text as NSString
        proposedSelRangePtr?.pointee = NSRange(location: result.caret, length: 0)
        return false
    }
}
