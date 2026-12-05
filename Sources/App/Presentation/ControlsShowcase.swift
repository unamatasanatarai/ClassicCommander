import AppKit

/// Every control ClassicCommander uses, in every state: the UI Debug Palette's "All controls"
/// window and the design-system screenshot. Three sections: form controls, lists and menus, and
/// the main window's file panels and bars. The window shows one section per tab (side by side
/// they don't fit on a laptop screen); the screenshot has them side by side.
enum ControlsShowcase {
    static let title = AppWindows.title("All Controls")

    /// The sections, in order: a tab each.
    /// The form controls are split in two (fields to dates, then the rest), each a screen high.
    static func sections(theme: Theme) -> [(title: String, view: NSView)] {
        let rows = formRows()
        let split = rows.firstIndex { ($0.first as? NSTextField)?.stringValue == "Colour:" } ?? rows.count
        return [("Form controls", column("Form controls", formGrid(Array(rows[..<split])))),
                ("More form controls", column("More form controls", formGrid(Array(rows[split...])))),
                ("Lists & menus", listColumn()), ("File panels & bars", panelColumn(theme: theme))]
    }

    /// The whole showcase, for a window's content: a tab per section, or (`tabbed` false) side by side.
    static func content(theme: Theme = .standard, tabbed: Bool = true) -> NSView {
        let m = AppWindows.Layout.margin
        guard tabbed else {
            let columns = NSStackView(views: [formColumn(), listColumn(), panelColumn(theme: theme)])
            columns.alignment = .top
            columns.spacing = 28
            columns.edgeInsets = NSEdgeInsets(top: m, left: m, bottom: m, right: m)
            return columns
        }
        let tabs = SquareTabView()
        tabs.drawsBackground = false
        tabs.tabViewBorderType = .none
        var size = NSSize.zero
        for (title, view) in sections(theme: theme) {
            // Styled first: the styling pass makes boxes 21 points, which makes sections taller.
            AppWindows.styleButtons(in: view)
            let fit = view.fittingSize
            size = NSSize(width: max(size.width, fit.width), height: max(size.height, fit.height))
            let page = NSView()
            view.translatesAutoresizingMaskIntoConstraints = false
            page.addSubview(view)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: page.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: page.trailingAnchor),   // the table gets the width it had side by side
                view.topAnchor.constraint(equalTo: page.topAnchor),
            ])
            let item = NSTabViewItem(identifier: title)
            item.label = title
            item.view = page
            tabs.addTabViewItem(item)
        }
        let root = NSView()
        tabs.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(tabs)
        NSLayoutConstraint.activate([
            tabs.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: m),
            tabs.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -m),
            tabs.topAnchor.constraint(equalTo: root.topAnchor, constant: m),
            tabs.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -m),
            tabs.widthAnchor.constraint(equalToConstant: ceil(size.width)),
            tabs.heightAnchor.constraint(equalToConstant: ceil(size.height) + SquareTabView.stripHeight + SquareTabView.stripGap),
        ])
        return root
    }

    // MARK: - Form controls

    /// Fields, selects, buttons, toggles, numbers, dates, colours, progress, labels, tabs and boxes.
    static func formColumn() -> NSView {
        column("Form controls", formGrid(formRows()))
    }

    static func formRows() -> [[NSView]] { UIGallery.showcaseRows() + extraFormRows() }

    /// Labels right-aligned to their controls, tall controls' labels level with their first line.
    static func formGrid(_ rows: [[NSView]]) -> NSGridView {
        let grid = NSGridView(views: rows)
        grid.rowSpacing = 10
        grid.columnSpacing = 10
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        for (index, row) in rows.enumerated() {
            guard let label = row.first, let control = row.last else { continue }
            if control is NSScrollView || control is NSTabView || control is NSBox && (control as? NSBox)?.boxType != .separator {
                // A tall control: its label level with its first line of text.
                grid.row(at: index).rowAlignment = .none
                grid.row(at: index).yPlacement = .top
                let firstLine: CGFloat = control is NSScrollView ? SquareControls.fieldBaseline(for: nil) : control is NSTabView ? 17 : 13
                grid.cell(for: label)?.yPlacement = .none
                label.firstBaselineAnchor.constraint(equalTo: control.topAnchor, constant: firstLine).isActive = true
            } else if Self.centredRows.contains((label as? NSTextField)?.stringValue ?? "") {
                // No text to line up with (a colour, a progress bar, a key, a line): centred on the label.
                grid.row(at: index).rowAlignment = .none
                grid.row(at: index).yPlacement = .center
            }
        }
        return grid
    }

    /// Rows with no text to line up with (a colour, bars, a key, a line, icons): centred on their label.
    static let centredRows: Set<String> = ["Colour:", "Progress:", "Shortcut:", "Separator:", "Icon buttons:"]

    static func extraFormRows() -> [[NSView]] {
        let label = { (s: String) in NSTextField(labelWithString: s) }
        func button(_ title: String, enabled: Bool = true, isActive: Bool = false, pressed: Bool = false) -> NSButton {
            let b = NSButton(title: title, target: nil, action: nil)
            b.bezelStyle = .rounded
            b.isEnabled = enabled
            if isActive { (b.cell as? SquareButtonCell)?.showsAsActive = true }
            if pressed { b.highlight(true) }
            return b
        }
        let picker = button(">>")
        picker.widthAnchor.constraint(equalToConstant: 40).isActive = true
        picker.toolTip = "Choose the folder"
        func toggle(_ title: String, on: Bool, enabled: Bool = true, colour: NSColor = .labelColor) -> NSButton {
            let b = NSButton(title: title, target: nil, action: nil)
            b.setButtonType(.pushOnPushOff)
            b.bezelStyle = .rounded
            b.state = on ? .on : .off
            b.isEnabled = enabled
            if title.count == 1 {
                let font = NSFont.boldSystemFont(ofSize: 15)
                b.attributedTitle = NSAttributedString(string: title, attributes: [
                    .foregroundColor: colour, .font: font, .baselineOffset: SyncWindowController.inkCentringOffset(title, font: font),
                ])
                b.widthAnchor.constraint(equalToConstant: 34).isActive = true
            }
            return b
        }
        func icon(_ symbol: String, enabled: Bool = true) -> NSButton {
            let b = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: symbol) ?? NSImage(), target: nil, action: nil)
            b.bezelStyle = .rounded
            b.imagePosition = .imageOnly
            b.isEnabled = enabled
            b.widthAnchor.constraint(equalToConstant: 32).isActive = true
            return b
        }
        func borderlessIcon(_ symbol: String) -> NSButton {
            let b = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: symbol) ?? NSImage(), target: nil, action: nil)
            b.isBordered = false
            b.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 16, weight: .regular)
            return b
        }
        let bar = NSProgressIndicator()
        bar.isIndeterminate = false
        bar.doubleValue = 40
        bar.widthAnchor.constraint(equalToConstant: 110).isActive = true
        let busy = NSProgressIndicator()
        busy.isIndeterminate = true
        busy.widthAnchor.constraint(equalToConstant: 110).isActive = true
        let spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .small
        let heading = NSTextField(labelWithString: "Heading")
        heading.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        let secondary = NSTextField(labelWithString: "Secondary")
        secondary.textColor = .secondaryLabelColor
        let error = NSTextField(labelWithString: "Error text")
        error.textColor = AppWindows.errorText
        let badge = NSTextField(labelWithString: "")
        let dot = NSMutableAttributedString(string: "● ", attributes: [.foregroundColor: NSColor.systemOrange])
        dot.append(NSAttributedString(string: "Finished (3 failed)", attributes: [.foregroundColor: NSColor.labelColor]))
        badge.attributedStringValue = dot
        let tabs = SquareTabView()
        for (title, text) in [("General", "The first page"), ("Advanced", "")] {
            let item = NSTabViewItem(identifier: title)
            item.label = title
            item.view = NSStackView(views: [NSTextField(labelWithString: text)])
            tabs.addTabViewItem(item)
        }
        tabs.widthAnchor.constraint(equalToConstant: 310).isActive = true
        tabs.heightAnchor.constraint(equalToConstant: 70).isActive = true
        let box = NSBox()
        box.title = "Titled box"
        let boxed = NSTextField(labelWithString: "Grouped options")
        boxed.translatesAutoresizingMaskIntoConstraints = false
        box.contentView?.addSubview(boxed)
        if let inside = box.contentView {
            NSLayoutConstraint.activate([
                boxed.leadingAnchor.constraint(equalTo: inside.leadingAnchor, constant: 8),
                boxed.topAnchor.constraint(equalTo: inside.topAnchor, constant: 8),
                boxed.bottomAnchor.constraint(equalTo: inside.bottomAnchor, constant: -8),
            ])
        }
        box.widthAnchor.constraint(equalToConstant: 310).isActive = true
        let separator = NSBox()
        separator.boxType = .separator
        separator.widthAnchor.constraint(equalToConstant: 310).isActive = true
        let pill = KeyPillView(action: .parentFolder, combo: KeyCombo(KeyCode.up, [.command])) { _, _ in }
        return [
            [label("More buttons:"), row(button("Pressed", pressed: true), button("Active", enabled: false, isActive: true), picker)],
            [label("Icon buttons:"), row(icon("arrow.clockwise"), icon("xmark"), icon("trash", enabled: false),
                                         borderlessIcon("arrow.clockwise.circle.fill"), borderlessIcon("xmark.circle.fill"))],
            [label("Toggles:"), row(toggle("→", on: true, colour: .systemGreen), toggle("=", on: false), toggle("≠", on: true, colour: .systemRed),
                                    toggle("duplicates", on: true), toggle("singles", on: false), toggle("off", on: false, enabled: false))],
            [label("Progress:"), row(bar, busy, spinner)],
            [label("Labels:"), row(heading, NSTextField(labelWithString: "Plain"), secondary, error, badge)],
            [label("Shortcut:"), row(pill)],
            [label("Tabs:"), tabs],
            [label("Box:"), box],
            [label("Separator:"), separator],
        ]
    }

    // MARK: - Lists and menus

    /// A sortable table with a selection, an outline with folders, the Options page list, queue jobs
    /// and our menu with every kind of item.
    static func listColumn() -> NSView {
        let table = ShowcaseTable()
        let outline = ShowcaseOutline()
        let pages = OptionsPageList(pages: ["General", "Panels", "Appearance", "Shortcuts"])
        pages.select(1)
        pages.widthAnchor.constraint(equalToConstant: 170).isActive = true
        pages.heightAnchor.constraint(equalToConstant: 124).isActive = true
        let lists = NSStackView(views: [outline.scroll, pages])
        lists.alignment = .top
        let running = QueueJobCell(title: "Copy 7 folders → /Volumes/Backup", status: "Copying 45 %", failed: false,
                                   speed: "12.4 MB/s · 0:42", bytes: "1.2 GB of 2.7 GB", progress: 0.45, onCancel: {})
        let failed = QueueJobCell(title: "Upload site → ftp.example.com", status: "Finished, 3 failed", failed: true,
                                  speed: "", bytes: "4.1 MB of 4.3 MB", progress: 1, onRetry: {})
        for cell in [running, failed] {
            cell.widthAnchor.constraint(equalToConstant: 330).isActive = true
            cell.heightAnchor.constraint(equalToConstant: 64).isActive = true
        }
        let stack = NSStackView(views: [caption("Table: sorted, selected, alternating rows, status icons"), table.scroll,
                                        caption("Outline and page list"), lists,
                                        caption("Queue jobs: running, failed"), running, failed,
                                        caption("Menu: item, highlighted, disabled, ticked, shortcut, submenu"), menuSample()])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        return column("Lists & menus", stack)
    }

    /// Our square menu (`HeldMenuView`, as every menu the app opens), drawn in place.
    static func menuSample() -> NSView {
        let open = NSMenuItem(title: "Open", action: #selector(NSText.copy(_:)), keyEquivalent: "")
        let highlighted = NSMenuItem(title: "Highlighted", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        highlighted.keyEquivalentModifierMask = .command
        let disabled = NSMenuItem(title: "Disabled", action: nil, keyEquivalent: "")
        disabled.isEnabled = false
        let ticked = NSMenuItem(title: "Ticked", action: #selector(NSText.copy(_:)), keyEquivalent: "")
        ticked.state = .on
        let more = NSMenuItem(title: "Open With", action: nil, keyEquivalent: "")
        more.submenu = NSMenu(title: "Open With")
        let items = [open, highlighted, disabled, .separator(), ticked, more]
        let menu = HeldMenuView(items: items, minWidth: 220)
        menu.highlighted = 1
        menu.wantsLayer = true
        menu.layer?.borderWidth = 1
        menu.layer?.borderColor = SquareControls.border.cgColor
        menu.layer?.backgroundColor = AppWindows.Palette.card.cgColor
        menu.widthAnchor.constraint(equalToConstant: menu.frame.width).isActive = true
        menu.heightAnchor.constraint(equalToConstant: menu.frame.height).isActive = true
        return menu
    }

    // MARK: - File panels and bars

    /// The main window's own views: tab bars, an active and an inactive file panel (cursor, marks,
    /// folders, links, hidden files), the command line idle and running, and the function-key bar.
    static func panelColumn(theme: Theme) -> NSView {
        func panel(active: Bool) -> NSView {
            let model = PanelModel(directory: URL(fileURLWithPath: "/Users/me/Projects"), lister: ShowcaseLister())
            model.setMarks(["README.md", "Package.swift"])
            model.setCursor(active ? 3 : 1, visibleRows: 10)
            let view = PanelView(model: model)
            view.theme = theme
            view.isActive = active
            let tabs = TabBarView()
            // Folders every Mac has: a saved tab whose folder is missing falls back to "/".
            tabs.tabs = PanelTabs(saved: ["/Applications", "/Library", "/System"], active: active ? 0 : 1,
                                  fallback: URL(fileURLWithPath: "/"))
            tabs.theme = theme
            tabs.isActive = active
            tabs.heightAnchor.constraint(equalToConstant: TabBarView.height).isActive = true
            view.heightAnchor.constraint(equalToConstant: 300).isActive = true
            let stack = NSStackView(views: [tabs, view])
            stack.orientation = .vertical
            stack.spacing = 0
            for v in [tabs, view] { v.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
            stack.widthAnchor.constraint(equalToConstant: 320).isActive = true
            return stack
        }
        let panels = NSStackView(views: [panel(active: true), panel(active: false)])
        panels.spacing = 4
        panels.alignment = .top
        func commandLine(running: Bool) -> CommandLineBarView {
            let bar = CommandLineBarView(frame: NSRect(x: 0, y: 0, width: 644, height: CommandLineBarView.height))
            bar.theme = theme
            bar.directoryPath = "/Users/me/Projects"
            bar.commandText = running ? "swift build" : ""
            bar.isRunning = running
            bar.heightAnchor.constraint(equalToConstant: CommandLineBarView.height).isActive = true
            bar.widthAnchor.constraint(equalToConstant: 644).isActive = true
            return bar
        }
        let keys = FunctionKeyBar(frame: NSRect(x: 0, y: 0, width: 644, height: FunctionKeyBar.height))
        keys.theme = theme
        keys.heightAnchor.constraint(equalToConstant: FunctionKeyBar.height).isActive = true
        keys.widthAnchor.constraint(equalToConstant: 644).isActive = true
        let stack = NSStackView(views: [caption("File panels: active (cursor, marked) and inactive, with their tabs"), panels,
                                        caption("Command line: idle, running"), commandLine(running: false), commandLine(running: true),
                                        caption("Function-key bar"), keys])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        return column("File panels & bars", stack)
    }

    // MARK: - Helpers

    static func row(_ views: NSView...) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.spacing = 8
        return stack
    }

    static func caption(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.textColor = .secondaryLabelColor
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        return label
    }

    static func column(_ title: String, _ body: NSView) -> NSView {
        let heading = NSTextField(labelWithString: title)
        heading.font = .boldSystemFont(ofSize: NSFont.systemFontSize + 2)
        let stack = NSStackView(views: [heading, body])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        return stack
    }
}

/// Sample files for the showcase's panels: folders, a link, a hidden file, an archive, executables.
struct ShowcaseLister: DirectoryListing {
    func entries(in directory: URL) throws -> [FileEntry] {
        let date = Date(timeIntervalSince1970: 1_764_806_400)
        func entry(_ name: String, _ kind: FileEntry.Kind, _ size: Int64? = nil, link: Bool = false, mode: Int = 0o644) -> FileEntry {
            FileEntry(name: name, url: directory.appendingPathComponent(name), kind: kind, size: size, modified: date,
                      isSymlink: link, permissions: mode)
        }
        return [
            entry("Sources", .directory), entry("docs", .directory), entry("latest", .directory, link: true),
            entry(".gitignore", .file, 412), entry("Package.swift", .file, 1_203), entry("README.md", .file, 8_532),
            entry("build.sh", .file, 2_310, mode: 0o755), entry("release.zip", .file, 48_211_904), entry("photo.jpg", .file, 3_402_118),
        ]
    }
}

/// A table as the app's lists are: columns with a sort indicator, alternating rows, a selected row,
/// status icons and right-aligned sizes.
final class ShowcaseTable: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let table = NSTableView()
    let scroll = NSScrollView()
    static let rows: [(String, String, NSColor, String, String)] = [
        ("checkmark.circle.fill", "Copied", .systemGreen, "/Volumes/Backup/README.md", "8 532"),
        ("exclamationmark.triangle.fill", "Failed: no permission", AppWindows.errorText, "/Volumes/Backup/secret.key", "1 024"),
        ("arrow.right.circle.fill", "Copying 45 %", AppWindows.accent, "/Volumes/Backup/release.zip", "48 211 904"),
        ("minus.circle.fill", "Skipped", .systemOrange, "/Volumes/Backup/photo.jpg", "3 402 118"),
        ("clock", "Pending", .secondaryLabelColor, "/Volumes/Backup/build.sh", "2 310"),
    ]

    override init() {
        super.init()
        for (id, title, width) in [("state", "", 28.0), ("file", "File", 210.0), ("size", "Size", 100.0)] {
            let column = NSTableColumn(identifier: .init(id))
            column.title = title
            column.width = width
            column.sortDescriptorPrototype = NSSortDescriptor(key: id, ascending: true)
            if id == "size" { column.headerCell.alignment = .right }
            table.addTableColumn(column)
        }
        table.sortDescriptors = [NSSortDescriptor(key: "file", ascending: true)]
        table.setIndicatorImage(NSImage(named: "NSAscendingSortIndicator"), in: table.tableColumns[1])
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = 22
        table.dataSource = self
        table.delegate = self
        table.reloadData()
        table.selectRowIndexes(IndexSet(integer: 2), byExtendingSelection: false)
        table.style = .fullWidth   // "automatic" turned inset on a tab page: padded rows, wider than the view
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.widthAnchor.constraint(equalToConstant: 360).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 140).isActive = true
        objc_setAssociatedObject(scroll, &ShowcaseTable.key, self, .OBJC_ASSOCIATION_RETAIN)   // lives as long as its view
    }

    static var key = 0

    func numberOfRows(in tableView: NSTableView) -> Int { Self.rows.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let (symbol, status, colour, file, size) = Self.rows[row]
        switch column?.identifier.rawValue {
        case "state": return TransfersWindowController.statusIcon(symbol, colour, status)
        case "size":
            let label = NSTextField(labelWithString: size)
            label.alignment = .right
            return AppWindows.centeredCell(label)
        default:
            let label = NSTextField(labelWithString: file)
            label.lineBreakMode = .byTruncatingMiddle
            return AppWindows.centeredCell(label)
        }
    }
}

