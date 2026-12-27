import AppKit

/// Building blocks shared by the Options pages kept in their own types (Formats, FTP, Confirmations):
/// the same bold page title, section headers and spacing as the pages built in `OptionsWindowController`.
enum OptionsPageLayout {
    /// A page: bold title, then sections (each a header and its controls) with space between them.
    static func page(_ title: String, sections: [[NSView]], in host: NSView) {
        let heading = UI.label(title)
        heading.font = .boldSystemFont(ofSize: 15)
        let groups = sections.map { views -> NSStackView in
            let group = NSStackView(views: views)
            group.orientation = .vertical
            group.alignment = .leading
            group.spacing = 6
            return group
        }
        let stack = NSStackView(views: [heading] + groups)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 18
        stack.setCustomSpacing(AppWindows.Layout.sectionSpacing, after: heading)
        stack.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: host.topAnchor),
            stack.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: host.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
    }

    /// A form grid (`UI.formGrid`) only as wide as its controls.
    static func grid(_ rows: [[NSView]]) -> NSGridView {
        let grid = UI.formGrid(rows)
        grid.setContentHuggingPriority(.required, for: .horizontal)
        return grid
    }

    /// A whole-number field limited to `range`, `width` points wide.
    static func numberField(_ range: ClosedRange<Int>, width: CGFloat = 48) -> NSTextField {
        let field = UI.textField(width: width)
        let formatter = NumberFormatter()
        formatter.minimum = NSNumber(value: range.lowerBound)
        formatter.maximum = NSNumber(value: range.upperBound)
        formatter.allowsFloats = false
        formatter.usesGroupingSeparator = false
        field.formatter = formatter
        field.alignment = .right
        return field
    }

    /// Controls side by side, lined up on their text.
    static func row(_ views: [NSView]) -> NSStackView {
        let stack = UI.row(views)
        stack.alignment = .firstBaseline
        return stack
    }
}

// MARK: - Formats

/// Options → Formats: which date part goes in each of the three places, the clock, and the
/// separators of the Date and Size columns, with a live sample.
final class FormatsOptionsPage: NSView {
    var formats: DisplayFormats { didSet { sync() } }
    var onChange: ((DisplayFormats) -> Void)?

    /// The three places of the date, left to right; each offers every part (YYYY, YY, MM, M, DD, D).
    let partPopups = (0..<3).map { _ in UI.select(DatePart.allCases.map(\.label)) }
    let clockCheckbox = UI.checkbox("Use the 12-hour clock (AM/PM)")
    let dateSeparators: SeparatorChoice
    let timeSeparators: SeparatorChoice
    let thousands: SeparatorChoice
    let decimals: SeparatorChoice
    /// "31.12.25 19:48 · 1.234.567 · 88,4 k", in the formats chosen.
    let sample = UI.label("")

