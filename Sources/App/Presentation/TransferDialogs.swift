import AppKit
import UniformTypeIdentifiers

/// The Copy / Move dialog (5 / 6, and drops): target, "only files of type" with what that adds up
/// to, Verify, and OK (Return) to start now, Queue (⌃2) to line it up, or Cancel (Esc).
final class TransferDialogController: NSWindowController, NSComboBoxDelegate {
    static let ok = NSApplication.ModalResponse.OK
    static let queue = NSApplication.ModalResponse(rawValue: 1001)

    private let question: TransferQuestion
    private let defaults: UserDefaults
    private let sizeFormat: SizeFormat
    let targetField = NSComboBox()
    let maskField = NSComboBox()
    let statsLabel = NSTextField(labelWithString: "Counting…")
    let verifyBox = NSButton(checkboxWithTitle: "Verify (read each copy back and compare)", target: nil, action: nil)
    let okButton = NSButton(title: "OK", target: nil, action: nil)
    let queueButton = NSButton(title: "Queue (⌃2)", target: nil, action: nil)
    let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)
    private var counting: CancelFlag?
    /// The newest stats shown (tests wait for them).
    private(set) var stats: TransferStats?

    private enum Key {
        static let targets = "copy.targetHistory"
        static let masks = "copy.maskHistory"
        static let verify = "copy.verify"
    }

    init(question: TransferQuestion, sizeFormat: SizeFormat, defaults: UserDefaults = .standard) {
        self.question = question
        self.defaults = defaults
        self.sizeFormat = sizeFormat
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
        window.title = AppWindows.title(question.verb)
        AppWindows.style(window)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.contentView = build()
        AppWindows.fitToContent(window)
        AppWindows.setTabOrder([targetField, maskField, verifyBox, queueButton, cancelButton, okButton], in: window)
        recount()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func configureActionButtons() {
        okButton.target = self
        okButton.action = #selector(okPressed)
        okButton.keyEquivalent = "\r"
        queueButton.target = self
        queueButton.action = #selector(queuePressed)
        queueButton.keyEquivalent = "2"
        queueButton.keyEquivalentModifierMask = .control
        queueButton.toolTip = "Add to the queue: runs after the queued jobs before it"
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed)
        cancelButton.keyEquivalent = "\u{1b}"
        for b in [okButton, queueButton, cancelButton] {
            b.bezelStyle = .rounded
            b.widthAnchor.constraint(greaterThanOrEqualToConstant: AppWindows.Layout.buttonMinWidth).isActive = true
        }
    }

    private func configureInputFields() {
        targetField.stringValue = question.defaultTarget
        targetField.addItems(withObjectValues: defaults.stringArray(forKey: Key.targets) ?? [])
        maskField.placeholderString = "all files — or e.g. *.jpg;*.png"
        maskField.addItems(withObjectValues: defaults.stringArray(forKey: Key.masks) ?? [])
        maskField.delegate = self
        maskField.target = self
        maskField.action = #selector(maskChanged)
        verifyBox.state = defaults.bool(forKey: Key.verify) ? .on : .off
        statsLabel.textColor = .secondaryLabelColor
        statsLabel.alignment = .right
    }

    private func build() -> NSView {
        let message = NSTextField(labelWithString: question.message)
        configureInputFields()
        configureActionButtons()
        let typeRow = buildTypeRow()
        let buttons = buildButtonRow()
        let stack = buildStack(views: [message, targetField, typeRow, maskField, verifyBox, buttons])
        return buildRoot(stack: stack, width: 480, fullWidthViews: [targetField, typeRow, maskField, buttons])
    }

    private func buildTypeRow() -> NSStackView {
        let typeLabel = NSTextField(labelWithString: "Only files of type:")
        typeLabel.setContentHuggingPriority(.required, for: .horizontal)
        typeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        statsLabel.setContentHuggingPriority(.required, for: .horizontal)
        statsLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        let typeSpacer = NSView()
        typeSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [typeLabel, typeSpacer, statsLabel])
        row.spacing = AppWindows.Layout.controlSpacing
        return row
    }

    private func buildButtonRow() -> NSStackView {
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let buttons = NSStackView(views: [queueButton, spacer, cancelButton, okButton])
        buttons.spacing = AppWindows.Layout.controlSpacing
        return buttons
    }

    private func buildStack(views: [NSView]) -> NSStackView {
        let m = AppWindows.Layout.margin
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = AppWindows.Layout.controlSpacing
        stack.setCustomSpacing(AppWindows.Layout.sectionSpacing, after: targetField)
        stack.setCustomSpacing(AppWindows.Layout.margin, after: verifyBox)
        stack.edgeInsets = NSEdgeInsets(top: m, left: m, bottom: m, right: m)
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    private func buildRoot(stack: NSStackView, width: CGFloat, fullWidthViews: [NSView]) -> NSView {
        let m = AppWindows.Layout.margin
        let root = NSView()
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            root.widthAnchor.constraint(equalToConstant: width),
        ] + fullWidthViews.map { $0.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -m * 2) })
        return root
    }

    /// Shows the dialog until a button is pressed; nil for Cancel.
    func run() -> TransferAnswer? {
        guard let window = window else { return nil }
        AppWindows.place(window)
        let response = Modal.runWindow(window)
        window.orderOut(nil)
        counting?.cancel()
        guard response == Self.ok || response == Self.queue else { return nil }
        let answer = TransferAnswer(target: targetField.stringValue.trimmingCharacters(in: .whitespaces),
                                    mask: maskField.stringValue.trimmingCharacters(in: .whitespaces),
                                    verify: verifyBox.state == .on, queue: response == Self.queue)
        guard !answer.target.isEmpty else { return nil }
        remember(answer)
        return answer
    }

    /// Puts the target and mask at the top of their histories; Verify is remembered as set.
    private func remember(_ answer: TransferAnswer) {
        for (value, key) in [(answer.target, Key.targets), (answer.mask, Key.masks)] where !value.isEmpty {
            var history = defaults.stringArray(forKey: key) ?? []
            history.removeAll { $0 == value }
            history.insert(value, at: 0)
            defaults.set(Array(history.prefix(15)), forKey: key)
        }
        defaults.set(answer.verify, forKey: Key.verify)
    }

    @objc func okPressed() { NSApp.stopModal(withCode: Self.ok) }
    @objc func queuePressed() { NSApp.stopModal(withCode: Self.queue) }
    @objc func cancelPressed() { NSApp.stopModal(withCode: .cancel) }

    // MARK: What it adds up to

    @objc func maskChanged() { recount() }
    func controlTextDidChange(_ obj: Notification) { recount() }
    func comboBoxSelectionDidChange(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in self?.recount() }
    }

    /// Counts in the background (local folders are walked), newest request wins.
    func recount() {
        counting?.cancel()
        let flag = CancelFlag()
        counting = flag
        let text = maskField.stringValue.trimmingCharacters(in: .whitespaces)
        let mask = text.isEmpty ? nil : FileMask(text)
        let count = question.count
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let stats = count(mask, flag)
            DispatchQueue.main.async {
                guard !flag.isCancelled else { return }
                self?.show(stats)
            }
        }
    }

    func show(_ stats: TransferStats) {
        self.stats = stats
        let f = EntryFormatter.shared
        var text = "\(f.size(stats.bytes, as: sizeFormat)) · \(EntryFormatter.counted(stats.files, "file"))"
        if stats.folders > 0 { text += " · " + EntryFormatter.counted(stats.folders, "folder") }
        if !stats.complete { text += " (server folders not counted)" }
        statsLabel.stringValue = text
    }
}

