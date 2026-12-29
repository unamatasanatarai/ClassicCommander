import AppKit

/// One file panel in Total Commander's layout, top to bottom:
///   drive bar   "[Macintosh HD]  76,5 G of 117,1 G free"        ~  \  ..
///   path bar    "/Users/me/*.*"   (highlighted when the panel is active)
///   headers     ↑Name | Ext | Size | Date | Attr   (click to sort)
///   rows        icon + name, ext, size, date, attributes; cursor bar
///   status      "11 files, 2 folders · 88,4 KB" (with a selection: "Selected 1 of 11 files, …")
/// It does not take keyboard focus; `CommanderView` routes keys to the active panel's model.
public final class PanelView: NSView {
    public let model: PanelModel
    public var theme: Theme = .standard {
        didSet { if theme != oldValue { palette = Palette(theme); needsDisplay = true } }
    }
    public var display: DisplayOptions = .standard {
        didSet { if display != oldValue { needsDisplay = true } }
    }
    public var isActive = false { didSet { if isActive != oldValue { needsDisplay = true } } }
    /// Off for the Options preview, which has no real volume.
    public var showsVolumeInfo = true
    /// Height of the tab bar shown between the drive bar and the path bar (0 when hidden).
    public var tabHeight: CGFloat = 0 {
        didSet {
            if tabHeight != oldValue {
                needsDisplay = true
                model.ensureCursorVisible(visibleRows: visibleRows)
            }
        }
    }

    /// Called on any click inside the panel, so the container can move focus here.
    public var onActivate: (() -> Void)?
    /// Called on a double click on a row (the cursor is already on it).
    public var onOpen: (() -> Void)?
    /// The ⇧6 name editor while it is open.
    var renameField: RenameField?
    /// The in-place path editor while it is open.
    var pathField: PathField?
    /// Called to report hints or messages to the user.
    public var onShowHint: ((String) -> Void)?
    /// Optional custom handler for typed paths (e.g. for remote sessions).
    public var onNavigateToPath: ((String) -> Bool)?
    /// Called on a click on ▼ in the path bar, to open the directory hotlist (like ⌃D).
    public var onHotlist: (() -> Void)?
    /// Called on a click on the drive name, to open the location menu (like ⌥1 / ⌥2).
    public var onLocationMenu: (() -> Void)?
    /// Folders whose size is being worked out; they show "…" in the Size column meanwhile.
    public var pendingSizes: Set<String> = [] { didSet { needsDisplay = true } }

    /// Set while the panel shows an FTP server: drive bar text, address for the path bar, and
    /// whether the connection is unencrypted (shown in red).
    public var remote: (status: String, address: String, insecure: Bool)? { didSet { needsDisplay = true } }
    /// "Connecting…" / "Reading /path…" while a remote listing loads (shown in the status line).
    public var busyText: String? { didSet { needsDisplay = true } }
    /// Files were dropped here: from a panel (`source`, nil = Finder or another app) into `folder`
    /// (the panel's folder, or the folder row under the mouse); `move` when ⇧ or ⌘ was held.
    public var onDrop: ((_ drop: PanelDrop) -> Void)?
    /// Files dragged out were moved or deleted by another app (Finder, the Trash).
    public var onFilesChanged: (() -> Void)?
    /// Navigation from the ~ \ .. buttons, routed through the commander (so it works for FTP too).
    public var onNavigate: ((CommandAction) -> Void)?

    /// True while the quick search box covers the status line (the status text is not drawn then).
    public var isStatusCovered = false { didSet { needsDisplay = true } }

    /// The status line area, where the quick search box appears.
    public var statusRect: NSRect { layoutInfo.status }

    /// Where the location menu opens: just under the drive bar.
    public var menuAnchor: NSPoint { NSPoint(x: 2, y: barHeight) }

    private var palette = Palette(.standard)
    /// The app's formatter (Options → Formats), read each time so a change shows at once.
    private var formatter: EntryFormatter { EntryFormatter.shared }
    /// Select → Show Same and Different Files: each entry's state against the other panel, by name;
    /// nil when not comparing. Drawn as a coloured bar at the start of the row.
    /// Runs before each drawing (the commander brings the comparison up to date there).
    public var willDraw: (() -> Void)?
    public var comparison: [String: PanelComparison.Status]? {
        didSet { if comparison != oldValue { needsDisplay = true } }
    }
    private var scrollRemainder: CGFloat = 0
    private var volumeCache: (directory: URL, formats: DisplayFormats, text: String, icon: NSImage)?

    private let barHeight: CGFloat = 22
    private let headerHeight: CGFloat = 20
    private let rowHeight: CGFloat = 19
    private let iconSize: CGFloat = 16

