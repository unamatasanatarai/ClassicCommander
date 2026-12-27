import AppKit

/// Autocomplete suggestions on repeated Tab (a `ListPopup` on the input field).
public final class AutocompletePopup: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let tableView = CompletionTableView()
    private lazy var list = ListPopup(tableView: tableView, columnIdentifier: "Completion")
    private var suggestions: [CommandAutocomplete.Candidate] = []

    public var isShown: Bool { list.isShown }
    public var onAccept: ((CommandAutocomplete.Candidate) -> Void)?
    public var onClose: (() -> Void)?
    /// The command line's shortcuts, so its keys also work in this list.
    public var keyBindings: KeyBindings = .standard

    public override init() {
        super.init()
        setupUI()
    }

    private func setupUI() {
        list.onClose = { [weak self] in self?.onClose?() }
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(rowDoubleClicked)
        tableView.onKeyEvent = { [weak self] event in
            self?.handleKey(event) ?? false
        }
    }

    public func show(suggestions: [CommandAutocomplete.Candidate], relativeTo view: NSView) {
        self.suggestions = suggestions
        tableView.reloadData()
        if !suggestions.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            tableView.scrollRowToVisible(0)
        }
        list.show(rows: suggestions.count, relativeTo: view)
    }

    public func close() { list.close() }

    public func numberOfRows(in tableView: NSTableView) -> Int { suggestions.count }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        ListPopup.cell(in: tableView, identifier: "CompletionCell", text: suggestions[row].display, truncation: .byTruncatingMiddle)
    }

    public func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { ListPopupRowView() }

    @objc private func rowDoubleClicked() {
        acceptSelected()
    }

    private func acceptSelected() {
        let row = tableView.selectedRow
        guard row >= 0, row < suggestions.count else { return }
        let chosen = suggestions[row]
        close()
        onAccept?(chosen)
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        handle(KeyCombo(event))
    }

    /// ↑ ↓ ↩ ⇥ Esc work as in any list; the command line's history, complete, run and leave keys
    /// (Options → Shortcuts) do the same.
    func handle(_ combo: KeyCombo) -> Bool {
        let bound = keyBindings.action(for: combo, in: .commandLine)
        if let delta = CommandHistoryPopover.listStep(combo, bound) {
            moveSelection(delta: delta)
            return true
        }
        if Self.accepts(combo, bound) {
            acceptSelected()
            return true
        }
        if combo.keyCode == KeyCode.escape || bound == .leaveCommandLine {
            close()
            return true
        }
        return false
    }

    /// ↩, Enter or ⇥, or the complete / run key, takes the selected completion.
    private static func accepts(_ combo: KeyCombo, _ bound: CommandAction?) -> Bool {
        [KeyCode.returnKey, KeyCode.keypadEnter, KeyCode.tab].contains(combo.keyCode)
            || bound == .autocompleteCommand || bound == .executeCommand
    }

    private func moveSelection(delta: Int) {
        guard !suggestions.isEmpty else { return }
        let current = tableView.selectedRow
        let next = max(0, min(suggestions.count - 1, (current < 0 ? 0 : current + delta)))
        tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        tableView.scrollRowToVisible(next)
    }
}

final class CompletionTableView: NSTableView {
    var onKeyEvent: ((NSEvent) -> Bool)?

    override func keyDown(with event: NSEvent) {
        if onKeyEvent?(event) == true { return }
        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if onKeyEvent?(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
}