    init(formats: DisplayFormats, locale: Locale = .current) {
        self.formats = formats
        let numbers = NumberFormatter()
        numbers.locale = locale
        dateSeparators = SeparatorChoice(DisplayFormats.dateSeparators, standard: DisplayFormats.defaultDateSeparator)
        timeSeparators = SeparatorChoice(DisplayFormats.timeSeparators, standard: DisplayFormats.defaultTimeSeparator)
        thousands = SeparatorChoice(DisplayFormats.thousandsSeparators, standard: numbers.groupingSeparator ?? ",")
        decimals = SeparatorChoice(DisplayFormats.decimalSeparators,
                                   standard: DisplayFormats.defaultDecimalSeparator(thousands: numbers.groupingSeparator))
        super.init(frame: .zero)
        let controls: [NSControl] = partPopups + [clockCheckbox, dateSeparators.popup, timeSeparators.popup, thousands.popup, decimals.popup]
        for control in controls {
            control.target = self
            control.action = #selector(changed(_:))
        }
        sample.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let places = NSStackView(views: partPopups)
        places.spacing = AppWindows.Layout.controlSpacing
        let dates = OptionsPageLayout.grid([
            [UI.label("Date format:"), places],
            [UI.label("Date separator:"), dateSeparators.popup],
            [UI.label("Time separator:"), timeSeparators.popup],
        ])
        // Fixed widths, from the longest item: the places side by side, the separators lined up under the first.
        for row in [1, 2] { dates.cell(atColumnIndex: 1, rowIndex: row).xPlacement = .leading }
        dates.setContentHuggingPriority(.defaultLow, for: .horizontal)   // hugging hard would squeeze the three places
        places.setClippingResistancePriority(.required, for: .horizontal)
        let separatorMenus = [dateSeparators.popup, timeSeparators.popup]
        let width = (partPopups + separatorMenus).map { ceil($0.intrinsicContentSize.width) }.max() ?? 100
        for popup in partPopups + separatorMenus { popup.widthAnchor.constraint(equalToConstant: width).isActive = true }
        let numberGrid = OptionsPageLayout.grid([
            [UI.label("Thousands:"), thousands.popup],
            [UI.label("Decimal:"), decimals.popup],
        ])
        OptionsPageLayout.page("Formats", sections: [
            [UI.heading("Date and Time"), dates, clockCheckbox],
            [UI.heading("Numbers"), numberGrid],
            [UI.heading("Sample"), sample],
        ], in: self)
        sync()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func sync() {
        for (popup, part) in zip(partPopups, formats.dateParts) {
            popup.selectItem(at: DatePart.allCases.firstIndex(of: part) ?? 0)
        }
        clockCheckbox.state = formats.twelveHourClock ? .on : .off
        dateSeparators.select(formats.dateSeparator)
        timeSeparators.select(formats.timeSeparator)
        thousands.select(formats.thousandsSeparator)
        decimals.select(formats.decimalSeparator)
        let f = EntryFormatter(locale: .current, formats: formats)
        let date = FileEntry(name: "", url: URL(fileURLWithPath: "/"), kind: .file, modified: Self.sampleDate)
        sample.stringValue = "\(f.date(date)) · \(f.grouped(1_234_567)) · \(f.compact(90_522))"
    }

    /// 3 February 2025, 19:48 in this Mac's time zone: a one-digit day and month, so M and D show.
    static let sampleDate: Date = {
        let parts = DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: .current,
                                   year: 2025, month: 2, day: 3, hour: 19, minute: 48)
        return parts.date ?? Date()
    }()

    /// A place's part changed: the place that had a part of the same kind swaps with it.
    @objc func changed(_ sender: Any?) {
        var f = formats
        if let popup = sender as? NSPopUpButton, let place = partPopups.firstIndex(where: { $0 === popup }),
           DatePart.allCases.indices.contains(popup.indexOfSelectedItem) {
            f.setPart(DatePart.allCases[popup.indexOfSelectedItem], at: place)
        }
        f.twelveHourClock = clockCheckbox.state == .on
        f.dateSeparator = dateSeparators.value
        f.timeSeparator = timeSeparators.value
        f.thousandsSeparator = thousands.value
        f.decimalSeparator = decimals.value
        formats = f
        onChange?(f)
    }
}

/// A separator menu with only real characters; the default one is marked ". <default>", and
/// choosing it keeps the setting on the default (nil), which follows macOS where macOS decides.
final class SeparatorChoice {
    let popup: NSPopUpButton
    let choices: [String]
    let standardIndex: Int

    init(_ offered: [String], standard: String) {
        func same(_ a: String, _ b: String) -> Bool { a == b || (!a.isEmpty && !b.isEmpty && a.allSatisfy(\.isWhitespace) && b.allSatisfy(\.isWhitespace)) }
        var choices = offered
        let marked: Int
        if let i = choices.firstIndex(where: { same($0, standard) }) {
            marked = i
        } else {
            choices.insert(standard, at: 0)
            marked = 0
        }
        self.choices = choices
        standardIndex = marked
        popup = UI.select(choices.enumerated().map { i, c in
            DisplayFormats.separatorLabel(c) + (i == marked ? " <default>" : "")
        })
    }

    /// nil (the default) or the separator chosen.
    var value: String? {
        let i = popup.indexOfSelectedItem
        return i == standardIndex || !choices.indices.contains(i) ? nil : choices[i]
    }

    func select(_ value: String?) {
        popup.selectItem(at: value.flatMap { choices.firstIndex(of: $0) } ?? standardIndex)
    }
}

// MARK: - FTP

/// Options → FTP: retries, defaults for new connections, active-mode ports and address, resuming
/// stalled transfers and the log (Total Commander's FTP page, for what curl can do).
final class FTPOptionsPage: NSView {
    var options: FTPOptions { didSet { sync() } }
    var onChange: ((FTPOptions) -> Void)?