    public init(model: PanelModel) {
        self.model = model
        super.init(frame: .zero)
        registerForDraggedTypes([Self.entryDragType, .fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    public override var isFlipped: Bool { true }
    public override var isOpaque: Bool { true }
    public override var acceptsFirstResponder: Bool { false }
    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    public override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        model.ensureCursorVisible(visibleRows: visibleRows)
    }

    // MARK: Layout

    struct Column {
        let field: SortColumn?   // nil for Attr, which does not sort
        let title: String
        var x: CGFloat
        var width: CGFloat
        let alignment: NSTextAlignment
    }

    struct Layout {
        let driveBar: NSRect
        let downloadsButton: NSRect
        let homeButton: NSRect
        let rootButton: NSRect
        let pathBar: NSRect
        /// ▼ at the right end of the path bar: the directory hotlist (quick locations).
        let hotlistButton: NSRect
        let listFrame: NSRect   // white area with border, header included
        let header: NSRect
        let rows: NSRect
        let status: NSRect
        let columns: [Column]
    }

    var layoutInfo: Layout {
        let b = bounds
        let driveBar = NSRect(x: 0, y: 0, width: b.width, height: barHeight)
        let rootButton = NSRect(x: b.width - 24, y: 2, width: 22, height: barHeight - 4)
        let homeButton = rootButton.offsetBy(dx: -24, dy: 0)
        let downloadsButton = homeButton.offsetBy(dx: -24, dy: 0)
        let pathBar = NSRect(x: 0, y: driveBar.maxY + tabHeight, width: b.width, height: barHeight - 2)
        let hotlistButton = NSRect(x: b.width - 24, y: pathBar.minY, width: 24, height: pathBar.height)
        let status = NSRect(x: 0, y: b.height - barHeight, width: b.width, height: barHeight)
        let listFrame = NSRect(x: 0, y: pathBar.maxY + 2, width: b.width,
                               height: max(0, status.minY - pathBar.maxY - 2))
        let inner = listFrame.insetBy(dx: 1, dy: 1)
        let header = NSRect(x: inner.minX, y: inner.minY, width: inner.width, height: headerHeight)
        let rows = NSRect(x: inner.minX, y: header.maxY, width: inner.width,
                          height: max(0, inner.maxY - header.maxY))
        return Layout(driveBar: driveBar, downloadsButton: downloadsButton, homeButton: homeButton, rootButton: rootButton, pathBar: pathBar, hotlistButton: hotlistButton,
                      listFrame: listFrame, header: header, rows: rows, status: status,
                      columns: columns(x: inner.minX, width: inner.width))
    }

    private static func textWidth(_ s: String, _ font: NSFont) -> CGFloat {
        ceil((s as NSString).size(withAttributes: [.font: font]).width)
    }

    private static let fixedColumns: [(SortColumn?, String, CGFloat, NSTextAlignment)] = {
        let pad: CGFloat = 12
        return [
            (.ext, "Ext", textWidth("jpeg", PanelFont.regular) + pad, .left),
            (.size, "Size", textWidth("0.000.000.000", PanelFont.digits) + pad, .right),
            (.date, "Date", textWidth("00.00.00 00:00", PanelFont.digits) + pad, .left),
            (nil, "Attr", textWidth("-0000", PanelFont.digits) + pad, .left),
        ]
    }()

    /// The narrowest a panel gets (dragging the divider): Attr hidden, every other column at its
    /// smallest, with room for the icon and 8 characters of the name.
    static var minimumWidth: CGFloat {
        let name = 3 + 16 + 4 + textWidth("abcdefgh", PanelFont.regular) + 6
        let fixed = fixedColumns.map(\.2)
        return ceil(name + fixed[0] + minimumSizeWidth + shortDateWidth + 4)
    }

    /// Width at which the Date column has room for the time as well (in the format of Options → Formats).
    static var fullDateWidth: CGFloat { dateWidth(includeTime: true) }
    /// The Date column never gets narrower than a date without the time.
    static var shortDateWidth: CGFloat { dateWidth(includeTime: false) }
    private static var dateWidths: [String: CGFloat] = [:]

    /// The width of a date in the current format (digits are all one width, so any date measures it).
    static func dateWidth(includeTime: Bool) -> CGFloat {
        let f = EntryFormatter.shared
        let pattern = f.formats.datePattern(includeTime: includeTime)
        if let width = dateWidths[pattern] { return width }
        let sample = FileEntry(name: "", url: URL(fileURLWithPath: "/"), kind: .file, modified: Date(timeIntervalSince1970: 978_043_080))
        let width = textWidth(f.date(sample, includeTime: includeTime), PanelFont.digits) + 12
        dateWidths[pattern] = width
        return width
    }
    /// Size never gets narrower than its short form ("999,9 M"), which it switches to when bytes don't fit.
    static let minimumSizeWidth = textWidth("999,9 M", PanelFont.digits) + 12

    /// Widths of Name, Ext, Size, Date and Attr for a list `total` points wide.
    /// Name wants about a third of the panel; to make room, Size narrows first (down to its short form),
    /// then Date drops the time, then Attr is hidden (width 0). Date is never cut; Name takes what is left.
    static func columnWidths(total: CGFloat) -> (name: CGFloat, ext: CGFloat, size: CGFloat, date: CGFloat, attr: CGFloat) {
        let natural = Dictionary(uniqueKeysWithValues: fixedColumns.map { ($0.1, $0.2) })
        let ext = natural["Ext"]!
        var attr = natural["Attr"]!
        var size = natural["Size"]!
        var date = fullDateWidth
        let nameWanted = max(90, floor(total * 0.34))
        var shortfall = nameWanted - (total - ext - size - date - attr)
        if shortfall > 0 {
            let give = min(shortfall, size - minimumSizeWidth)
            size -= give
            shortfall -= give
        }
        if shortfall > 0 {
            shortfall -= date - shortDateWidth
            date = shortDateWidth
        }
        if shortfall > 0 {
            attr = 0
        }
        let name = max(0, total - ext - size - date - attr)
        return (name, ext, size, date, attr)
    }

    static let minimumColumnWidth: CGFloat = 24
    static let minimumNameWidth: CGFloat = 60
    /// Column widths dragged by the user (by title: Ext, Size, Date, Attr). Double-click a separator to forget one.
    var columnWidthOverrides: [String: CGFloat] = [:]
    private var columnResize: (title: String, startX: CGFloat, startWidth: CGFloat, growsLeft: Bool)?

    /// The header separator under `point`: the column left of it, and which column it resizes
    /// (the separator after Name resizes Ext, from the other side).
    func separator(at point: NSPoint) -> (title: String, grabbed: Column)? {
        let l = layoutInfo
        guard l.header.contains(point) else { return nil }
        for (i, col) in l.columns.enumerated() where i < l.columns.count - 1 {
            if abs(point.x - (col.x + col.width)) <= 3 {
                return (i == 0 ? l.columns[1].title : col.title, col)
            }
        }
        return nil
    }

    public override func resetCursorRects() {
        let l = layoutInfo
        for (i, col) in l.columns.enumerated() where i < l.columns.count - 1 {
            addCursorRect(NSRect(x: col.x + col.width - 3, y: l.header.minY, width: 6, height: l.header.height), cursor: .resizeLeftRight)
        }
    }

    /// Starts resizing, or with a double-click restores the default width.
    private func beginColumnResize(at point: NSPoint, clickCount: Int) -> Bool {
        guard let hit = separator(at: point) else { return false }
        if clickCount == 2 {
            columnWidthOverrides[hit.title] = nil
            columnResize = nil
            window?.invalidateCursorRects(for: self)
            return true
        }
        let current = layoutInfo.columns.first { $0.title == hit.title }?.width ?? Self.minimumColumnWidth
        columnResize = (hit.title, point.x, current, hit.grabbed.title == "Name")
        return true
    }

    private func continueColumnResize(to point: NSPoint) {
        guard let r = columnResize else { return }
        let delta = point.x - r.startX
        columnWidthOverrides[r.title] = max(Self.minimumColumnWidth, r.startWidth + (r.growsLeft ? -delta : delta))
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }

    private func columns(x: CGFloat, width: CGFloat) -> [Column] {
        let w = Self.columnWidths(total: width)
        var widths: [String: CGFloat] = ["Ext": w.ext, "Size": w.size, "Date": w.date, "Attr": w.attr]
        var nameWidth = w.name
        // Widths the user dragged; Name keeps at least Self.minimumNameWidth of what is left.
        for (title, wanted) in columnWidthOverrides {
            guard let current = widths[title], current > 0 else { continue }
            let room = nameWidth + current - Self.minimumNameWidth
            let new = max(Self.minimumColumnWidth, min(wanted, room))
            nameWidth += current - new
            widths[title] = new
        }
        var result = [Column(field: .name, title: "Name", x: x, width: nameWidth, alignment: .left)]
        var cursorX = x + nameWidth
        for (field, title, _, align) in Self.fixedColumns where widths[title]! > 0 {
            let width = floor(widths[title]!)
            result.append(Column(field: field, title: title, x: cursorX, width: width, alignment: align))
            cursorX += width
        }
        return result
    }

    public var visibleRows: Int {
        max(1, Int(layoutInfo.rows.height / rowHeight))
    }

    // MARK: Drawing

    public override func draw(_ dirtyRect: NSRect) {
        willDraw?()
        let l = layoutInfo
        palette.chrome.setFill()
        bounds.fill()
        drawDriveBar(l)
        drawPathBar(l)
        drawList(l)
        drawStatus(l)
    }

    private func drawDriveBar(_ l: Layout) {
        drawDriveLabel(in: l)
        drawDownloadsIcon(in: l.downloadsButton)
        for (rect, title) in [(l.homeButton, "~"), (l.rootButton, "\\")] {
            drawText(title, in: rect, color: palette.chromeText, font: PanelFont.regular, alignment: .center)
        }
    }

    private func drawDriveLabel(in l: Layout) {
        guard let (icon, text, color, font) = driveLabelContent() else { return }
        icon.draw(in: NSRect(x: 4, y: l.driveBar.midY - iconSize / 2, width: iconSize, height: iconSize),
                  from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        let x = 4 + iconSize + 6
        let textRect = NSRect(x: x, y: l.driveBar.minY, width: max(0, l.downloadsButton.minX - x - 4), height: barHeight)
        drawText(text, in: textRect, color: color, font: font)
    }

    private func driveLabelContent() -> (NSImage, String, NSColor, NSFont)? {
        if let remote = remote { return remoteDriveLabelContent(remote) }
        guard showsVolumeInfo else { return nil }
        let volume = volumeDetails()
        return (volume.icon, volume.text, palette.chromeText, PanelFont.regular)
    }

    private func remoteDriveLabelContent(_ remote: (status: String, address: String, insecure: Bool)) -> (NSImage, String, NSColor, NSFont) {
        (NSImage(named: NSImage.networkName) ?? NSImage(), remote.status,
         remoteStatusColor(insecure: remote.insecure), PanelFont.bold)
    }

    private func remoteStatusColor(insecure: Bool) -> NSColor {
        insecure ? .systemRed : palette.chromeText
    }

    private static var cachedDownloadsIcon: [String: NSImage] = [:]

    private func drawDownloadsIcon(in rect: NSRect) {
        let iconSize: CGFloat = 14
        let iconRect = NSRect(x: floor(rect.midX - iconSize / 2),
                              y: floor(rect.midY - iconSize / 2),
                              width: iconSize, height: iconSize)
        let colorKey = RGBColor(palette.chromeText).hex
        if let cached = Self.cachedDownloadsIcon[colorKey] {
            cached.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            return
        }
        let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)
        if let symbol = NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: "Downloads")?.withSymbolConfiguration(config) {
            let tinted = NSImage(size: NSSize(width: iconSize, height: iconSize), flipped: false) { r in
                symbol.draw(in: r)
                self.palette.chromeText.set()
                r.fill(using: .sourceAtop)
                return true
            }
            Self.cachedDownloadsIcon[colorKey] = tinted
            tinted.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        } else {
            drawText("↓", in: rect, color: palette.chromeText, font: PanelFont.bold, alignment: .center)
        }
    }

    private func drawPathBar(_ l: Layout) {
        let bg = isActive ? palette.activePathBackground : palette.inactivePathBackground
        let fg = isActive ? palette.activePathText : palette.inactivePathText
        bg.setFill()
        l.pathBar.fill()
        let textRect = NSRect(x: l.pathBar.minX + 6, y: l.pathBar.minY, width: max(0, l.hotlistButton.minX - l.pathBar.minX - 8),
                              height: l.pathBar.height)
        drawText(pathBarHeaderText(), in: textRect, color: fg, font: PanelFont.regular, truncation: .byTruncatingHead)
        drawText("▼", in: l.hotlistButton, color: fg, font: PanelFont.boldSmall, alignment: .center)
    }

    private func pathBarHeaderText() -> String {
        var header = basePathBarHeader()
        if let filter = model.quickFilter { header += "    [filter: \(filter)]" }
        if model.showsMarkedOnly { header += "    [selected only — Esc shows all]" }
        return header
    }

    private func basePathBarHeader() -> String {
        let standard = EntryFormatter.header(for: model.directory, mask: model.showFilter.maskString)
        if let remote = remote { return remote.address + standard }
        return model.virtualTitle.map { "[\($0)]   (.. returns to \(model.directory.path))" } ?? standard
    }

    private func drawList(_ l: Layout) {
        // 1 px frame in the theme's "Lines and borders" colour.
        palette.lines.setFill()
        l.listFrame.fill()
        palette.background.setFill()
        l.listFrame.insetBy(dx: 1, dy: 1).fill()

        drawColumnHeaders(l)

        let entries = model.entries
        let first = model.scrollTop
        let last = min(entries.count, first + visibleRows)
        guard first < last else { return }

        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: l.rows).addClip()
        for index in first..<last {
            drawRow(at: index, entry: entries[index], layout: l, first: first)
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawColumnHeaders(_ l: Layout) {
        palette.headerGradient.draw(in: l.header, angle: 90)
        palette.lines.setFill()
        NSRect(x: l.header.minX, y: l.header.maxY - 1, width: l.header.width, height: 1).fill()
        for (i, col) in l.columns.enumerated() {
            if i < l.columns.count - 1 {
                palette.lines.setFill()
                NSRect(x: col.x + col.width - 1, y: l.header.minY + 2, width: 1, height: headerHeight - 4).fill()
                palette.chromeLight.setFill()
                NSRect(x: col.x + col.width, y: l.header.minY + 2, width: 1, height: headerHeight - 4).fill()
            }
            var title = col.title
            if let field = col.field, field == model.sortOrder.column {
                title = (model.sortOrder.ascending ? "↑" : "↓") + title
            }
            let cell = NSRect(x: col.x + 5, y: l.header.minY, width: col.width - 10, height: headerHeight - 1)
            drawText(title, in: cell, color: palette.headerText, font: PanelFont.regular)
        }
    }

    private func drawRow(at index: Int, entry: FileEntry, layout l: Layout, first: Int) {
        let y = l.rows.minY + CGFloat(index - first) * rowHeight
        let rowRect = NSRect(x: l.rows.minX, y: y, width: l.rows.width, height: rowHeight)
        let isCursor = index == model.cursor
        let onBar = isCursor && isActive

        drawRowDecorations(at: index, rowRect: rowRect, onBar: onBar)
        if let status = comparison?[entry.name] { drawComparisonMark(status, rowRect: rowRect) }
        let color = rowTextColor(for: entry, onBar: onBar)
        drawRowColumns(for: entry, columns: l.columns, y: y, color: color)
        if isCursor && !isActive { drawInactiveCursorFrame(rowRect) }
    }

    private func drawRowColumns(for entry: FileEntry, columns: [Column], y: CGFloat, color: NSColor) {
        for col in columns { drawColumnCell(for: entry, column: col, y: y, color: color) }
    }

    /// Comparison colours (data colours, not states): green same, red newer, orange older, blue only here.
    static func comparisonColour(_ status: PanelComparison.Status) -> NSColor {
        switch status {
        case .same: return .systemGreen
        case .newer: return .systemRed
        case .older: return .systemOrange
        case .onlyHere: return .systemBlue
        }
    }

    private func drawComparisonMark(_ status: PanelComparison.Status, rowRect: NSRect) {
        Self.comparisonColour(status).setFill()
        NSRect(x: rowRect.minX, y: rowRect.minY + 1, width: 3, height: rowRect.height - 2).fill()
    }

    private func drawInactiveCursorFrame(_ rowRect: NSRect) {
        // Inactive panel: the cursor stays visible as a dotted frame in the cursor colour.
        palette.cursorBackground.setStroke()
        let path = NSBezierPath(rect: rowRect.insetBy(dx: 0.5, dy: 0.5))
        path.lineWidth = 1
        path.setLineDash([1, 2], count: 2, phase: 0)
        path.stroke()
    }

    private func drawRowDecorations(at index: Int, rowRect: NSRect, onBar: Bool) {
        drawRowBackground(at: index, rowRect: rowRect, onBar: onBar)
        drawRowOverlays(at: index, rowRect: rowRect)
    }

    /// The cursor bar, or every other row in the alternate colour.
    private func drawRowBackground(at index: Int, rowRect: NSRect, onBar: Bool) {
        if onBar {
            palette.cursorBackground.setFill()
            rowRect.fill()
        } else if index % 2 == 1 {
            palette.background2.setFill()
            rowRect.fill()
        }
    }

    /// The long right-click's filling bar and the frame of a drop target.
    private func drawRowOverlays(at index: Int, rowRect: NSRect) {
        if index == holdRow, holdProgress > 0 {
            palette.lines.withAlphaComponent(0.5).setFill()
            NSRect(x: rowRect.minX, y: rowRect.minY, width: rowRect.width * holdProgress, height: rowRect.height).fill()
        }
        if index == dropRow {
            palette.lines.setStroke()
            let frame = NSBezierPath(rect: rowRect.insetBy(dx: 1, dy: 1))
            frame.lineWidth = 2
            frame.stroke()
        }
    }

    private func rowTextColor(for entry: FileEntry, onBar: Bool) -> NSColor {
        if model.isMarked(entry) { return onBar ? palette.markOnCursorText : palette.markText }
        return unmarkedRowTextColor(for: entry, onBar: onBar)
    }

    private func unmarkedRowTextColor(for entry: FileEntry, onBar: Bool) -> NSColor {
        if onBar { return palette.cursorText }
        return entry.kind == .file ? palette.text : palette.directoryText
    }

    private func drawColumnCell(for entry: FileEntry, column col: Column, y: CGFloat, color: NSColor) {
        if let text = cellText(for: entry, column: col) {
            drawCell(text, col, y, color, col.field == .ext ? PanelFont.regular : PanelFont.digits)
            return
        }
        drawSpecialColumnCell(for: entry, column: col, y: y, color: color)
    }

    private func drawSpecialColumnCell(for entry: FileEntry, column col: Column, y: CGFloat, color: NSColor) {
        if col.field == .name { drawNameCell(for: entry, column: col, y: y, color: color, font: PanelFont.regular) }
        else if col.field == .size { drawSizeCell(for: entry, column: col, y: y, color: color, font: PanelFont.digits) }
    }

    private func cellText(for entry: FileEntry, column col: Column) -> String? {
        switch col.field {
        case .ext?: return EntryFormatter.visible(entry.displayExtension)
        case .date?: return formatter.date(entry, includeTime: col.width >= Self.fullDateWidth)
        case nil: return formatter.attributes(entry)
        default: return nil
        }
    }

    private func drawNameCell(for entry: FileEntry, column col: Column, y: CGFloat, color: NSColor, font: NSFont) {
        let icon = IconProvider.shared.icon(for: entry, tint: color)
        icon.draw(in: NSRect(x: col.x + 3, y: y + (rowHeight - iconSize) / 2, width: iconSize, height: iconSize),
                  from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        let textX = col.x + 3 + iconSize + 4
        drawText(formatter.name(entry, folderBrackets: display.showFolderBrackets),
                 in: NSRect(x: textX, y: y, width: col.x + col.width - textX - 4, height: rowHeight),
                 color: color, font: font)
    }

    private func drawSizeCell(for entry: FileEntry, column col: Column, y: CGFloat, color: NSColor, font: NSFont) {
        var sizeText = formattedSizeText(for: entry)
        if let bytes = entryByteCount(for: entry), Self.textWidth(sizeText, font) > col.width - 10 {
            sizeText = formatter.compact(bytes)
        }
        drawCell(sizeText, col, y, color, font)
    }

    private func entryByteCount(for entry: FileEntry) -> Int64? {
        entry.kind == .file ? entry.size : model.folderSize(for: entry)
    }

    private func formattedSizeText(for entry: FileEntry) -> String {
        if pendingSizes.contains(entry.name) && entry.kind == .directory { return "…" }
        return formatter.size(entry, folderSize: model.folderSize(for: entry))
    }

    private func drawCell(_ text: String, _ col: Column, _ y: CGFloat, _ color: NSColor, _ font: NSFont) {
        drawText(text, in: NSRect(x: col.x + 5, y: y, width: col.width - 10, height: rowHeight),
                 color: color, font: font, alignment: col.alignment)
    }

    private func drawStatus(_ l: Layout) {
        guard !isStatusCovered else { return }
        var text = busyText ?? model.errorMessage ?? cachedSummary()
        if busyText == nil, model.errorMessage == nil, let filter = model.showFilter.label { text = "[Show: \(filter)]  " + text }
        drawText(text, in: l.status.insetBy(dx: 4, dy: 0), color: palette.chromeText, font: PanelFont.regular)
    }

    /// The totals line is O(n) over all entries: it is rebuilt only when the panel's revision or the
    /// number formats change, not on every redraw (cursor moves redraw constantly).
    private var summaryCache: (model: ObjectIdentifier, formats: DisplayFormats, revision: Int, text: String)?

    func cachedSummary() -> String {
        let id = ObjectIdentifier(model), formatter = self.formatter
        if let c = summaryCache, c.model == id, c.formats == formatter.formats, c.revision == model.revision { return c.text }
        let text = formatter.summary(model.realEntries, selected: model.selectionTotals)
        summaryCache = (id, formatter.formats, model.revision, text)
        return text
    }

    private static let leftTruncatingTailStyle: NSParagraphStyle = {
        let s = NSMutableParagraphStyle()
        s.alignment = .left
        s.lineBreakMode = .byTruncatingTail
        return s.copy() as! NSParagraphStyle
    }()

    private static let rightTruncatingTailStyle: NSParagraphStyle = {
        let s = NSMutableParagraphStyle()
        s.alignment = .right
        s.lineBreakMode = .byTruncatingTail
        return s.copy() as! NSParagraphStyle
    }()

    private static let centerTruncatingTailStyle: NSParagraphStyle = {
        let s = NSMutableParagraphStyle()
        s.alignment = .center
        s.lineBreakMode = .byTruncatingTail
        return s.copy() as! NSParagraphStyle
    }()

    private static func sharedParagraphStyle(alignment: NSTextAlignment, truncation: NSLineBreakMode) -> NSParagraphStyle {
        if truncation == .byTruncatingTail {
            switch alignment {
            case .left: return leftTruncatingTailStyle
            case .right: return rightTruncatingTailStyle
            case .center: return centerTruncatingTailStyle
            default: break
            }
        }
        let s = NSMutableParagraphStyle()
        s.alignment = alignment
        s.lineBreakMode = truncation
        return s
    }

    private func drawText(_ text: String, in rect: NSRect, color: NSColor, font: NSFont,
                          alignment: NSTextAlignment = .left, truncation: NSLineBreakMode = .byTruncatingTail) {
        guard rect.width > 0, !text.isEmpty else { return }
        let style = Self.sharedParagraphStyle(alignment: alignment, truncation: truncation)
        let lineHeight = ceil(font.ascender - font.descender)
        let textRect = NSRect(x: rect.minX, y: rect.minY + floor((rect.height - lineHeight) / 2),
                              width: rect.width, height: lineHeight)
        (text as NSString).draw(in: textRect, withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }

    // MARK: Volume

    /// Forget the cached free space so the next redraw reads it again (e.g. on window refocus).
    public func invalidateVolumeInfo() {
        volumeCache = nil
    }

    /// Read once per directory change, not on every redraw.
    private func volumeDetails() -> (text: String, icon: NSImage) {
        let formatter = self.formatter
        if let cache = volumeCache, cache.directory == model.directory, cache.formats == formatter.formats { return (cache.text, cache.icon) }
        let text = VolumeInfo.read(for: model.directory).map(formatter.volume) ?? ""
        let root = (try? model.directory.resourceValues(forKeys: [.volumeURLKey]))?.volume?.path ?? "/"
        let icon = NSWorkspace.shared.icon(forFile: root)
        volumeCache = (model.directory, formatter.formats, text, icon)
        return (text, icon)
    }

    // MARK: Mouse

    private func row(at point: NSPoint) -> Int? {
        let rows = layoutInfo.rows
        guard rows.contains(point) else { return nil }
        let index = model.scrollTop + Int((point.y - rows.minY) / rowHeight)
        return index < model.entries.count ? index : nil
    }

    public override func mouseDown(with event: NSEvent) {
        // Control-click is the Mac's right click: select like a right click instead of a menu.
        if event.modifierFlags.contains(.control) { rightMouseDown(with: event); return }
        onActivate?()
        let point = convert(event.locationInWindow, from: nil)
        defer { needsDisplay = true }
        if handleChromeClick(at: point, layout: layoutInfo, event: event) { return }
        if let index = row(at: point) { handleRowMouseDown(at: index, point: point, event: event) }
    }

    private func handleRowMouseDown(at index: Int, point: NSPoint, event: NSEvent) {
        if event.modifierFlags.contains(.shift) {
            model.markRange(toRow: index, visibleRows: visibleRows)
            return
        }
        model.setCursor(index, visibleRows: visibleRows)
        if event.clickCount == 2 { onOpen?() } else { dragOrigin = (point, index) }
    }

    private func handleChromeClick(at point: NSPoint, layout l: Layout, event: NSEvent) -> Bool {
        if let navAction = chromeNavAction(at: point, layout: l) {
            if let nav = onNavigate { nav(navAction) }
            else { runFallbackNav(navAction) }
            return true
        }
        if l.hotlistButton.contains(point) { onHotlist?(); return true }
        if l.driveBar.contains(point) { onLocationMenu?(); return true }
        return handleBarOrHeaderClick(at: point, layout: l, event: event)
    }

    private func handleBarOrHeaderClick(at point: NSPoint, layout l: Layout, event: NSEvent) -> Bool {
        if l.pathBar.contains(point) {
            if event.clickCount == 2 { beginEditPath() }
            return true
        }
        guard l.header.contains(point) else { return false }
        handleHeaderClick(at: point, layout: l, clickCount: event.clickCount)
        return true
    }

    /// On a column border: resize it; on a column: sort by it (again: reverse).
    private func handleHeaderClick(at point: NSPoint, layout l: Layout, clickCount: Int) {
        guard !beginColumnResize(at: point, clickCount: clickCount) else { return }
        if let col = l.columns.first(where: { point.x >= $0.x && point.x < $0.x + $0.width }), let field = col.field {
            model.sort(by: field, visibleRows: visibleRows)
        }
    }

    private func chromeNavAction(at point: NSPoint, layout l: Layout) -> CommandAction? {
        if l.downloadsButton.contains(point) { return .goDownloads }
        if l.homeButton.contains(point) { return .goHome }
        if l.rootButton.contains(point) { return .goRoot }
        return nil
    }

    private func runFallbackNav(_ action: CommandAction) {
        if case .failed = fallbackNavResult(for: action) { NSSound.beep() }
    }

    private func fallbackNavResult(for action: CommandAction) -> PanelModel.OpenResult? {
        if action == .goRoot { model.goToRoot(visibleRows: visibleRows); return nil }
        if action == .goDownloads { return model.goDownloads(visibleRows: visibleRows) }
        return action == .goHome ? model.goHome(visibleRows: visibleRows) : nil
    }

    // MARK: Right-click selection

    /// true = the current right-drag marks rows, false = it unmarks them, nil = not decided yet.
    private var dragMarks: Bool?
    private var lastDragRow: Int?
    private var pendingRightSelectionRow: Int?

    public override func rightMouseDown(with event: NSEvent) {
        onActivate?()
        let point = convert(event.locationInWindow, from: nil)
        guard let index = row(at: point) else { return }
        model.setCursor(index, visibleRows: visibleRows)
        pendingRightSelectionRow = index
        startHold(row: index, at: point)
        needsDisplay = true
    }

    public override func rightMouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let row = pendingRightSelectionRow {
            pendingRightSelectionRow = nil
            beginRightSelection(atRow: row)
        }
        cancelHold()
        dragSelection(to: point)
    }

    // MARK: Long click: context menu

    /// Seconds the button is held on a row before its context menu is ready (Options → Operation).
    public var contextMenuHold: Double = 1
    /// The hold bar stays hidden this long (seconds), so a normal right-click never flashes it.
    public var contextMenuBarDelay: TimeInterval = 0.1
    /// Opens the context menu for the marked entries (or the row), at a point of this view.
    public var onContextMenu: ((NSPoint) -> Void)?
    /// The row being held and how full its bar is (0…1); nil when nothing is held.
    private(set) var holdRow: Int?
    private(set) var holdProgress: CGFloat = 0
    /// The bar is full: the menu opens immediately.
    private(set) var holdReady = false
    private var holdStart = Date()
    private var holdPoint = NSPoint.zero
    private var holdTimer: Timer?

    func startHold(row: Int, at point: NSPoint) {
        cancelHold()
        holdRow = row
        holdPoint = point
        holdStart = Date()
        holdReady = false
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.holdTick(now: Date()) }
        RunLoop.main.add(timer, forMode: .common)
        holdTimer = timer
    }

    /// Fills the bar (from `contextMenuBarDelay` until the hold time is up); when full, the menu
    /// shows immediately (not after release). A delay as long as the hold: no bar, just the menu.
    func holdTick(now: Date) {
        guard holdRow != nil, !holdReady else { return }
        let progress = Self.holdProgress(held: now.timeIntervalSince(holdStart), hold: contextMenuHold, delay: contextMenuBarDelay)
        if progress != holdProgress { needsDisplay = true }
        holdProgress = progress
        guard holdProgress >= 1 else { return }
        holdReady = true
        pendingRightSelectionRow = nil
        let point = holdPoint
        cancelHold()
        onContextMenu?(point)
    }

    /// How full the hold bar is: empty until `delay`, full at `hold` (a delay as long as the hold: no bar).
    static func holdProgress(held: TimeInterval, hold rawHold: TimeInterval, delay rawDelay: TimeInterval) -> CGFloat {
        let hold = max(0.05, rawHold), delay = max(0, rawDelay)
        if held >= hold { return 1 }
        return delay >= hold ? 0 : CGFloat(max(0, held - delay) / (hold - delay))
    }

    func cancelHold() {
        holdTimer?.invalidate()
        holdTimer = nil
        if holdRow != nil { needsDisplay = true }
        holdRow = nil
        holdProgress = 0
    }

    public override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if columnResize != nil { return continueColumnResize(to: point) }
        // Control-drag continues a control-click selection.
        if lastDragRow != nil { cancelHold(); return dragSelection(to: point) }
        if holdRow != nil, movedEnough(from: holdPoint, to: point) { cancelHold() }
        // Otherwise dragging a row drags its files (once the mouse has moved a few points).
        startFileDragIfReady(at: point, event: event)
    }

    private func startFileDragIfReady(at point: NSPoint, event: NSEvent) {
        guard let origin = dragOrigin, movedEnough(from: origin.point, to: point) else { return }
        dragOrigin = nil
        let entries = draggedEntries(forRow: origin.row)
        guard !entries.isEmpty else { return }
        draggedEntries = entries
        Modal.drag(draggingItems(for: entries, from: origin.row), event: event, source: self)
    }

    private func movedEnough(from a: NSPoint, to b: NSPoint) -> Bool {
        hypot(b.x - a.x, b.y - a.y) > 4
    }

    public override func rightMouseUp(with event: NSEvent) {
        if let row = pendingRightSelectionRow {
            pendingRightSelectionRow = nil
            beginRightSelection(atRow: row)
        }
        endRightSelection()
        cancelHold()
    }

    public override func mouseUp(with event: NSEvent) {
        columnResize = nil
        dragOrigin = nil
        if lastDragRow != nil { endRightSelection() }
        cancelHold()
    }

    // MARK: Drag and drop

    /// Rows dragged between panels carry this type (plus file URLs for other apps, for local files).
    static let entryDragType = NSPasteboard.PasteboardType("com.classiccommander.panel-entry")
    /// Where a left click on a row happened, until the mouse is released or a drag starts.
    private var dragOrigin: (point: NSPoint, row: Int)?
    /// The entries of the drag in progress from this panel.
    private(set) var draggedEntries: [FileEntry] = []

    /// A marked row drags every marked entry; any other row drags only itself. ".." never drags.
    func draggedEntries(forRow row: Int) -> [FileEntry] {
        guard model.entries.indices.contains(row), model.entries[row].kind != .parent else { return [] }
        let entry = model.entries[row]
        return model.marked.contains(entry.name) ? model.operationTargets : [entry]
    }

    /// One dragging item per entry, shown as its icon and name stacked under the mouse.
    func draggingItems(for entries: [FileEntry], from row: Int) -> [NSDraggingItem] {
        let rows = layoutInfo.rows
        let top = rows.minY + CGFloat(row - model.scrollTop) * rowHeight
        return entries.enumerated().map { i, entry in
            let item = NSPasteboardItem()
            item.setString(entry.name, forType: Self.entryDragType)
            if !model.isRemote { item.setString(entry.url.absoluteString, forType: .fileURL) }
            let dragging = NSDraggingItem(pasteboardWriter: item)
            let frame = NSRect(x: rows.minX, y: top + CGFloat(min(i, 4)) * 3, width: min(rows.width, 320), height: rowHeight)
            dragging.setDraggingFrame(frame, contents: dragImage(for: entry, size: frame.size))
            return dragging
        }
    }

    private func dragImage(for entry: FileEntry, size: NSSize) -> NSImage {
        let icon = IconProvider.shared.icon(for: entry, tint: palette.text)
        let name = EntryFormatter.visible(entry.name) as NSString
        return NSImage(size: size, flipped: false) { rect in
            icon.draw(in: NSRect(x: 2, y: (rect.height - 16) / 2, width: 16, height: 16))
            name.draw(at: NSPoint(x: 22, y: (rect.height - 16) / 2),
                      withAttributes: [.font: PanelFont.regular, .foregroundColor: NSColor.labelColor])
            return true
        }
    }

    /// ⇧ or ⌘ held: move (as with 6); otherwise copy (as with 5).
    static func dropOperation(for flags: NSEvent.ModifierFlags) -> NSDragOperation {
        flags.contains(.shift) || flags.contains(.command) ? .move : .copy
    }

    /// The folder row under the mouse while files are dragged over this panel (drawn framed).
    private(set) var dropRow: Int? { didSet { if dropRow != oldValue { needsDisplay = true } } }

    /// What dropping here would do: the files, where they come from and the folder they go into.
    /// nil when the drop isn't possible (a panel onto itself outside a folder row, a search result list, …).
    func dropTarget(_ info: NSDraggingInfo, move: Bool) -> PanelDrop? {
        guard model.virtualTitle == nil else { return nil }
        let source = info.draggingSource as? PanelView
        let entries = droppedEntries(from: info, source: source)
        guard !entries.isEmpty else { return nil }
        // A folder row under the mouse (not one of the dragged folders) is the target; ".." is the parent.
        let folderRow = droppedFolderRow(at: info.draggingLocation, source: source, entries: entries)
        return makePanelDrop(entries: entries, source: source, folderRow: folderRow, move: move)
    }

    private func makePanelDrop(entries: [FileEntry], source: PanelView?, folderRow: Int?, move: Bool) -> PanelDrop? {
        if source === self && folderRow == nil { return nil }
        let folder = folderRow.map { model.entries[$0].url } ?? model.directory
        return PanelDrop(entries: entries, source: source, target: self, folder: folder, folderRow: folderRow, move: move)
    }

    private func droppedEntries(from info: NSDraggingInfo, source: PanelView?) -> [FileEntry] {
        if let source = source { return source.draggedEntries }
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.compactMap(Self.droppedEntry)
    }

    private func droppedFolderRow(at windowPoint: NSPoint, source: PanelView?, entries: [FileEntry]) -> Int? {
        guard let row = row(at: convert(windowPoint, from: nil)), model.entries[row].kind != .file,
              !(source === self && entries.contains { $0.name == model.entries[row].name }) else {
            return nil
        }
        return row
    }

    /// A file dropped from Finder or another app (Finder passes file reference URLs: resolved to paths).
    static func droppedEntry(_ url: URL) -> FileEntry? {
        guard let file = (url as NSURL).filePathURL?.standardizedFileURL else { return nil }
        let values = try? file.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
        let isFolder = values?.isDirectory == true
        return FileEntry(name: file.lastPathComponent, url: file, kind: isFolder ? .directory : .file,
                         size: values?.fileSize.map(Int64.init))
    }

    public override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }

