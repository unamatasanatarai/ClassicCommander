import AppKit

/// Multi-Rename Tool (⌃M), laid out like Total Commander's: name and extension masks with buttons
/// for the placeholders, Search & Replace, upper/lowercase and the counter on top; the old and new
/// names below (problems in red, which keep Start! off); Start!, Undo and Close at the bottom.
/// Works on the marked files and folders of the active panel, or on the whole list.
final class MultiRenameWindowController: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate,
    NSComboBoxDelegate, NSTextFieldDelegate {
    weak var commander: CommanderView?
    private let defaults: UserDefaults

    let nameField = NSComboBox()
    let extField = NSTextField()
    let searchField = NSComboBox()
    let replaceField = NSComboBox()
    let caseBox = NSButton(checkboxWithTitle: "Case sensitive", target: nil, action: nil)
    let firstOnlyBox = NSButton(checkboxWithTitle: "Only the first (1x)", target: nil, action: nil)
    let extensionBox = NSButton(checkboxWithTitle: "Also the extension", target: nil, action: nil)
    let regexBox = NSButton(checkboxWithTitle: "RegEx", target: nil, action: nil)
    let casePopup = NSPopUpButton()
    let startField = NSTextField()
    let stepField = NSTextField()
    let digitsPopup = NSPopUpButton()
    let table = NSTableView()
    let statusLabel = NSTextField(labelWithString: "")
    /// "✕ 2 failed" after a run where some names could not be changed (the reasons are on the rows).
    let failedBadge = NSTextField(labelWithString: "")
    let startButton = NSButton(title: "Start!", target: nil, action: nil)
    let undoButton = NSButton(title: "Undo", target: nil, action: nil)
    let closeButton = NSButton(title: "Close", target: nil, action: nil)

    /// What is being renamed (updated to the new names after Start!).
    private(set) var entries: [FileEntry] = []
    private(set) var rows: [MultiRename.Row] = []
    /// The panel the entries come from.
    private weak var panel: PanelView?
    /// The renames of the last Start! (Undo reverses them).
    private(set) var lastRun: [MultiRename.Move] = []
    /// Files the last Start! or Undo could not rename (by path), with the short reason shown on their row.
    private(set) var failures: [String: String] = [:]

    private enum Key {
        static let names = "multiRename.nameHistory"
        static let searches = "multiRename.searchHistory"
        static let replaces = "multiRename.replaceHistory"
    }

    init(commander: CommanderView, defaults: UserDefaults = .standard) {
        self.commander = commander
        self.defaults = defaults
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 500),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: true)
        window.title = AppWindows.title("Multi-Rename Tool")
        window.minSize = NSSize(width: 820, height: 400)
        window.isReleasedWhenClosed = false
        AppWindows.style(window)
        super.init(window: window)
        window.delegate = self
        window.contentView = build()
        let loop: [NSView] = [
            nameField, extField, searchField, replaceField,
            caseBox, extensionBox, casePopup, regexBox, firstOnlyBox,
            startField, stepField, digitsPopup,
            startButton, undoButton, closeButton,
        ]
        AppWindows.setTabOrder(loop, in: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: Building

    private func group(_ title: String, _ views: [NSView]) -> NSStackView {
        let heading = NSTextField(labelWithString: title)
        heading.font = .boldSystemFont(ofSize: 12)
        let stack = NSStackView(views: [heading] + views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        return stack
    }

    private func tokenButton(_ title: String, _ token: String, into field: NSTextField) -> NSButton {
        let b = NSButton(title: title, target: self, action: #selector(insertToken(_:)))
        b.bezelStyle = .rounded
        b.controlSize = .small
        b.identifier = NSUserInterfaceItemIdentifier(token)
        b.tag = field === extField ? 1 : 0
        b.refusesFirstResponder = true
        return b
    }

    private func configureFieldsAndControls() {
        nameField.stringValue = "[N]"
        extField.stringValue = "[E]"
        nameField.addItems(withObjectValues: defaults.stringArray(forKey: Key.names) ?? [])
        searchField.addItems(withObjectValues: defaults.stringArray(forKey: Key.searches) ?? [])
        replaceField.addItems(withObjectValues: defaults.stringArray(forKey: Key.replaces) ?? [])
        configureTargetsAndPopups()
        configureNumericFields()
        nameField.widthAnchor.constraint(equalToConstant: 220).isActive = true
        extField.widthAnchor.constraint(equalToConstant: 110).isActive = true
        searchField.widthAnchor.constraint(equalToConstant: 180).isActive = true
        replaceField.widthAnchor.constraint(equalToConstant: 180).isActive = true
    }

    private func configureTargetsAndPopups() {
        for f in [nameField, extField, searchField, replaceField, startField, stepField] as [NSTextField] {
            f.delegate = self; f.target = self; f.action = #selector(changed)
        }
        for c in [caseBox, firstOnlyBox, extensionBox, regexBox, casePopup, digitsPopup] as [NSControl] {
            c.target = self; c.action = #selector(changed)
        }
        casePopup.addItems(withTitles: RenameRules.Case.allCases.map(\.label))
        digitsPopup.addItems(withTitles: (1...10).map(String.init))
        digitsPopup.widthAnchor.constraint(equalToConstant: 60).isActive = true
    }

    private func configureNumericFields() {
        startField.integerValue = 1
        stepField.integerValue = 1
        for f in [startField, stepField] {
            f.alignment = .right
            f.widthAnchor.constraint(equalToConstant: 60).isActive = true
            let formatter = NumberFormatter()
            formatter.allowsFloats = false
            f.formatter = formatter
        }
    }

    private func build() -> NSView {
        configureFieldsAndControls()

        let nameButtons = NSGridView(views: [
            [tokenButton("[N] Name", "[N]", into: nameField), tokenButton("[YMD] Date", "[YMD]", into: nameField)],
            [tokenButton("[N#-#] Range", "[N1-3]", into: nameField), tokenButton("[hms] Time", "[hms]", into: nameField)],
            [tokenButton("[C] Counter", "[C]", into: nameField), NSGridCell.emptyContentView],
        ])
        nameButtons.rowSpacing = 4
        nameButtons.columnSpacing = 4
        let extButtons = NSStackView(views: [tokenButton("[E] Ext.", "[E]", into: extField), tokenButton("[E#-#] Range", "[E1-3]", into: extField),
                                             tokenButton("[C] Counter", "[C]", into: extField)])
        extButtons.orientation = .vertical
        extButtons.alignment = .leading
        extButtons.spacing = 4
        let searchGrid = NSGridView(views: [
            [NSTextField(labelWithString: "Search for:"), searchField],
            [NSTextField(labelWithString: "Replace with:"), replaceField],
        ])
        searchGrid.rowSpacing = 6
        let checks = NSGridView(views: [[caseBox, firstOnlyBox], [extensionBox, regexBox]])
        checks.rowSpacing = 4
        let counterGrid = NSGridView(views: [
            [NSTextField(labelWithString: "Start at:"), startField],
            [NSTextField(labelWithString: "Step by:"), stepField],
            [NSTextField(labelWithString: "Digits:"), digitsPopup],
        ])
        counterGrid.rowSpacing = 6
        counterGrid.column(at: 0).xPlacement = .leading
        counterGrid.column(at: 1).xPlacement = .fill   // the three controls one width, one column
        for r in 0..<counterGrid.numberOfRows { counterGrid.row(at: r).yPlacement = .center }
        // Start at, Step by and Digits stay together at the top of the group, however tall the others are.
        counterGrid.setContentHuggingPriority(.required, for: .vertical)
        let top = NSStackView(views: [
            group("Rename mask: file name", [nameField, nameButtons]),
            group("Extension", [extField, extButtons]),
            group("Search & Replace", [searchGrid, checks, NSTextField(labelWithString: "Upper/lowercase:"), casePopup]),
            group("Counter [C]", [counterGrid]),
        ])
        top.alignment = .top
        top.spacing = 18

        for (id, title, width) in [("old", "Old name", 300), ("new", "New name", 300), ("size", "Size", 90), ("date", "Date", 140), ("where", "Location", 220)] {
            let c = NSTableColumn(identifier: .init(id))
            c.title = title
            c.width = CGFloat(width)
            c.sortDescriptorPrototype = NSSortDescriptor(key: id, ascending: true)
            table.addTableColumn(c)
        }
        table.dataSource = self
        table.delegate = self
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = 20
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        for (b, sel) in [(startButton, #selector(startPressed)), (undoButton, #selector(undoPressed)), (closeButton, #selector(closePressed))] {
            b.bezelStyle = .rounded
            b.target = self
            b.action = sel
        }
        startButton.keyEquivalent = "\r"
        closeButton.keyEquivalent = "\u{1b}"
        statusLabel.lineBreakMode = .byTruncatingTail
        configureFailedBadge()
        let bottom = NSStackView(views: [failedBadge, statusLabel, NSView(), undoButton, closeButton, startButton])
        bottom.spacing = AppWindows.Layout.controlSpacing

        let stack = NSStackView(views: [top, scroll, bottom])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        let m = AppWindows.Layout.margin
        stack.edgeInsets = NSEdgeInsets(top: m, left: m, bottom: m, right: m)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let root = NSView()
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -m * 2),
            bottom.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -m * 2),
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 200),
        ])
        return root
    }

    // MARK: Showing

    /// Opens on the marked entries of `panel`, or on its whole list when nothing is marked.
    func present(for panel: PanelView) {
        self.panel = panel
        let marked = panel.model.entries.filter { $0.kind != .parent && panel.model.marked.contains($0.name) }
        entries = marked.isEmpty ? panel.model.entries.filter { $0.kind != .parent } : marked
        lastRun = []
        failures = [:]
        failedBadge.isHidden = true
        update()
        if let window = window { AppWindows.place(window) }
        showWindow(nil)
        window?.makeFirstResponder(nameField)
    }

    /// The rules as set in the window.
    var rules: RenameRules {
        var r = RenameRules()
        r.nameMask = nameField.stringValue
        r.extensionMask = extField.stringValue
        r.search = searchField.stringValue
        r.replace = replaceField.stringValue
        r.caseSensitive = caseBox.state == .on
        r.firstOnly = firstOnlyBox.state == .on
        r.includeExtension = extensionBox.state == .on
        r.regex = regexBox.state == .on
        r.letterCase = RenameRules.Case.allCases[max(0, casePopup.indexOfSelectedItem)]
        r.counterStart = startField.integerValue
        r.counterStep = stepField.integerValue
        r.counterDigits = max(1, digitsPopup.indexOfSelectedItem + 1)
        return r
    }

    /// Names in the folder that aren't being renamed (a new name may not take one of them).
    private var otherNames: Set<String> {
        let all = Set(panel?.model.allEntries.filter { $0.kind != .parent }.map(\.name) ?? [])
        return all.subtracting(entries.map(\.name))
    }

    /// Recomputes the new names and what is wrong with them (an edit also clears the last run's failures).
    @objc func changed() { masksEdited() }
    func controlTextDidChange(_ obj: Notification) { masksEdited() }
    func comboBoxSelectionDidChange(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in self?.masksEdited() }
    }

    private func masksEdited() {
        failures = [:]
        failedBadge.isHidden = true
        update()
    }

    func update() {
        do {
            rows = try MultiRename.preview(entries, rules: rules, existing: otherNames)
            let problems = rows.filter { $0.problem != nil }.count
            let changes = rows.filter(\.changes).count
            if problems > 0 {
                statusLabel.stringValue = "\(problems) name\(problems == 1 ? " has a problem" : "s have problems") (in red) — fix the masks to rename"
                statusLabel.textColor = .systemRed
            } else {
                statusLabel.stringValue = changes == 0 ? "Nothing changes yet — edit the masks above"
                    : "\(changes) of \(entries.count) will be renamed. Press Start!"
                statusLabel.textColor = .labelColor
            }
            startButton.isEnabled = problems == 0 && changes > 0
        } catch {
            rows = entries.map { MultiRename.Row(entry: $0, newName: $0.name, problem: nil) }
            statusLabel.stringValue = "The regular expression is not valid: \(error.localizedDescription)"
            statusLabel.textColor = .systemRed
            startButton.isEnabled = false
        }
        undoButton.isEnabled = !lastRun.isEmpty
        table.reloadData()
    }

    /// [N] Name, [C] Counter…: puts the placeholder where the cursor is in its field.
    @objc func insertToken(_ sender: NSButton) {
        let field: NSTextField = sender.tag == 1 ? extField : nameField
        let token = sender.identifier?.rawValue ?? ""
        if let editor = field.currentEditor() {
            editor.insertText(token)
        } else {
            field.stringValue += token
        }
        masksEdited()
    }

    // MARK: Renaming

    /// Renames on this Mac, or on the server the panel shows.
    private func renamer() -> (URL, URL) throws -> Void {
        if let panel = panel, let session = commander?.ftp.session(for: panel) {
            return { from, to in
                try session.client.rename(RemoteSession.path(of: from), to: RemoteSession.path(of: to))
                session.invalidate(RemoteSession.path(of: from.deletingLastPathComponent()))
            }
        }
        return { from, to in try FileManager.default.moveItem(at: from, to: to) }
    }

    @objc func startPressed() {
        update()
        guard startButton.isEnabled else { return NSSound.beep() }
        rememberHistory()
        let total = rows.filter(\.changes).count
        let outcome = MultiRename.apply(rows, rename: renamer())
        lastRun = outcome.done
        follow(outcome.done)
        finish("\(outcome.done.count) of \(total) renamed", outcome)
    }

    @objc func undoPressed() {
        guard !lastRun.isEmpty else { return NSSound.beep() }
        let outcome = MultiRename.undo(lastRun, rename: renamer())
        follow(outcome.done)
        lastRun = []
        finish("Undone: \(outcome.done.count) name\(outcome.done.count == 1 ? "" : "s") back", outcome)
    }

    /// The list keeps showing the same files under their new names.
    private func follow(_ moves: [MultiRename.Move]) {
        var renamed: [String: URL] = [:]
        for move in moves { renamed[move.from.path] = move.to }
        entries = entries.map { e in
            guard let to = renamed[e.url.path] else { return e }
            return FileEntry(name: to.lastPathComponent, url: to, kind: e.kind, size: e.size, modified: e.modified,
                             isSymlink: e.isSymlink, permissions: e.permissions)
        }
    }

    /// Shows what a run did: "1 of 3 renamed" and, when some failed, the "✕ N failed" badge
    /// (the full messages in its tooltip) and the reason on each failed row.
    private func finish(_ message: String, _ outcome: MultiRename.Outcome) {
        commander?.reloadPanels()
        failures = outcome.failed
        update()
        statusLabel.stringValue = message
        statusLabel.textColor = .labelColor
        let count = max(outcome.failed.count, outcome.errors.isEmpty ? 0 : 1)
        failedBadge.stringValue = "✕  \(count) failed"
        failedBadge.toolTip = outcome.errors.joined(separator: "\n")
        failedBadge.isHidden = count == 0
    }

    private func configureFailedBadge() {
        failedBadge.font = .systemFont(ofSize: 12, weight: .semibold)
        failedBadge.textColor = .systemRed
        failedBadge.alignment = .center
        failedBadge.wantsLayer = true
        failedBadge.layer?.backgroundColor = NSColor.systemRed.withAlphaComponent(0.12).cgColor
        failedBadge.layer?.cornerRadius = 10
        failedBadge.isHidden = true
        failedBadge.heightAnchor.constraint(equalToConstant: 22).isActive = true
        failedBadge.widthAnchor.constraint(greaterThanOrEqualToConstant: 84).isActive = true
    }

    private func rememberHistory() {
        for (box, key) in [(nameField, Key.names), (searchField, Key.searches), (replaceField, Key.replaces)] {
            let value = box.stringValue
            guard !value.isEmpty else { continue }
            var history = defaults.stringArray(forKey: key) ?? []
            history.removeAll { $0 == value }
            history.insert(value, at: 0)
            history = Array(history.prefix(15))
            defaults.set(history, forKey: key)
            box.removeAllItems()
            box.addItems(withObjectValues: history)
        }
    }

    @objc func closePressed() { close() }

    func windowWillClose(_ notification: Notification) { lastRun = [] }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    /// Click a column title: sort by it (the counter follows the new order).
    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        guard let d = tableView.sortDescriptors.first, let key = d.key else { return }
        entries.sort { a, b in
            let r = sortValue(for: a, key: key).localizedStandardCompare(sortValue(for: b, key: key))
            return d.ascending ? r == .orderedAscending : r == .orderedDescending
        }
        update()
    }

    private static let sortKeyGetters: [String: (MultiRenameWindowController, FileEntry) -> String] = [
        "size": { _, entry in sizeSortKey(for: entry) },
        "new": { vc, entry in vc.newSortName(for: entry) },
        "date": { _, entry in EntryFormatter.shared.date(entry) },
        "where": { _, entry in entry.url.deletingLastPathComponent().path },
    ]

    private func sortValue(for entry: FileEntry, key: String) -> String {
        Self.sortKeyGetters[key]?(self, entry) ?? entry.name
    }

    private static func sizeSortKey(for entry: FileEntry) -> String {
        String(format: "%020lld", entry.size ?? -1)
    }

    private func newSortName(for entry: FileEntry) -> String {
        (try? MultiRename.newName(for: entry, index: 0, rules: rules)) ?? entry.name
    }

    /// The reason a row failed in the last run, if it did.
    func failure(at row: Int) -> String? {
        rows.indices.contains(row) ? failures[rows[row].entry.url.path] : nil
    }

    /// A failed row is taller: its new name with the reason under it.
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        failure(at: row) == nil ? tableView.rowHeight : 38
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let view = FailedTintRowView()
        view.failed = failure(at: row) != nil
        return view
    }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard rows.indices.contains(row) else { return nil }
        if column?.identifier.rawValue == "new", let reason = failure(at: row) {
            return failedNameCell(rows[row].newName, reason: reason)
        }
        let label = cellLabel(for: rows[row], columnID: column?.identifier.rawValue)
        label.lineBreakMode = .byTruncatingMiddle
        return AppWindows.centeredCell(label)
    }

    private static let cellLabelBuilders: [String: (MultiRenameWindowController, MultiRename.Row) -> NSTextField] = [
        "new": { vc, row in vc.newNameLabel(for: row) },
        "size": { _, row in sizeLabel(for: row.entry) },
        "date": { _, row in NSTextField(labelWithString: EntryFormatter.shared.date(row.entry)) },
        "where": { vc, row in NSTextField(labelWithString: vc.locationString(for: row.entry)) },
    ]

    private func cellLabel(for r: MultiRename.Row, columnID: String?) -> NSTextField {
        if let id = columnID, let builder = Self.cellLabelBuilders[id] { return builder(self, r) }
        return NSTextField(labelWithString: EntryFormatter.visible(r.entry.name))
    }

    private static func sizeLabel(for entry: FileEntry) -> NSTextField {
        let text = entry.kind == .file ? EntryFormatter.shared.grouped(entry.size ?? 0) : "<DIR>"
        let label = NSTextField(labelWithString: text)
        label.alignment = .right
        return label
    }

    private func newNameLabel(for r: MultiRename.Row) -> NSTextField {
        let label = NSTextField(labelWithString: EntryFormatter.visible(r.newName))
        if let problem = r.problem {
            label.textColor = .systemRed
            label.toolTip = problem
        } else if r.changes {
            label.font = .boldSystemFont(ofSize: 13)
        }
        return label
    }

    /// ⓘ, then the new name in bold over "Not renamed: <reason>." in red.
    private func failedNameCell(_ name: String, reason: String) -> NSView {
        let icon = NSImageView()
        if let image = NSImage(systemSymbolName: "exclamationmark.circle", accessibilityDescription: "Not renamed") {
            icon.image = image.withSymbolConfiguration(.init(pointSize: 14, weight: .regular)) ?? image
        }
        icon.contentTintColor = .systemRed
        let title = NSTextField(labelWithString: EntryFormatter.visible(name))
        title.font = .boldSystemFont(ofSize: 13)
        let detail = NSTextField(labelWithString: "Not renamed: \(reason).")
        detail.font = .systemFont(ofSize: 11)
        detail.textColor = .systemRed
        detail.toolTip = detail.stringValue
        for label in [title, detail] {
            label.lineBreakMode = .byTruncatingTail
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        let lines = NSStackView(views: [title, detail])
        lines.orientation = .vertical
        lines.alignment = .leading
        lines.spacing = 1
        let row = NSStackView(views: [icon, lines])
        row.spacing = 6
        row.alignment = .centerY
        let cell = NSTableCellView()
        cell.textField = title
        row.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            row.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -4),
            row.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    private func locationString(for entry: FileEntry) -> String {
        let url = entry.url.deletingLastPathComponent()
        return url.isRemoteLocation ? (commander?.ftp.displayAddress(of: url) ?? url.path) : url.path
    }
}

/// A light red row for a file the last run could not rename (selection draws over it as usual).
final class FailedTintRowView: NSTableRowView {
    var failed = false

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        guard failed else { return }
        NSColor.systemRed.withAlphaComponent(0.1).setFill()
        bounds.fill()
    }
}