    let retries = NumberField(range: Double(FTPOptions.retryRange.lowerBound)...Double(FTPOptions.retryRange.upperBound), width: 48)
    let delay = NumberField(range: Double(FTPOptions.delayRange.lowerBound)...Double(FTPOptions.delayRange.upperBound), width: 48)
    let modePopup = UI.select(FTPTransferMode.allCases.map(\.label))
    let placePopup = UI.select(NewConnectionPlace.allCases.map(\.label))
    let passiveCheckbox = UI.checkbox("Use passive mode for new connections")
    let portsCheckbox = UI.checkbox("Use only ports in this range")
    let portStartField = OptionsPageLayout.numberField(FTPOptions.portRange, width: 64)
    let portEndField = OptionsPageLayout.numberField(FTPOptions.portRange, width: 64)
    let addressCheckbox = UI.checkbox("Tell the server this address (IP or host name)")
    let addressField = UI.textField()
    let resumeCheckbox = UI.checkbox("Resume a transfer automatically when no data arrives for")
    let stallField = OptionsPageLayout.numberField(FTPOptions.stallRange)
    let logCheckbox = UI.checkbox("Write a log file")
    let log = PickerField(tooltip: "Choose the log file", width: 300)
    /// "“Address” needs …" when the external address can't be used.
    let status = UI.wrappingLabel("")

    init(options: FTPOptions) {
        self.options = options
        super.init(frame: .zero)
        for number in [retries, delay] {
            number.target = self
            number.action = #selector(changed(_:))
        }
        let controls: [NSControl] = [modePopup, placePopup, passiveCheckbox, portsCheckbox, portStartField, portEndField,
                                     addressCheckbox, addressField, resumeCheckbox, stallField, logCheckbox, log.field]
        for control in controls {
            control.target = self
            control.action = #selector(changed(_:))
        }
        addressField.placeholderString = "e.g. 203.0.113.7"
        addressField.widthAnchor.constraint(equalToConstant: 220).isActive = true
        log.button.target = self
        log.button.action = #selector(chooseLog)
        status.textColor = AppWindows.errorText
        status.isHidden = true
        let row = OptionsPageLayout.row
        OptionsPageLayout.page("FTP", sections: [
            [UI.heading("Retries"),
             row([retries, UI.label("Retries when the server is busy or the connection drops")]),
             row([delay, UI.label("Delay between retries (seconds)")])],
            [UI.heading("Connections"),
             OptionsPageLayout.grid([[UI.label("Default transfer mode:"), modePopup],
                                     [UI.label("Open new connections:"), placePopup]]),
             passiveCheckbox,
             UI.note("The transfer and passive mode apply to new connections; each saved connection keeps its own.")],
            [UI.heading("Active (PORT) Mode"),
             row([portsCheckbox, portStartField, UI.label("–"), portEndField]),
             row([addressCheckbox, addressField]), status],
            [UI.heading("Interrupted Transfers"),
             row([resumeCheckbox, stallField, UI.label("seconds")])],
            [UI.heading("Log"), row([logCheckbox, log]),
             UI.note("One line per FTP command: time, server, command, result. Passwords are never written.")],
        ], in: self)
        sync()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func sync() {
        retries.integerValue = options.retries
        delay.integerValue = options.retryDelay
        modePopup.selectItem(at: FTPTransferMode.allCases.firstIndex(of: options.defaultTransferMode) ?? 0)
        placePopup.selectItem(at: NewConnectionPlace.allCases.firstIndex(of: options.openConnectionsIn) ?? 0)
        let boxes = [(passiveCheckbox, options.passiveByDefault), (portsCheckbox, options.limitPorts),
                     (addressCheckbox, options.useExternalAddress), (resumeCheckbox, options.resumeStalled),
                     (logCheckbox, options.writeLog)]
        for (box, on) in boxes { box.state = on ? .on : .off }
        portStartField.integerValue = options.portRangeStart
        portEndField.integerValue = options.portRangeEnd
        addressField.stringValue = options.externalAddress
        stallField.integerValue = options.stallSeconds
        log.stringValue = options.logPath
        syncEnabled()
    }

    /// Fields that don't apply right now are disabled, not hidden; a bad address is said at once.
    private func syncEnabled() {
        for field in [portStartField, portEndField] { field.isEnabled = options.limitPorts }
        addressField.isEnabled = options.useExternalAddress
        stallField.isEnabled = options.resumeStalled
        log.isEnabled = options.writeLog
        let badAddress = options.useExternalAddress && FTPOptions.validAddress(options.externalAddress) == nil
        status.stringValue = badAddress ? "“Address” needs an IP address or host name (letters, digits, dots and dashes)." : ""
        status.isHidden = !badAddress
    }

    /// Any control changed (a number's arrows included): every control is read as it is.
    @objc func changed(_ sender: Any?) {
        var o = options
        o.retries = retries.integerValue
        o.retryDelay = delay.integerValue
        o.defaultTransferMode = FTPTransferMode.allCases[max(0, modePopup.indexOfSelectedItem)]
        o.openConnectionsIn = NewConnectionPlace.allCases[max(0, placePopup.indexOfSelectedItem)]
        o.passiveByDefault = passiveCheckbox.state == .on
        o.limitPorts = portsCheckbox.state == .on
        o.portRangeStart = portStartField.integerValue
        o.portRangeEnd = portEndField.integerValue
        o.useExternalAddress = addressCheckbox.state == .on
        o.externalAddress = addressField.stringValue.trimmingCharacters(in: .whitespaces)
        o.resumeStalled = resumeCheckbox.state == .on
        o.stallSeconds = stallField.integerValue
        o.writeLog = logCheckbox.state == .on
        let path = log.stringValue.trimmingCharacters(in: .whitespaces)
        o.logPath = path.isEmpty ? FTPOptions.standard.logPath : path
        options = o
        onChange?(o)
    }

    /// `>>`: a save panel for the log file; the chosen path replaces the field's text.
    @objc func chooseLog() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = options.logURL.lastPathComponent
        panel.directoryURL = options.logURL.deletingLastPathComponent()
        Modal.choose(panel, for: window) { [weak self] urls in
            guard let self = self, let url = urls.first else { return }
            self.log.stringValue = url.path
            self.changed(nil)
        }
    }
}