    public override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        let operation = Self.dropOperation(for: NSEvent.modifierFlags)
        let target = dropTarget(sender, move: operation == .move)
        dropRow = target?.folderRow
        return target == nil ? [] : operation
    }

    public override func draggingExited(_ sender: NSDraggingInfo?) { dropRow = nil }

    public override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropRow = nil
        guard let drop = dropTarget(sender, move: Self.dropOperation(for: NSEvent.modifierFlags) == .move) else { return false }
        onDrop?(drop)
        return true
    }

    /// Right click on a row: toggle its mark; the result decides what a following drag does.
    func beginRightSelection(atRow index: Int) {
        dragMarks = nil
        lastDragRow = index
        model.setCursor(index, visibleRows: visibleRows)
        applyDragMark(to: index)
        needsDisplay = true
    }

    /// Drag to a row: every row between the last one and this one gets the same treatment.
    func continueRightSelection(toRow index: Int) {
        guard let last = lastDragRow, index != last else { return }
        let step = index > last ? 1 : -1
        var i = last + step
        while true {
            applyDragMark(to: i)
            if i == index { break }
            i += step
        }
        lastDragRow = index
        model.setCursor(index, visibleRows: visibleRows)
        needsDisplay = true
    }

    func endRightSelection() {
        dragMarks = nil
        lastDragRow = nil
    }

    private func applyDragMark(to index: Int) {
        guard model.entries.indices.contains(index), model.entries[index].kind != .parent else { return }
        if dragMarks == nil {
            dragMarks = !model.isMarked(model.entries[index])
        }
        model.setMark(dragMarks!, at: index)
    }

    /// Maps a drag point to a row; beyond the top or bottom of the list it scrolls one row.
    private func dragSelection(to point: NSPoint) {
        guard lastDragRow != nil, !model.entries.isEmpty else { return }
        let rows = layoutInfo.rows
        let index: Int
        if point.y < rows.minY {
            model.scroll(by: -1, visibleRows: visibleRows)
            index = model.scrollTop
        } else if point.y >= rows.maxY {
            model.scroll(by: 1, visibleRows: visibleRows)
            index = min(model.entries.count - 1, model.scrollTop + visibleRows - 1)
        } else {
            index = min(model.entries.count - 1, model.scrollTop + Int((point.y - rows.minY) / rowHeight))
        }
        continueRightSelection(toRow: index)
    }

    public override func scrollWheel(with event: NSEvent) {
        let rows: Int
        if event.hasPreciseScrollingDeltas {
            scrollRemainder += event.scrollingDeltaY / rowHeight
            rows = Int(scrollRemainder)
            scrollRemainder -= CGFloat(rows)
        } else {
            rows = event.scrollingDeltaY > 0 ? 3 : (event.scrollingDeltaY < 0 ? -3 : 0)
        }
        guard rows != 0 else { return }
        model.scroll(by: -rows, visibleRows: visibleRows)
        needsDisplay = true
    }
}

