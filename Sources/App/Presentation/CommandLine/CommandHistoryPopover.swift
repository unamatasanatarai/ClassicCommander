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
        if combo.keyCode == KeyCode.escape || bound == .leaveCommandLine || bound == .showCommandHistory {
            close()
            return true
        }
        if combo == KeyCombo(KeyCode.down) || bound == .commandHistoryNext { moveSelection(delta: 1); return true }
        if combo == KeyCombo(KeyCode.up) || bound == .commandHistoryPrevious { moveSelection(delta: -1); return true }
        let isReturn = combo.keyCode == KeyCode.returnKey || combo.keyCode == KeyCode.keypadEnter
        if bound == .executeInTerminal || bound == .executeCommand || isReturn {
            return useSelected { [weak self] in self?.onExecute?($0, bound == .executeInTerminal || combo.modifiers.contains(.shift)) }
        }
        if combo == KeyCombo(KeyCode.tab) || combo == KeyCombo(KeyCode.space) || bound == .autocompleteCommand {
            return useSelected { [weak self] in self?.onSelectForEdit?($0) }
        }
        return false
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