// MARK: - Confirmations

/// Options → Confirmations: which questions come before deleting, overwriting and drag and drop.
final class ConfirmationsOptionsPage: NSView {
    var options: ConfirmationOptions { didSet { sync() } }
    var onChange: ((ConfirmationOptions) -> Void)?

    /// Each checkbox with the option it turns on or off.
    let boxes: [(NSButton, WritableKeyPath<ConfirmationOptions, Bool>)] = [
        (UI.checkbox("Moving files to the Trash"), \.moveToTrash),
        (UI.checkbox("Deleting permanently (and on servers)"), \.deletePermanently),
        (UI.checkbox("Deleting folders that are not empty"), \.deleteNonEmptyFolders),
        (UI.checkbox("Overwriting files"), \.overwriteFiles),
        (UI.checkbox("Overwriting or deleting read-only files"), \.readOnlyFiles),
        (UI.checkbox("Overwriting or deleting hidden files"), \.hiddenFiles),
        (UI.checkbox("Drag and drop (copying files with the mouse)"), \.dragAndDrop),
        (UI.checkbox("Quitting with ⌘Q (press it twice)"), \.quitWithCommandQ),
    ]

    init(options: ConfirmationOptions) {
        self.options = options
        super.init(frame: .zero)
        for (box, _) in boxes {
            box.target = self
            box.action = #selector(changed)
        }
        OptionsPageLayout.page("Confirmations", sections: [
            [UI.heading("Confirm Before")] + boxes.map(\.0),
            [UI.note("""
                With “Moving files to the Trash” or “Deleting permanently” off, a delete still asks when the items include \
                one of the kinds still checked below it (a folder that is not empty, a read-only or a hidden file), and the \
                question names them. With “Overwriting files” off, an existing file is replaced without asking, unless it \
                is read-only or hidden and those stay checked. Drag and drop off: files dropped on a panel are copied there \
                at once, without the Copy dialog. Quitting off: one ⌘Q quits.
                """)],
        ], in: self)
        sync()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func sync() {
        for (box, key) in boxes { box.state = options[keyPath: key] ? .on : .off }
    }

    @objc func changed() {
        var o = options
        for (box, key) in boxes { o[keyPath: key] = box.state == .on }
        options = o
        onChange?(o)
    }
}
