import AppKit

/// A list: a table (or outline) in a bordered scroll view, with its columns. One control, built the same
/// way everywhere: full-width rows (`.fullWidth`, never AppKit's inset style), `rowHeight` rows,
/// alternating backgrounds, a header with sortable columns.
///
///     let table = NSTableView()   // or a subclass, an NSOutlineView
///     let list = ListView(table: table, columns: [
///         .init("name", "Name", width: 180),
///         .init("size", "Size", width: 70, alignment: .right),
///     ])
///
/// The controller keeps its own reference to `table` (its data source, delegate and actions are its own).
final class ListView: NSScrollView {
    let table: NSTableView

    /// One column of the list.
    struct Column {
        let id: String
        let title: String
        let width: CGFloat
        var minWidth: CGFloat?
        var maxWidth: CGFloat?
        /// The header's alignment (the cells align themselves).
        var alignment: NSTextAlignment = .left
        /// A click on the header sorts by this column (`sortDescriptorPrototype`, key = `id`).
        var sortable = true
        /// nil: AppKit's default (the user can resize it, it shares the list's width).
        var resizing: NSTableColumn.ResizingOptions?

        init(_ id: String, _ title: String = "", width: CGFloat, minWidth: CGFloat? = nil, maxWidth: CGFloat? = nil,
             alignment: NSTextAlignment = .left, sortable: Bool = true, resizing: NSTableColumn.ResizingOptions? = nil) {
            self.id = id
            self.title = title
            self.width = width
            self.minWidth = minWidth
            self.maxWidth = maxWidth
            self.alignment = alignment
            self.sortable = sortable
            self.resizing = resizing
        }

        /// A column of dates: as wide as the widest date in the user's date format (`UI.columnFont`), so
        /// a date is never cut; it can be widened, not narrowed below that.
        static func date(_ id: String, _ title: String = "Date", sortable: Bool = true) -> Column {
            let width = ListView.dateColumnWidth()
            return Column(id, title, width: width, minWidth: width, sortable: sortable, resizing: .userResizingMask)
        }

        /// The AppKit column (`sorts`: the list has a header to click).
        func tableColumn(sorts: Bool) -> NSTableColumn {
            let column = NSTableColumn(identifier: .init(id))
            column.title = title
            column.width = width
            column.headerCell.alignment = alignment
            if let minWidth { column.minWidth = minWidth }
            if let maxWidth { column.maxWidth = maxWidth }
            if let resizing { column.resizingMask = resizing }
            if sortable && sorts { column.sortDescriptorPrototype = NSSortDescriptor(key: id, ascending: true) }
            return column
        }
    }

    /// `header` false: no header row (a one-column list). `rowHeight`: `AppWindows.Layout.rowHeight`, or
    /// `compactRowHeight` for long file lists; another height only for rows whose content needs it.
    /// `bordered` false: inside a split view or a card that draws its own edge. `horizontalScroller`: the
    /// content scrolls sideways instead of fitting (a hex dump); otherwise every column fits (`fitColumns`).
    init(table: NSTableView, columns: [Column], header: Bool = true, rowHeight: CGFloat = AppWindows.Layout.rowHeight,
         alternating: Bool = true, bordered: Bool = true, horizontalScroller: Bool = false) {
        self.table = table
        super.init(frame: .zero)
        for column in columns { table.addTableColumn(column.tableColumn(sorts: header)) }
        if !header { table.headerView = nil }
        table.style = .fullWidth   // "automatic" turns inset on a tab page: padded rows, wider than the view
        table.rowHeight = rowHeight
        table.usesAlternatingRowBackgroundColors = alternating
        documentView = table
        hasVerticalScroller = true
        // A list fits its columns; one the user widens past the edge can still be scrolled to.
        fitsColumns = !horizontalScroller
        hasHorizontalScroller = true
        autohidesScrollers = !horizontalScroller
        borderType = bordered ? .bezelBorder : .noBorder
        for column in table.tableColumns { intended[column.identifier] = column.width }
        NotificationCenter.default.addObserver(self, selector: #selector(columnResized(_:)),
                                               name: NSTableView.columnDidResizeNotification, object: table)
    }

    /// Every column in view (`fitColumns`); false: the content scrolls sideways (a hex dump).
    private var fitsColumns = true
    /// The width each column is meant to have: as built, or as the user dragged it.
    private(set) var intended: [NSUserInterfaceItemIdentifier: CGFloat] = [:]
    /// The width the columns were last fitted to: they are fitted again only when it changes.
    private var fittedWidth: CGFloat = 0
    /// Where spare room goes (the table's autoresizing style as its controller set it). AppKit's own
    /// autoresizing is switched off: it squeezed columns to their minimum while a page was built at no
    /// width, and re-squeezed them right after every fit.
    private(set) var growth: NSTableView.ColumnAutoresizingStyle = .uniformColumnAutoresizingStyle