extension PanelView: NSDraggingSource {
    /// Inside the app: copy or move to a panel. Other apps decide as they do for Finder's own drags
    /// (Finder moves on the same disk, copies to another one, ⌥ copies, ⌘ moves; the Trash deletes).
    /// Files on a server only drag to the other panel.
    public func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        switch context {
        case .withinApplication: return [.copy, .move]
        default: return model.isRemote ? [] : [.copy, .move, .generic, .delete]
        }
    }

    /// Files moved or deleted by another app are gone from this folder: read it again.
    public func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        draggedEntries = []
        if !operation.isDisjoint(with: [.move, .generic, .delete]) { onFilesChanged?() }
    }
}

/// Files dropped onto a panel.
public struct PanelDrop {
    public let entries: [FileEntry]
    /// The panel they were dragged from; nil for Finder and other apps.
    public weak var source: PanelView?
    public weak var target: PanelView?
    /// The folder they go into.
    public let folder: URL
    /// The folder row of `target` they were dropped on (nil = the panel's own folder).
    public let folderRow: Int?
    public let move: Bool
}

// MARK: - ⇧6 Rename in place

extension PanelView {
    /// Where the name of the row under the cursor is drawn.
    var cursorNameRect: NSRect? {
        let l = layoutInfo
        guard let name = l.columns.first, model.entries.indices.contains(model.cursor) else { return nil }
        let y = l.rows.minY + CGFloat(model.cursor - model.scrollTop) * 19
        let x = name.x + 3 + 16 + 2
        return NSRect(x: x, y: y - 1, width: max(60, name.x + name.width - x - 2), height: 21)
    }

