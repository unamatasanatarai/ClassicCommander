import AppKit

/// A list of pages to switch between (the Options dialog's sidebar): one 26-point row per page, one
/// always selected, filtered by a search with `show`.
final class PageList: NSScrollView, NSTableViewDataSource, NSTableViewDelegate {
    let pages: [String]
    var onSelect: ((Int) -> Void)?
    private let table = NSTableView()
    /// The pages listed (a search leaves out the others), as indexes into `pages`.
    private(set) var shown: [Int]

    init(pages: [String]) {
        self.pages = pages
        shown = Array(pages.indices)
        super.init(frame: .zero)
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("page"))
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 26
        table.intercellSpacing = NSSize(width: 0, height: 2)
        table.allowsEmptySelection = false
        table.dataSource = self
        table.delegate = self
        documentView = table
        hasVerticalScroller = true
        borderType = .bezelBorder
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func select(_ index: Int) {
        guard let row = shown.firstIndex(of: index), table.selectedRow != row else { return }
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
    }

    /// Lists only these pages (keeping the selected one selected when it is among them).
    func show(_ indexes: [Int]) {
        let selected = shown.indices.contains(table.selectedRow) ? shown[table.selectedRow] : nil
        shown = indexes
        table.allowsEmptySelection = true
        table.reloadData()
        if let s = selected, let row = shown.firstIndex(of: s) {
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        table.allowsEmptySelection = shown.isEmpty
    }

    /// Shows the page names again in the current language, keeping the selection.
    func relabel() { show(shown) }

    func numberOfRows(in tableView: NSTableView) -> Int { shown.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let label = UI.label(L10n.tr(pages[shown[row]]))
        label.lineBreakMode = .byTruncatingTail
        return AppWindows.centeredCell(label, leading: 6)
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if shown.indices.contains(table.selectedRow) { onSelect?(shown[table.selectedRow]) }
    }
}
