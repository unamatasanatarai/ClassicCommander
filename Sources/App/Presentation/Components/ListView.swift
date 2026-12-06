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
    /// `bordered` false: inside a split view or a card that draws its own edge.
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
        hasHorizontalScroller = horizontalScroller
        borderType = bordered ? .bezelBorder : .noBorder
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}