    /// Puts an editable copy of the name over the cursor row. `done` gets the new name, or nil
    /// for Esc / clicking elsewhere.
    func beginRename(selectingExtension: Bool, done: @escaping (String?) -> Void) {
        guard let entry = model.currentEntry, let rect = cursorNameRect else { return done(nil) }
        renameField?.finish(nil)
        let field = RenameField(frame: rect)
        field.stringValue = entry.name
        field.font = PanelFont.regular
        field.onDone = { [weak self, weak field] name in
            field?.removeFromSuperview()
            self?.renameField = nil
            done(name)
        }
        addSubview(field)
        renameField = field
        window?.makeFirstResponder(field)
        // The name without its extension, like Finder (or everything, per Options).
        let ext = (entry.name as NSString).pathExtension
        let length = selectingExtension || ext.isEmpty || entry.kind != .file
            ? (entry.name as NSString).length : (entry.name as NSString).length - (ext as NSString).length - 1
        field.currentEditor()?.selectedRange = NSRange(location: 0, length: max(0, length))
    }

    // MARK: Path editing

    /// Double-clicking on the path bar puts an in-place text field over it to type a path.
    public func beginEditPath() {
        pathField?.finish(nil)
        let l = layoutInfo
        let rect = NSRect(x: l.pathBar.minX + 2,
                          y: l.pathBar.minY,
                          width: max(100, l.hotlistButton.minX - l.pathBar.minX - 4),
                          height: l.pathBar.height)
        let field = PathField(frame: rect)
        field.stringValue = editablePathText()
        field.onDone = { [weak self, weak field] newPath in
            self?.finishEditingPath(field: field, newPath: newPath)
        }
        addSubview(field)
        pathField = field
        window?.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }

