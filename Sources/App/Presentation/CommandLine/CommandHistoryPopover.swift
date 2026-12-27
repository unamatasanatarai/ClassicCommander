import AppKit

/// List of previously executed commands (a `ListPopup` on the input field); ↑ ↓ and the command
/// line's history keys move through it.
public final class CommandHistoryPopover: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let tableView = HistoryTableView()
    private lazy var list = ListPopup(tableView: tableView, columnIdentifier: "Command")
    private var entries: [String] = []

    public var isShown: Bool { list.isShown }
    public var onSelectForEdit: ((String) -> Void)?
    public var onExecute: ((String, Bool) -> Void)?
    public var onClose: (() -> Void)?
    /// The command line's shortcuts, so its history keys also move through this list.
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

    public func show(entries: [String], relativeTo view: NSView) {
        self.entries = entries
        tableView.reloadData()
        if !entries.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            tableView.scrollRowToVisible(0)
        }
        list.show(rows: entries.count, relativeTo: view)
    }

    public func close() { list.close() }

    // MARK: - NSTableViewDataSource / Delegate

    public func numberOfRows(in tableView: NSTableView) -> Int { entries.count }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        ListPopup.cell(in: tableView, identifier: "HistoryCell", text: entries[row], truncation: .byTruncatingTail)
    }

    public func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { ListPopupRowView() }

    @objc private func rowDoubleClicked() {
        let row = tableView.selectedRow
        guard row >= 0, row < entries.count else { return }
        let cmd = entries[row]
        close()
        onExecute?(cmd, false)
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        handle(KeyCombo(event))
    }

    /// ↑ ↓ ↩ ⇥ Esc work as in any list; the command line's own keys (Options → Shortcuts) too:
    /// history previous / next move, run (in the terminal) runs, complete edits, history / Esc close.
    func handle(_ combo: KeyCombo) -> Bool {
        let bound = keyBindings.action(for: combo, in: .commandLine)
        if Self.closes(combo, bound) {
            close()
            return true
        }
        if let delta = Self.listStep(combo, bound) {
            moveSelection(delta: delta)
            return true
        }
        if Self.runs(combo, bound) {
            let inTerminal = bound == .executeInTerminal || combo.modifiers.contains(.shift)
            return useSelected { [weak self] in self?.onExecute?($0, inTerminal) }
        }
        if Self.edits(combo, bound) {
            return useSelected { [weak self] in self?.onSelectForEdit?($0) }
        }
        return false
    }

    /// Esc, or the leave / history key, closes the list.
    private static func closes(_ combo: KeyCombo, _ bound: CommandAction?) -> Bool {
        combo.keyCode == KeyCode.escape || bound == .leaveCommandLine || bound == .showCommandHistory
    }

    /// ↓ / ↑, or the history next / previous key: the row step in a command-line list (the completion list too).
    static func listStep(_ combo: KeyCombo, _ bound: CommandAction?) -> Int? {
        if combo == KeyCombo(KeyCode.down) || bound == .commandHistoryNext { return 1 }
        if combo == KeyCombo(KeyCode.up) || bound == .commandHistoryPrevious { return -1 }
        return nil
    }

    /// ↩ or Enter, or the run (in the terminal) key, runs the selected command.
    private static func runs(_ combo: KeyCombo, _ bound: CommandAction?) -> Bool {
        let isReturn = combo.keyCode == KeyCode.returnKey || combo.keyCode == KeyCode.keypadEnter
        return bound == .executeInTerminal || bound == .executeCommand || isReturn
    }

    /// ⇥ or Space, or the complete key, takes the selected command into the input for editing.
    private static func edits(_ combo: KeyCombo, _ bound: CommandAction?) -> Bool {
        combo == KeyCombo(KeyCode.tab) || combo == KeyCombo(KeyCode.space) || bound == .autocompleteCommand
    }

    /// Closes the list and hands its selected command to `use`; false when nothing is selected.
    private func useSelected(_ use: (String) -> Void) -> Bool {
        let row = tableView.selectedRow
        guard entries.indices.contains(row) else { return false }
        close()
        use(entries[row])
        return true
    }

    public func moveSelection(delta: Int) {
        guard !entries.isEmpty else { return }
        let current = tableView.selectedRow
        let next = max(0, min(entries.count - 1, (current < 0 ? 0 : current + delta)))
        tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        tableView.scrollRowToVisible(next)
    }
}

final class HistoryTableView: NSTableView {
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