/// An outline as the FTP connection manager's: folders, one expanded, a selected connection.
final class ShowcaseOutline: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate {
    let outline = NSOutlineView()
    let scroll = NSScrollView()
    let tree: [(String, [String])] = [("Websites", ["example.com", "shop.example.com"]), ("Servers", ["backup.local"])]

    override init() {
        super.init()
        let column = NSTableColumn(identifier: .init("name"))
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.headerView = nil
        outline.rowHeight = 22
        outline.dataSource = self
        outline.delegate = self
        outline.reloadData()
        outline.expandItem(tree[0].0)
        outline.selectRowIndexes(IndexSet(integer: 2), byExtendingSelection: false)
        scroll.documentView = outline
        scroll.borderType = .bezelBorder
        scroll.widthAnchor.constraint(equalToConstant: 170).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 124).isActive = true
        objc_setAssociatedObject(scroll, &ShowcaseOutline.key, self, .OBJC_ASSOCIATION_RETAIN)
    }

    static var key = 0

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        guard let name = item as? String else { return tree.count }
        return tree.first { $0.0 == name }?.1.count ?? 0
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        guard let name = item as? String else { return tree[index].0 }
        return tree.first { $0.0 == name }?.1[index] ?? ""
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        tree.contains { $0.0 == item as? String }
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        let name = item as? String ?? ""
        let folder = tree.contains { $0.0 == name }
        let label = NSTextField(labelWithString: name)
        if folder { label.font = .boldSystemFont(ofSize: NSFont.systemFontSize) }
        return AppWindows.centeredCell(label)
    }
}