    override func tile() {
        super.tile()
        fitColumns()
    }

    /// A column the user dragged to a new width keeps it: that is its width from now on.
    @objc func columnResized(_ note: Notification) {
        guard let header = table.headerView, header.resizedColumn >= 0,
              let column = note.userInfo?["NSTableColumn"] as? NSTableColumn else { return }
        intended[column.identifier] = column.width
    }

    /// Whenever the list gets a new width (first shown, window resized), its columns start again from
    /// their intended widths: wider together than the list, they shrink in proportion (none below its
    /// minimum); narrower, the spare room goes where the table's autoresizing style says. Fitted to a
    /// passing narrow width and then left to AppKit, a list kept columns squeezed to their minimum or
    /// spilling past its edge.
    func fitColumns() {
        takeOverAutoresizing()
        let available = contentView.bounds.width
        guard needsFit(available) else { return }
        fittedWidth = available
        let columns = table.tableColumns.filter { !$0.isHidden }
        for column in columns { column.width = intended[column.identifier] ?? column.width }
        let room = available - table.intercellSpacing.width * CGFloat(columns.count)
        share(room - columns.reduce(0) { $0 + $1.width }, among: columns)
        trimOverflow(columns, to: available)
    }

    /// A list that fits its columns, with a width, a new one.
    private func needsFit(_ available: CGFloat) -> Bool {
        fitsColumns && available > 0 && abs(available - fittedWidth) > 0.5
    }

    /// Spare room (negative: too little) shared among the columns.
    private func share(_ spare: CGFloat, among columns: [NSTableColumn]) {
        if spare < -0.5 { Self.shrink(columns, by: -spare) } else if spare > 0.5 { give(spare, to: columns) }
    }

    /// The table's autoresizing style becomes `growth`; AppKit no longer resizes the columns itself.
    private func takeOverAutoresizing() {
        guard table.columnAutoresizingStyle != .noColumnAutoresizing else { return }
        growth = table.columnAutoresizingStyle
        table.columnAutoresizingStyle = .noColumnAutoresizing
    }

    /// What AppKit adds that the columns' sum doesn't know (an inset style's side padding): measured on
    /// the laid-out table and taken off the columns.
    private func trimOverflow(_ columns: [NSTableColumn], to available: CGFloat) {
        table.tile()
        let over = table.frame.width - available
        if over > 0.5 { Self.shrink(columns, by: over) }
    }

    /// Columns narrower by `excess` in all, each in proportion to its width, none below its minimum.
    static func shrink(_ columns: [NSTableColumn], by excess: CGFloat) {
        var left = excess
        for _ in 0..<4 where left > 0.5 {   // columns at their minimum leave the rest to the others
            let flexible = columns.filter { $0.width > $0.minWidth + 0.5 }
            let total = flexible.reduce(0) { $0 + $1.width }
            guard total > 0 else { return }
            let cut = left   // this round's share-out, in proportion
            for column in flexible {
                let before = column.width
                column.width = max(column.minWidth, before - cut * before / total)
                left -= before - column.width
            }
        }
    }

    /// Spare room to the columns the autoresizing style names: the first, the last, or all of them that
    /// resize with the table, in proportion.
    func give(_ spare: CGFloat, to columns: [NSTableColumn]) {
        switch growth {
        case .firstColumnOnlyAutoresizingStyle: columns.first.map { $0.width += spare }
        case .lastColumnOnlyAutoresizingStyle, .noColumnAutoresizing: columns.last.map { $0.width += spare }
        default:
            let growing = columns.filter { $0.resizingMask.contains(.autoresizingMask) }
            let total = growing.reduce(0) { $0 + $1.width }
            guard total > 0 else { columns.last.map { $0.width += spare }; return }
            for column in growing { column.width += spare * column.width / total }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The widest date in the user's date format (28.12.2088 23:58) in `UI.columnFont`, plus the cell's padding.
    static func dateColumnWidth() -> CGFloat {
        let widest = DateComponents(calendar: Calendar(identifier: .gregorian), year: 2088, month: 12, day: 28, hour: 23, minute: 58).date ?? Date()
        let text = EntryFormatter.shared.date(FileEntry(name: "", url: URL(fileURLWithPath: "/"), kind: .file, modified: widest))
        return ceil((text as NSString).size(withAttributes: [.font: UI.columnFont]).width) + 12
    }
}