    private func editablePathText() -> String {
        let header = EntryFormatter.header(for: model.directory, mask: model.showFilter.maskString)
        if let remote = remote { return remote.address + header }
        return model.virtualTitle != nil ? "" : header
    }

    private func finishEditingPath(field: PathField?, newPath: String?) {
        field?.removeFromSuperview()
        pathField = nil
        needsDisplay = true
        if let newPath = newPath { commitPath(newPath) }
    }

    /// Parses typed path text into (directory, optional mask).
    /// By default the mask is always *.* unless otherwise specified.
    public static func parsePathAndMask(_ text: String, currentDirectory: String) -> (directory: String, mask: String?) {
        let trimmed = normalizePathInput(text)
        guard !trimmed.isEmpty else { return (currentDirectory, nil) }
        if trimmed.contains("*") || trimmed.contains("?") {
            return parseWildcardPath(trimmed, currentDirectory: currentDirectory)
        }
        return (resolveDirectory(trimmed, currentDirectory: currentDirectory), nil)
    }

    private static func parseWildcardPath(_ trimmed: String, currentDirectory: String) -> (String, String?) {
        guard let lastSlash = trimmed.range(of: "/", options: .backwards) else { return (currentDirectory, trimmed) }
        let dirPart = String(trimmed[..<lastSlash.lowerBound])
        let maskPart = String(trimmed[lastSlash.upperBound...])
        let resolvedDir = resolveDirectory(dirPart.isEmpty ? "/" : dirPart, currentDirectory: currentDirectory)
        return (resolvedDir, maskPart.isEmpty ? "*.*" : maskPart)
    }