/// "Target file exists": both files with path, size and date, and Replace, Replace all, Skip,
/// Skip all, Replace all older, Rename… or Cancel.
final class ConflictDialogController: NSWindowController {
    static let buttons: [(String, ConflictDecision?)] = [
        ("Replace", .replace), ("Replace All", .replaceAll), ("Skip", .skip), ("Skip All", .skipAll),
        ("Replace All Older", .replaceAllOlder), ("Rename…", nil), ("Cancel", .cancel),
    ]
    static let renameCode = 1005

    private let conflict: TransferConflict
    private let sizeFormat: SizeFormat
    private(set) var buttons: [NSButton] = []

    init(conflict: TransferConflict, sizeFormat: SizeFormat) {
        self.conflict = conflict
        self.sizeFormat = sizeFormat
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 260), styleMask: [.titled], backing: .buffered, defer: true)
        window.title = AppWindows.title("Target file exists")
        AppWindows.style(window)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.contentView = build()
        AppWindows.fitToContent(window)
        // Visual reading order: Row 1 (Replace, Replace All, Replace All Older), Row 2 (Skip, Skip All, Rename…), Cancel.
        AppWindows.setTabOrder([buttons[0], buttons[1], buttons[4], buttons[2], buttons[3], buttons[5], buttons[6]], in: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// "29 Nov, 14:56:57" (the year only when it isn't this year).
    static func dateText(_ date: Date, now: Date = Date()) -> String {
        let sameYear = Calendar.current.component(.year, from: date) == Calendar.current.component(.year, from: now)
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate(sameYear ? "dMMMHHmmss" : "dMMMyHHmmss")
        return f.string(from: date)
    }

    /// The folder a file is in: "~/Downloads/scripts", or the server and folder.
    static func folder(of location: TransferLocation) -> String {
        switch location {
        case .local(let url): return (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
        case let .remote(session, path): return session.addressLabel + (path as NSString).deletingLastPathComponent
        }
    }

    /// Which side is newer (nil when a date is missing or both are the same).
    static func newerSide(source: Date?, target: Date?) -> Bool? {
        guard let source = source, let target = target, source != target else { return nil }
        return source > target
    }

    /// One file as a card: a coloured bar and icon, the name with what it is ("existing · will be
    /// replaced", "new"), its folder; size and date on the right. The newer side is green.
    private func card(_ location: TransferLocation, tag: String, size: Int64?, date: Date?, newer: Bool) -> NSView {
        let tint: NSColor = newer ? .systemGreen : .tertiaryLabelColor
        let secondary: NSColor = newer ? .systemGreen : .secondaryLabelColor

        let bar = NSView()
        bar.wantsLayer = true
        bar.layer?.backgroundColor = tint.cgColor
        bar.layer?.cornerRadius = 2
        let row = NSStackView(views: [Self.cardIcon(tint), cardText(location, tag: tag, newer: newer, color: secondary), NSView(),
                                      cardFacts(size: size, date: date, color: secondary)])
        row.alignment = .centerY
        row.spacing = 12
        return Self.cardBox(location, bar: bar, row: row)
    }

    private static func cardIcon(_ tint: NSColor) -> NSImageView {
        let icon = NSImageView()
        if let doc = NSImage(systemSymbolName: "doc", accessibilityDescription: nil) {
            icon.image = doc.withSymbolConfiguration(.init(pointSize: 20, weight: .light)) ?? doc
        }
        icon.contentTintColor = tint
        icon.widthAnchor.constraint(equalToConstant: 22).isActive = true
        return icon
    }

    /// The name with what it is, its folder below.
    private func cardText(_ location: TransferLocation, tag: String, newer: Bool, color secondary: NSColor) -> NSStackView {
        let name = NSTextField(labelWithString: location.name)
        name.font = .systemFont(ofSize: 15, weight: .semibold)
        name.lineBreakMode = .byTruncatingMiddle
        let what = NSTextField(labelWithString: tag + (newer ? " · newer" : ""))
        what.font = .systemFont(ofSize: 12)
        what.textColor = secondary
        what.lineBreakMode = .byTruncatingTail
        let nameRow = NSStackView(views: [name, what])
        nameRow.spacing = 8
        nameRow.alignment = .firstBaseline

        let folder = NSTextField(labelWithString: Self.folder(of: location))
        folder.font = .systemFont(ofSize: 12)
        folder.textColor = .secondaryLabelColor
        folder.lineBreakMode = .byTruncatingMiddle

        let text = NSStackView(views: [nameRow, folder])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        for label in [name, what, folder] {
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        name.setContentCompressionResistancePriority(.defaultLow + 1, for: .horizontal)   // the tag gives way first
        return text
    }

    /// Size and date, right-aligned.
    private func cardFacts(size: Int64?, date: Date?, color secondary: NSColor) -> NSStackView {
        let sizeLabel = NSTextField(labelWithString: size.map { EntryFormatter.shared.size($0, as: sizeFormat) } ?? "size unknown")
        sizeLabel.font = .systemFont(ofSize: 12)
        sizeLabel.textColor = .secondaryLabelColor
        let dateLabel = NSTextField(labelWithString: date.map { Self.dateText($0) } ?? "date unknown")
        dateLabel.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        dateLabel.textColor = secondary
        let facts = NSStackView(views: [sizeLabel, dateLabel])
        facts.orientation = .vertical
        facts.alignment = .trailing
        facts.spacing = 4
        facts.setContentCompressionResistancePriority(.required, for: .horizontal)
        return facts
    }

    private static func cardBox(_ location: TransferLocation, bar: NSView, row: NSView) -> NSBox {
        let box = NSBox()
        box.boxType = .custom
        box.titlePosition = .noTitle
        box.cornerRadius = 10
        box.borderWidth = 1
        box.borderColor = AppWindows.Palette.cardBorder
        box.fillColor = AppWindows.Palette.card
        box.contentViewMargins = .zero
        box.toolTip = location.displayPath
        let content = box.contentView!
        for v in [bar, row] {
            v.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(v)
        }
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            bar.widthAnchor.constraint(equalToConstant: 4),
            bar.topAnchor.constraint(equalTo: content.topAnchor, constant: 10),
            bar.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -10),
            row.leadingAnchor.constraint(equalTo: bar.trailingAnchor, constant: 14),
            row.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -14),
            row.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            row.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12),
        ])
        return box
    }

    private func build() -> NSView {
        let newer = Self.newerSide(source: conflict.sourceDate, target: conflict.targetDate)
        let existing = card(conflict.target, tag: "existing · will be replaced",
                            size: conflict.targetSize, date: conflict.targetDate, newer: newer == false)
        let incoming = card(conflict.source, tag: "new", size: conflict.sourceSize, date: conflict.sourceDate, newer: newer == true)
        let arrow = NSImageView()
        if let down = NSImage(systemSymbolName: "arrow.down", accessibilityDescription: "replaced by") {
            arrow.image = down.withSymbolConfiguration(.init(pointSize: 12, weight: .medium)) ?? down
        }
        arrow.contentTintColor = .tertiaryLabelColor
        let arrowRow = NSStackView(views: [arrow])   // centred under the first card
        // A symbol is a fractional number of points tall; whole points keep the window's height exact,
        // so the margin under the buttons doesn't pick up a stray half point.
        arrowRow.heightAnchor.constraint(equalToConstant: ceil(arrowRow.fittingSize.height)).isActive = true
        // The existing file, ↓, the one replacing it.
        let files = NSStackView(views: [existing, arrowRow, incoming])
        files.orientation = .vertical
        files.alignment = .centerX
        files.spacing = 4
        for c in [existing, incoming] { c.widthAnchor.constraint(equalTo: files.widthAnchor).isActive = true }
        let filesSeparator = NSBox()
        filesSeparator.boxType = .separator

        buttons = Self.buttons.enumerated().map { i, entry in
            let b = NSButton(title: entry.0, target: self, action: #selector(pressed(_:)))
            b.bezelStyle = .rounded
            b.tag = 1000 + i
            return b
        }
        buttons[0].keyEquivalent = "\r"
        buttons[1].keyEquivalent = "a"
        buttons[1].keyEquivalentModifierMask = []
        buttons[2].keyEquivalent = "s"
        buttons[2].keyEquivalentModifierMask = []
        buttons[3].keyEquivalent = "k"
        buttons[3].keyEquivalentModifierMask = []
        buttons[4].keyEquivalent = "o"
        buttons[4].keyEquivalentModifierMask = []
        buttons[5].keyEquivalent = "n"
        buttons[5].keyEquivalentModifierMask = []
        buttons[6].keyEquivalent = "\u{1b}"
        buttons[6].keyEquivalentModifierMask = []

        func underline(_ button: NSButton, at index: Int) {
            let attr = NSMutableAttributedString(string: button.title, attributes: [
                .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
            ])
            attr.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: NSRange(location: index, length: 1))
            button.attributedTitle = attr
        }
        underline(buttons[1], at: 8)  // Replace [A]ll
        underline(buttons[2], at: 0)  // [S]kip
        underline(buttons[3], at: 1)  // S[k]ip All
        underline(buttons[4], at: 12) // Replace All [O]lder
        underline(buttons[5], at: 2)  // Re[n]ame…

        // 3-column equal-width action rows (Overwrite row, Skip/Rename row) with Cancel at bottom-right.
        let row1 = NSStackView(views: [buttons[0], buttons[1], buttons[4]])
        let row2 = NSStackView(views: [buttons[2], buttons[3], buttons[5]])
        for row in [row1, row2] {
            row.distribution = .fillEqually
            row.spacing = AppWindows.Layout.controlSpacing
        }

        // Cancel under the third column, as wide as it.
        let bottomBar = NSStackView(views: [NSView(), NSView(), buttons[6]])
        bottomBar.distribution = .fillEqually
        bottomBar.spacing = AppWindows.Layout.controlSpacing

        let m = AppWindows.Layout.margin
        let stack = NSStackView(views: [files, filesSeparator, row1, row2, bottomBar])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = AppWindows.Layout.controlSpacing
        stack.setCustomSpacing(AppWindows.Layout.sectionSpacing, after: files)
        stack.setCustomSpacing(AppWindows.Layout.sectionSpacing, after: filesSeparator)
        stack.edgeInsets = NSEdgeInsets(top: m, left: m, bottom: m, right: m)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let root = NSView()
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            root.widthAnchor.constraint(equalToConstant: 480),
            files.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -m * 2),
            filesSeparator.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -m * 2),
            row1.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -m * 2),
            row2.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -m * 2),
            bottomBar.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -m * 2),
        ])
        return root
    }

    @objc func pressed(_ sender: NSButton) { NSApp.stopModal(withCode: NSApplication.ModalResponse(rawValue: sender.tag)) }

    /// Asks until there is an answer (Rename asks for the new name; cancelling that asks again).
    func run(askName: (String) -> String?) -> ConflictDecision {
        guard let window = window else { return .cancel }
        AppWindows.place(window)
        defer { window.orderOut(nil) }
        while true {
            if let decision = nextDecision(in: window, askName: askName) { return decision }
        }
    }

    private func nextDecision(in window: NSWindow, askName: (String) -> String?) -> ConflictDecision? {
        let code = Modal.runWindow(window).rawValue - 1000
        guard Self.buttons.indices.contains(code) else { return .cancel }
        if let decision = Self.buttons[code].1 { return decision }
        return askName(Self.suggestedName(for: conflict.target.name)).map { .rename($0) }
    }

    /// "photo.jpg" → "photo (2).jpg".
    static func suggestedName(for name: String) -> String {
        let ext = (name as NSString).pathExtension
        let base = ext.isEmpty ? name : (name as NSString).deletingPathExtension
        return ext.isEmpty ? "\(base) (2)" : "\(base) (2).\(ext)"
    }
}
