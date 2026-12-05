import AppKit

/// The command line's lists (history, completions) and combo boxes' lists: a square panel with a
/// one-pixel border, as wide as the field and lined up with it, above it or below it (whichever is
/// asked for, the other when there is no room). Rows are centred
/// text; the selected row is the accent colour. Clicking elsewhere closes it, as a transient popover.
final class ListPopup: NSObject, NSWindowDelegate {
    static let rowHeight: CGFloat = 22
    static let maxVisibleRows = 10

    let panel: ListPopupPanel
    let tableView: NSTableView
    private let scrollView = NSScrollView()
    private weak var anchorWindow: NSWindow?
    /// The list closed (picked, Esc, or a click elsewhere).
    var onClose: (() -> Void)?

    var isShown: Bool { panel.isVisible }

    init(tableView: NSTableView, columnIdentifier: String) {
        self.tableView = tableView
        panel = ListPopupPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 100),
                               styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        super.init()
        panel.level = .popUpMenu
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = true
        panel.acceptsMouseMovedEvents = true
        panel.delegate = self
        // Hover: the row under the mouse lights up, as in a menu (a click or Return then picks it). The
        // panel is the key window, so it gets the mouse-moved events itself (no tracking area needed).
        panel.onMouseMoved = { [weak self] event in self?.mouseMoved(with: event) }

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(columnIdentifier))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.style = .plain
        tableView.rowHeight = Self.rowHeight
        tableView.intercellSpacing = .zero
        tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        tableView.focusRingType = .none

        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.documentView = tableView

        let box = ListPopupBox()
        box.addSubview(scrollView)
        panel.contentView = box
    }

    /// Opens over (or under) `anchor`, as wide as it, `rows` rows tall (at most `maxVisibleRows`).
    func show(rows: Int, relativeTo anchor: NSView, below: Bool = false) {
        guard let window = anchor.window else { return }
        anchorWindow = window
        let field = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let height = CGFloat(min(Self.maxVisibleRows, max(1, rows))) * Self.rowHeight + 2
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? field.insetBy(dx: 0, dy: -1e4)
        let fitsAbove = field.maxY - 1 + height <= visible.maxY
        let fitsBelow = field.minY + 1 - height >= visible.minY
        let y = (below ? !fitsBelow : fitsAbove) ? field.maxY - 1 : field.minY + 1 - height   // shares the field's border line
        panel.appearance = anchor.effectiveAppearance
        panel.setFrame(NSRect(x: field.minX, y: y, width: field.width, height: height), display: false)
        scrollView.frame = panel.contentView!.bounds.insetBy(dx: 1, dy: 1)
        tableView.sizeLastColumnToFit()
        tableView.backgroundColor = AppWindows.Palette.card
        scrollView.backgroundColor = AppWindows.Palette.card
        panel.contentView?.needsDisplay = true
        panel.orderFront(nil)
        panel.makeKey()
        panel.makeFirstResponder(tableView)
    }

    /// The row under the mouse becomes the selected (lit) row.
    func mouseMoved(with event: NSEvent) {
        hover(at: tableView.convert(event.locationInWindow, from: nil))
    }

    func hover(at point: NSPoint) {
        let row = tableView.row(at: point)
        guard row >= 0, row != tableView.selectedRow else { return }
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
    }

    /// Closes the list and gives the keyboard back to the window it opened from.
    func close() { dismiss(returningKeyboard: true) }

    /// A click elsewhere takes the keyboard away: the list closes, the keyboard stays where it went.
    func windowDidResignKey(_ notification: Notification) { dismiss(returningKeyboard: false) }

    private var isClosing = false

    private func dismiss(returningKeyboard: Bool) {
        guard isShown, !isClosing else { return }
        isClosing = true
        defer { isClosing = false }
        panel.orderOut(nil)
        if returningKeyboard { anchorWindow?.makeKey() }
        onClose?()
    }

    /// A row's text, centred in the row.
    static func cell(in tableView: NSTableView, identifier: String, text: String, truncation: NSLineBreakMode,
                     font: NSFont = .monospacedSystemFont(ofSize: 12, weight: .regular)) -> NSView {
        let id = NSUserInterfaceItemIdentifier(identifier)
        let cell = (tableView.makeView(withIdentifier: id, owner: nil) as? ListPopupCell) ?? ListPopupCell(identifier: id)
        cell.label.font = font
        cell.label.lineBreakMode = truncation
        cell.label.stringValue = text
        return cell
    }
}