    private static func normalizePathInput(_ text: String) -> String {
        let trimmed = stripSurroundingQuotes(text.trimmingCharacters(in: .whitespacesAndNewlines))
        if trimmed == "\\" { return "/" }
        if trimmed.contains("\\") && !trimmed.contains("/") {
            return trimmed.replacingOccurrences(of: "\\", with: "/")
        }
        return trimmed
    }

    private static func stripSurroundingQuotes(_ s: String) -> String {
        let quoted = (s.hasPrefix("\"") && s.hasSuffix("\"")) || (s.hasPrefix("'") && s.hasSuffix("'"))
        return quoted ? String(s.dropFirst().dropLast()) : s
    }

    private static func resolveDirectory(_ dir: String, currentDirectory: String) -> String {
        let expanded = (dir as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") {
            return URL(fileURLWithPath: expanded).standardized.path
        }
        let base = URL(fileURLWithPath: currentDirectory)
        return URL(fileURLWithPath: expanded, relativeTo: base).standardized.path
    }

    public func commitPath(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if let onNavigateToPath = onNavigateToPath, onNavigateToPath(trimmed) {
            needsDisplay = true
            return
        }

        let (dirStr, mask) = Self.parsePathAndMask(trimmed, currentDirectory: model.directory.path)
        let expandedDir = (dirStr as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expandedDir).standardized

        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) {
            navigateLocalCommittedPath(url, isDir: isDir.boolValue, mask: mask)
        } else {
            NSSound.beep()
            onShowHint?("“\(trimmed)” not found")
        }
        needsDisplay = true
    }

    private func navigateLocalCommittedPath(_ url: URL, isDir: Bool, mask: String?) {
        if isDir {
            model.setShowFilter(Self.showFilter(forMask: mask), visibleRows: visibleRows)
            if case .failed = model.go(to: url, visibleRows: visibleRows) { NSSound.beep() }
            else { invalidateVolumeInfo() }
        } else {
            model.setShowFilter(.all, visibleRows: visibleRows)
            model.go(to: url.deletingLastPathComponent(), visibleRows: visibleRows)
            model.focus(name: url.lastPathComponent, visibleRows: visibleRows)
            invalidateVolumeInfo()
        }
    }

    private static func showFilter(forMask mask: String?) -> PanelShowFilter {
        guard let mask = mask, mask != "*.*", mask != "*" else { return .all }
        return .mask(mask)
    }
}