/// A borderless panel that can take the keyboard (the list's keys).
final class ListPopupPanel: NSPanel {
    var onMouseMoved: ((NSEvent) -> Void)?

    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .mouseMoved { onMouseMoved?(event) }
        super.sendEvent(event)
    }
}

/// The panel's background with its one-pixel border.
final class ListPopupBox: NSView {
    override func draw(_ dirtyRect: NSRect) {
        SquareControls.drawBox(bounds, fill: AppWindows.Palette.card)
    }
}

/// A row: the accent colour when selected, whether or not the list has the keyboard.
final class ListPopupRowView: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        AppWindows.accent.setFill()
        bounds.fill()
    }

    override var isEmphasized: Bool {
        get { true }
        set { _ = newValue }
    }
}

/// A row's label, vertically centred, white on the selected row.
final class ListPopupCell: NSTableCellView {
    let label = NSTextField(labelWithString: "")

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        label.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        textField = label
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { label.textColor = backgroundStyle == .emphasized ? .white : .labelColor }
    }
}

/// A combo box's list, ours instead of AppKit's rounded one: under the box, as wide; a click, Return
/// or Tab picks (as AppKit's: the item is selected, the delegate hears of it, the action is sent);
/// Esc or a click elsewhere closes it.
final class ComboList: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    /// The list open now (one at a time).
    private(set) static var current: ComboList?
    /// Tests: the list that would have opened is handed here instead.
    static var opened: ((ComboList) -> Void)?

    let combo: NSComboBox
    let items: [String]
    let tableView = ComboListTableView()
    private(set) lazy var list = ListPopup(tableView: tableView, columnIdentifier: "Item")

    var isShown: Bool { list.isShown }

    init(combo: NSComboBox) {
        self.combo = combo
        items = combo.objectValues.map { "\($0)" }
        super.init()
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(clicked)
        tableView.onKeyEvent = { [weak self] event in self?.handle(KeyCombo(event)) ?? false }
        list.onClose = { [weak self] in if ComboList.current === self { ComboList.current = nil } }
        tableView.reloadData()   // rows exist before the current value is selected
    }

    /// Opens `combo`'s list (nothing when it has no items), the current value selected.
    @discardableResult
    static func open(for combo: NSComboBox) -> ComboList? {
        current?.close()
        let list = ComboList(combo: combo)
        guard !list.items.isEmpty else { return nil }
        current = list
        if let index = list.items.firstIndex(of: combo.stringValue) {
            list.tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        }
        if let opened = opened { opened(list); return list }
        list.show()
        return list
    }

    func show() {
        list.show(rows: items.count, relativeTo: combo, below: true)
        if tableView.selectedRow >= 0 { tableView.scrollRowToVisible(tableView.selectedRow) }
    }

    func close() { list.close() }

    /// Makes row `row` the combo's value, as picking it from AppKit's list would.
    func pick(_ row: Int) {
        guard items.indices.contains(row) else { return }
        close()
        combo.selectItem(at: row)
        combo.stringValue = items[row]
        combo.sendAction(combo.action, to: combo.target)
        combo.window?.makeFirstResponder(combo)
    }

    @objc private func clicked() { pick(tableView.clickedRow) }

    /// ↑ ↓ move, Return / Enter / Tab pick, Esc closes.
    func handle(_ combo: KeyCombo) -> Bool {
        switch combo.keyCode {
        case KeyCode.down, KeyCode.up:
            let delta = combo.keyCode == KeyCode.down ? 1 : -1
            let row = max(0, min(items.count - 1, tableView.selectedRow < 0 ? 0 : tableView.selectedRow + delta))
            tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            tableView.scrollRowToVisible(row)
        case KeyCode.returnKey, KeyCode.keypadEnter, KeyCode.tab: pick(tableView.selectedRow)
        case KeyCode.escape: close()
        default: return false
        }
        return true
    }

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        ListPopup.cell(in: tableView, identifier: "ComboCell", text: items[row], truncation: .byTruncatingMiddle,
                       font: combo.font ?? .systemFont(ofSize: NSFont.systemFontSize))
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { ListPopupRowView() }
}

/// The combo list's table: its keys go to the list first.
final class ComboListTableView: NSTableView {
    var onKeyEvent: ((NSEvent) -> Bool)?

    override func keyDown(with event: NSEvent) {
        if onKeyEvent?(event) == true { return }
        super.keyDown(with: event)
    }
}