/// The in-place path editor: Return navigates, Esc (or leaving it) cancels.
final class PathField: NSTextField, NSTextFieldDelegate {
    var onDone: ((String?) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        delegate = self
        focusRingType = .none
        lineBreakMode = .byClipping
        cell?.isScrollable = true
        font = PanelFont.regular
        drawsBackground = true
        backgroundColor = .textBackgroundColor
        textColor = .textColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func finish(_ path: String?) {
        guard let done = onDone else { return }
        onDone = nil
        done(path)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            finish(stringValue)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            finish(nil)
            return true
        default:
            return false
        }
    }

    func controlTextDidEndEditing(_ obj: Notification) { finish(nil) }
}

/// The in-place name editor: Return commits, Esc (or leaving it) cancels.
final class RenameField: NSTextField, NSTextFieldDelegate {
    var onDone: ((String?) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        delegate = self
        focusRingType = .exterior
        lineBreakMode = .byClipping
        cell?.isScrollable = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Ends editing once: with the new name, or nil to cancel.
    func finish(_ name: String?) {
        guard let done = onDone else { return }
        onDone = nil
        done(name)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            finish(stringValue)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            finish(nil)
            return true
        default:
            return false
        }
    }

    /// Clicking elsewhere (or another window) cancels, as Esc does.
    func controlTextDidEndEditing(_ obj: Notification) { finish(nil) }
}
