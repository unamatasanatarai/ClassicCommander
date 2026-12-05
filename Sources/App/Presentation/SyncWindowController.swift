import AppKit

/// Synchronize Directories, laid out like Total Commander's dialog:
///   [left path] >>   [file filter] ?   [right path] >>
///   [Compare]  Asymmetric / Subdirs / by content / ignore date / empty dirs
///              Show: → = ≠ ←  duplicates  singles          [Synchronize…] [Close]
///   Name | Size | Date | ⇔ | Date | Size | Name
///   Files found: … (Identical: …, Different: …, Unique left: …, Unique right: …)
/// Comparing never changes a file. "Synchronize…" opens a separate confirmation listing every
/// operation; only its Start button copies or deletes.
public final class SyncWindowController: NSWindowController, NSWindowDelegate, NSTableViewDataSource,
    NSTableViewDelegate, NSMenuDelegate, NSMenuItemValidation {

    weak var commander: CommanderView?
    private let defaults: UserDefaults
    /// Tests compare and synchronize synchronously.
    var runSynchronously = false

    let leftPath = NSComboBox()
    let rightPath = NSComboBox()
    let maskField = NSComboBox()
    private let leftBrowse = NSButton(title: ">>", target: nil, action: nil)
    private let rightBrowse = NSButton(title: ">>", target: nil, action: nil)
    let compareButton = NSButton(title: "Compare", target: nil, action: nil)
    let onlySelectedBox = NSButton(checkboxWithTitle: "Only selected\n(in main window)", target: nil, action: nil)
    let asymmetricBox = NSButton(checkboxWithTitle: "Asymmetric", target: nil, action: nil)
    let subdirsBox = NSButton(checkboxWithTitle: "Subdirs", target: nil, action: nil)
    let byContentBox = NSButton(checkboxWithTitle: "by content", target: nil, action: nil)
    let ignoreDateBox = NSButton(checkboxWithTitle: "ignore date", target: nil, action: nil)
    let emptyDirsBox = NSButton(checkboxWithTitle: "empty dirs", target: nil, action: nil)
    let showRight = NSButton(title: "→", target: nil, action: nil)
    let showEqual = NSButton(title: "=", target: nil, action: nil)
    let showDifferent = NSButton(title: "≠", target: nil, action: nil)
    let showLeft = NSButton(title: "←", target: nil, action: nil)
    let showDuplicates = NSButton(title: "duplicates", target: nil, action: nil)
    let showSingles = NSButton(title: "singles", target: nil, action: nil)
    let synchronizeButton = NSButton(title: "Synchronize…", target: nil, action: nil)
    private let closeButton = NSButton(title: "Close", target: nil, action: nil)
    let table = SyncTableView()
    let statusLabel = NSTextField(labelWithString: "")
    private let spinner = NSProgressIndicator()

    private(set) var comparison = SyncComparison()
    private(set) var visibleIndexes: [Int] = []
    private(set) var config: SyncConfiguration?
    private(set) var isComparing = false
    private var cancelFlag: CancelFlag?
    private(set) var confirmation: SyncConfirmationController?
    /// Open diff windows (View / 3), kept until closed.
    private var diffWindows: [DiffWindowController] = []
    /// The result of the last synchronisation, shown in front of the re-comparison summary.
    private var lastSyncSummary: String?

    private enum Key {
        static let options = "sync.options"
        static let masks = "sync.maskHistory"
    }

    private enum Column: String {
        case leftName, leftSize, leftDate, action, rightDate, rightSize, rightName
    }

    init(commander: CommanderView, defaults: UserDefaults = .standard) {
        self.commander = commander
        self.defaults = defaults
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 480),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: true)
        window.title = AppWindows.title("Synchronize directories")
        AppWindows.style(window)
        window.minSize = NSSize(width: 780, height: 380)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        window.contentView = buildContent()
        window.center()
        loadOptions()
        maskField.addItems(withObjectValues: defaults.stringArray(forKey: Key.masks) ?? ["*.*"])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Opens the dialog with the two panels' folders (Total Commander's behaviour).
    public func present() {
        if let c = commander, !isComparing { syncPathsFromCommander(c) }
        if maskField.stringValue.isEmpty { maskField.stringValue = "*.*" }
        updateButtons()
        if let window = window { AppWindows.place(window) }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    private func syncPathsFromCommander(_ c: CommanderView) {
        leftPath.stringValue = Self.panelDisplayPath(c.leftView.model, commander: c)
        rightPath.stringValue = Self.panelDisplayPath(c.rightView.model, commander: c)
        let marked = !c.leftView.model.marked.isEmpty || !c.rightView.model.marked.isEmpty
        onlySelectedBox.isEnabled = marked
        if !marked { onlySelectedBox.state = .off }
    }

    private static func panelDisplayPath(_ model: PanelModel, commander c: CommanderView) -> String {
        model.isRemote ? c.ftp.displayAddress(of: model.directory) ?? model.directory.absoluteString : model.directory.path
    }

    // MARK: Building

    private func finalizeColumns(_ columns: [NSStackView], buttons: [NSButton]) {
        for column in columns {
            column.distribution = .fill
            column.setHuggingPriority(.required, for: .vertical)
        }
        for b in buttons {
            b.widthAnchor.constraint(greaterThanOrEqualToConstant: AppWindows.Layout.buttonMinWidth).isActive = true
        }
    }

    private func configureActionButtons() {
        for b in [leftBrowse, rightBrowse, compareButton, synchronizeButton, closeButton] {
            b.bezelStyle = .rounded
            b.target = self
            b.action = #selector(buttonPressed(_:))
        }
        for (b, side) in [(leftBrowse, "left"), (rightBrowse, "right")] {
            b.widthAnchor.constraint(equalToConstant: 40).isActive = true
            b.toolTip = "Choose the \(side) folder"
            b.setAccessibilityLabel(b.toolTip)
        }
        closeButton.keyEquivalent = "\u{1b}"
        compareButton.keyEquivalent = "\r"
    }

    private func configureOptionCheckboxes() {
        for b in [asymmetricBox, subdirsBox, byContentBox, ignoreDateBox, emptyDirsBox, onlySelectedBox] {
            b.target = self
            b.action = #selector(optionChanged)
        }
        asymmetricBox.toolTip = "Left is the master: the right side becomes an exact copy; files only on the right are marked for deletion."
        byContentBox.toolTip = "Files of equal size are also compared byte by byte."
        ignoreDateBox.toolTip = "Only size (and content) decides; dates are ignored."
        emptyDirsBox.toolTip = "Also list empty folders and folders that exist on one side only."
    }

    private func configureFilterToggles() {
        let toggles: [(NSButton, NSColor, String)] = [
            (showRight, .systemGreen, "Show files to copy left → right"),
            (showEqual, .labelColor, "Show identical files"),
            (showDifferent, .systemRed, "Show different files without a direction"),
            (showLeft, .systemBlue, "Show files to copy right → left"),
            (showDuplicates, .labelColor, "Show files that exist on both sides"),
            (showSingles, .labelColor, "Show files that exist on one side only"),
        ]
        for (b, color, tip) in toggles {
            b.setButtonType(.pushOnPushOff)
            b.isBordered = false
            b.wantsLayer = true
            b.layer?.borderWidth = 1
            b.state = .on
            b.toolTip = tip
            b.target = self
            b.action = #selector(filterChanged)
            b.heightAnchor.constraint(equalToConstant: 24).isActive = true
            if b.title.count == 1 {
                let font = NSFont.boldSystemFont(ofSize: 15)
                b.attributedTitle = NSAttributedString(string: b.title, attributes: [
                    .foregroundColor: color, .font: font,
                    .baselineOffset: Self.inkCentringOffset(b.title, font: font),
                ])
                b.widthAnchor.constraint(equalToConstant: 34).isActive = true
            } else {
                b.font = .systemFont(ofSize: 12, weight: .medium)
                b.widthAnchor.constraint(equalToConstant: 92).isActive = true
            }
        }
    }

    /// How far to raise `glyph` so its ink, not its line box, sits in the middle of the button:
    /// "=" and "≠" sit on the maths axis, lower than the arrows, and looked off-centre.
    static func inkCentringOffset(_ glyph: String, font: NSFont) -> CGFloat {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: glyph, attributes: [.font: font]))
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let lineMid = (font.ascender + font.descender) / 2
        return (lineMid - ink.midY).rounded()
    }

    private func buildContent() -> NSView {
        configureActionButtons()
        for f in [leftPath, rightPath] { f.widthAnchor.constraint(greaterThanOrEqualToConstant: 210).isActive = true }
        maskField.widthAnchor.constraint(equalToConstant: 120).isActive = true
        maskField.stringValue = "*.*"
        maskField.toolTip = "Files to compare, e.g. *.*  or  *.txt;*.doc  or  * | *.tmp"
        configureOptionCheckboxes()
        configureFilterToggles()
        let arrows = NSStackView(views: [showRight, showEqual, showDifferent, showLeft])
        arrows.spacing = 4
        let sideFilters = NSStackView(views: [showDuplicates, showSingles])
        sideFilters.orientation = .vertical
        sideFilters.spacing = 4
        let showHeading = NSTextField(labelWithString: "Show:")
        showHeading.font = .systemFont(ofSize: 12, weight: .semibold)
        showHeading.textColor = .secondaryLabelColor
        let showRow = NSStackView(views: [arrows, sideFilters])
        showRow.alignment = .centerY
        showRow.spacing = 10
        let showGroup = NSStackView(views: [showHeading, showRow])
        showGroup.orientation = .vertical
        showGroup.alignment = .leading
        showGroup.spacing = 6

        let options = NSStackView(views: [asymmetricBox, subdirsBox, byContentBox, ignoreDateBox, emptyDirsBox])
        options.orientation = .vertical
        options.alignment = .leading
        options.spacing = 2
        compareButton.font = .boldSystemFont(ofSize: 13)
        compareButton.widthAnchor.constraint(equalToConstant: 130).isActive = true
        let compareColumn = NSStackView(views: [compareButton, onlySelectedBox])
        compareColumn.orientation = .vertical
        compareColumn.alignment = .leading
        compareColumn.spacing = 6
        let actions = NSStackView(views: [closeButton, synchronizeButton])
        actions.spacing = AppWindows.Layout.controlSpacing
        // Small vertical stacks must fill and hug, or their buttons have no fixed position
        // (ambiguous layout: Compare once drifted up over the path field).
        finalizeColumns([compareColumn, options], buttons: [synchronizeButton, closeButton])
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.isHidden = true   // beside "Comparing…" while it runs, out of the row otherwise

        let pathsRow = NSStackView(views: [leftPath, leftBrowse, maskField, rightPath, rightBrowse])
        pathsRow.spacing = 6
        let controlsRow = NSStackView(views: [compareColumn, options, showGroup, NSView()])
        controlsRow.alignment = .top
        controlsRow.spacing = 16

        let columns: [(Column, String, CGFloat, NSTextAlignment)] = [
            (.leftName, "Name", 180, .left), (.leftSize, "Size", 70, .right), (.leftDate, "Date", Self.dateColumnWidth(), .left),
            (.action, "<=>", 44, .center),
            (.rightDate, "Date", Self.dateColumnWidth(), .left), (.rightSize, "Size", 70, .right), (.rightName, "Name", 180, .left),
        ]
        for (id, title, width, align) in columns {
            let c = NSTableColumn(identifier: .init(id.rawValue))
            c.title = title
            c.width = width
            c.headerCell.alignment = align
            if id == .action { c.minWidth = 44; c.maxWidth = 60 }
            if id == .leftDate || id == .rightDate { c.minWidth = width; c.resizingMask = .userResizingMask }
            c.sortDescriptorPrototype = NSSortDescriptor(key: id.rawValue, ascending: true)
            table.addTableColumn(c)
        }
        table.dataSource = self
        table.delegate = self
        table.allowsMultipleSelection = true
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = 18
        table.target = self
        table.action = #selector(tableClicked)
        table.doubleAction = #selector(tableDoubleClicked)
        table.owner = self
        let menu = NSMenu()
        menu.delegate = self
        table.menu = menu
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        statusLabel.lineBreakMode = .byTruncatingTail
        let bottomBar = NSStackView(views: [spinner, statusLabel, NSView(), actions])
        bottomBar.spacing = AppWindows.Layout.controlSpacing
        bottomBar.alignment = .centerY
        let m = AppWindows.Layout.margin
        let stack = NSStackView(views: [pathsRow, controlsRow, scroll, bottomBar])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = AppWindows.Layout.controlSpacing
        stack.edgeInsets = NSEdgeInsets(top: AppWindows.Layout.sectionSpacing, left: m, bottom: AppWindows.Layout.sectionSpacing, right: m)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let root = NSView()
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            pathsRow.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -m * 2),
            controlsRow.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -m * 2),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -m * 2),
            bottomBar.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -m * 2),
            leftPath.widthAnchor.constraint(equalTo: rightPath.widthAnchor),
        ])
        return root
    }

    private func loadOptions() {
        let o = defaults.dictionary(forKey: Key.options) as? [String: Bool] ?? [:]
        let items: [(NSButton, String, Bool)] = [
            (asymmetricBox, "asymmetric", false),
            (subdirsBox, "subdirs", true),
            (byContentBox, "byContent", false),
            (ignoreDateBox, "ignoreDate", false),
            (emptyDirsBox, "emptyDirs", false),
        ]
        for (box, key, fallback) in items {
            box.state = (o[key] ?? fallback) ? .on : .off
        }
    }

    private func saveOptions() {
        defaults.set(["asymmetric": asymmetricBox.state == .on, "subdirs": subdirsBox.state == .on,
                      "byContent": byContentBox.state == .on, "ignoreDate": ignoreDateBox.state == .on,
                      "emptyDirs": emptyDirsBox.state == .on], forKey: Key.options)
    }

    // MARK: Comparing

    /// Reads the controls into a configuration (paths as typed, "~" expanded).
    func readConfiguration() -> SyncConfiguration {
        var c = SyncConfiguration(left: resolveSyncURL(leftPath.stringValue), right: resolveSyncURL(rightPath.stringValue))
        c.mask = maskField.stringValue.isEmpty ? "*.*" : maskField.stringValue
        c.asymmetric = asymmetricBox.state == .on
        c.subdirectories = subdirsBox.state == .on
        c.byContent = byContentBox.state == .on
        c.ignoreDate = ignoreDateBox.state == .on
        c.emptyDirectories = emptyDirsBox.state == .on
        c.onlyNames = onlyNames()
        return c
    }

    /// "Only selected": the names marked in either panel (none marked: everything).
    func onlyNames() -> Set<String>? {
        guard onlySelectedBox.state == .on, let cmd = commander else { return nil }
        let names = cmd.leftView.model.marked.union(cmd.rightView.model.marked)
        return names.isEmpty ? nil : names
    }

    private func resolveSyncURL(_ text: String) -> URL {
        let t = text.trimmingCharacters(in: .whitespaces)
        if let remote = commander?.ftp.location(fromAddress: t) { return remote }
        if t.hasPrefix(RemoteSession.scheme + "://"), let u = URL(string: t) { return u }   // a closed connection
        return URL(fileURLWithPath: (t as NSString).expandingTildeInPath).standardizedFileURL
    }

    @objc func compare() {
        if isComparing {
            cancelFlag?.cancel()
            return
        }
        let cfg = readConfiguration()
        saveOptions()
        rememberMask()
        let flag = CancelFlag()
        cancelFlag = flag
        isComparing = true
        compareButton.title = "Stop"
        statusLabel.stringValue = "Comparing…"
        spinner.isHidden = false
        spinner.startAnimation(nil)
        updateButtons()

        let sessions = commander?.ftp.sessionLookup ?? { _ in nil }
        let work = { () -> Result<SyncComparison, Error> in
            Result { try SyncEngine.compare(cfg, sessions: sessions, isCancelled: { flag.isCancelled }) }
        }
        let done: (Result<SyncComparison, Error>) -> Void = { [weak self] result in
            self?.finishCompare(result, config: cfg)
        }
        if runSynchronously {
            done(work())
        } else {
            DispatchQueue.global(qos: .userInitiated).async {
                let result = work()
                DispatchQueue.main.async { done(result) }
            }
        }
    }

    private func finishCompare(_ result: Result<SyncComparison, Error>, config cfg: SyncConfiguration) {
        isComparing = false
        cancelFlag = nil
        compareButton.title = "Compare"
        spinner.stopAnimation(nil)
        spinner.isHidden = true
        switch result {
        case .success(let c): applyCompareSuccess(c, config: cfg)
        case .failure(let error): applyCompareFailure(error)
        }
        updateButtons()
    }

    private func applyCompareSuccess(_ c: SyncComparison, config cfg: SyncConfiguration) {
        config = cfg
        comparison = c
        applyFilter()
        statusLabel.stringValue = formatCompareStatus(c)
        statusLabel.toolTip = c.errors.isEmpty ? nil : c.errors.prefix(30).joined(separator: "\n")
    }

    private func applyCompareFailure(_ error: Error) {
        statusLabel.stringValue = Self.compareFailureMessage(error)
        if !runSynchronously { NSSound.beep() }
    }

    private static func compareFailureMessage(_ error: Error) -> String {
        (error as? SearchValidationError)?.message ?? error.localizedDescription
    }

    private func formatCompareStatus(_ c: SyncComparison) -> String {
        var status = c.summary
        if let synced = lastSyncSummary {
            status = synced + "   ·   " + status
            lastSyncSummary = nil
        }
        if c.cancelled { status += "  - comparison aborted" }
        if !c.errors.isEmpty { status += "  ·  \(c.errors.count) could not be read" }
        return status
    }

    private func rememberMask() {
        let mask = maskField.stringValue
        guard !mask.isEmpty else { return }
        var history = defaults.stringArray(forKey: Key.masks) ?? []
        history.removeAll { $0 == mask }
        history.insert(mask, at: 0)
        defaults.set(Array(history.prefix(15)), forKey: Key.masks)
    }

    @objc private func optionChanged() {
        saveOptions()
    }

    // MARK: Filters and row actions

    private var showFilter: SyncShowFilter {
        var f = SyncShowFilter()
        f.copyRight = showRight.state == .on
        f.equal = showEqual.state == .on
        f.different = showDifferent.state == .on
        f.copyLeft = showLeft.state == .on
        f.duplicates = showDuplicates.state == .on
        f.singles = showSingles.state == .on
        return f
    }

    @objc func filterChanged() {
        applyFilter()
    }

    private func applyFilter() {
        let f = showFilter
        visibleIndexes = comparison.rows.indices.filter { f.shows(comparison.rows[$0]) }
        if let sort = table.sortDescriptors.first, let key = sort.key.flatMap(SyncEngine.SortKey.init(rawValue:)) {
            visibleIndexes = SyncEngine.sorted(visibleIndexes, of: comparison.rows, by: key, ascending: sort.ascending)
        }
        table.reloadData()
        updateButtons()
    }

    var visibleRows: [SyncRow] { visibleIndexes.map { comparison.rows[$0] } }

    /// Sets the action on the given visible rows, keeping each to what is possible for it.
    func setAction(_ action: SyncAction, forVisible rows: [Int]) {
        for v in rows where visibleIndexes.indices.contains(v) {
            let i = visibleIndexes[v]
            if SyncEngine.allows(action, for: comparison.rows[i]) {
                comparison.rows[i].action = action
            }
        }
        table.reloadData(forRowIndexes: IndexSet(rows), columnIndexes: IndexSet(0..<table.numberOfColumns))
        updateButtons()
    }

    private func modify(_ change: (SyncRow) -> SyncAction) {
        let selected = Array(table.selectedRowIndexes)
        for v in selected where visibleIndexes.indices.contains(v) {
            let i = visibleIndexes[v]
            let new = change(comparison.rows[i])
            if SyncEngine.allows(new, for: comparison.rows[i]) { comparison.rows[i].action = new }
        }
        table.reloadData(forRowIndexes: IndexSet(selected), columnIndexes: IndexSet(0..<table.numberOfColumns))
        updateButtons()
    }

    @objc func markLeftToRight() { modify { _ in .copyToRight } }
    @objc func markRightToLeft() { modify { _ in .copyToLeft } }
    @objc func markDefault() { modify { $0.recommended } }
    @objc func unmark() { modify { _ in .none } }
    @objc func reverse() {
        modify { row in
            switch row.action {
            case .copyToRight: return .copyToLeft
            case .copyToLeft: return .copyToRight
            default: return row.action
            }
        }
    }
    @objc func markDeleteRight() { modify { _ in .deleteRight } }
    @objc func markDeleteLeft() { modify { _ in .deleteLeft } }
    @objc func markDeleteBoth() { modify { _ in .deleteBoth } }

    @objc func copyPropertiesToRight() { copyProperties(toRight: true) }
    @objc func copyPropertiesToLeft() { copyProperties(toRight: false) }

    /// Copies date and permissions between the two files of every selected pair (local files only).
    private func copyProperties(toRight: Bool) {
        let pairs = selectedRows.compactMap { Self.localPair(of: $0, toRight: toRight) }
        guard !pairs.isEmpty else { return NSSound.beep() }
        guard Modal.run(Self.copyPropertiesAlert(toRight: toRight, files: pairs.count)) == .alertFirstButtonReturn else { return }
        let failed = pairs.filter { (try? SyncEngine.copyProperties(from: $0.0, to: $0.1)) == nil }.count
        statusLabel.stringValue = Self.copyPropertiesResult(copied: pairs.count, failed: failed)
    }

    static func copyPropertiesAlert(toRight: Bool, files: Int) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Copy properties \(toRight ? "left → right" : "right → left")?"
        alert.informativeText = "Date and permissions of \(EntryFormatter.counted(files, "file")) will be copied."
        alert.addButton(withTitle: "Copy")
        alert.addButton(withTitle: "Cancel")
        return alert
    }

    /// The selected rows that are visible.
    private var selectedRows: [SyncRow] {
        table.selectedRowIndexes.filter { visibleIndexes.indices.contains($0) }.map { comparison.rows[visibleIndexes[$0]] }
    }

    /// The (from, to) files of a pair on this Mac; nil when a side is missing or on a server.
    static func localPair(of row: SyncRow, toRight: Bool) -> (URL, URL)? {
        guard let l = row.left?.url, let r = row.right?.url, !l.isRemoteLocation, !r.isRemoteLocation else { return nil }
        return toRight ? (l, r) : (r, l)
    }

    static func copyPropertiesResult(copied: Int, failed: Int) -> String {
        guard failed > 0 else { return "Properties copied for \(EntryFormatter.counted(copied, "file")). Compare again to refresh." }
        return "Properties copied with \(EntryFormatter.counted(failed, "failure"))."
    }


    @objc private func tableClicked() {
        // A click on the <=> column cycles the direction of that row.
        let row = table.clickedRow, column = table.clickedColumn
        guard row >= 0, column >= 0, table.tableColumns[column].identifier.rawValue == Column.action.rawValue,
              visibleIndexes.indices.contains(row) else { return }
        let i = visibleIndexes[row]
        comparison.rows[i] = SyncEngine.rotated(comparison.rows[i])
        table.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(0..<table.numberOfColumns))
        updateButtons()
    }

    @objc private func tableDoubleClicked() {
        handleDoubleClick(row: table.clickedRow, column: table.clickedColumn)
    }

    func handleDoubleClick(row: Int, column: Int) {
        guard row >= 0, column >= 0, visibleIndexes.indices.contains(row) else { return }
        let id = table.tableColumns[column].identifier.rawValue
        if id == Column.action.rawValue { return setAction(.none, forVisible: [row]) }   // double-click an arrow: no operation
        reveal(comparison.rows[visibleIndexes[row]], leftColumn: id.hasPrefix("left"))
    }

    /// Shows the file of the clicked side in its panel (the other side when that one has none).
    private func reveal(_ r: SyncRow, leftColumn: Bool) {
        if leftColumn, let info = r.left {
            reveal(info.url, side: .left)
        } else if let info = r.right {
            reveal(info.url, side: .right)
        }
    }

    private func makeDiffViewer(for row: SyncRow) -> DiffWindowController {
        func name(_ info: SyncFileInfo?, _ side: String) -> String {
            guard let url = info?.url else { return "(not on the \(side) side)" }
            return url.isRemoteLocation ? commander?.ftp.displayAddress(of: url) ?? url.absoluteString : url.path
        }
        let viewer = DiffWindowController(leftTitle: name(row.left, "left"), rightTitle: name(row.right, "right"))
        diffWindows.append(viewer)
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: viewer.window, queue: .main) { [weak self, weak viewer] _ in
            self?.diffWindows.removeAll { $0 === viewer }
        }
        if let window = viewer.window { AppWindows.place(window) }
        viewer.showWindow(nil)
        return viewer
    }

    /// View (3): the selected pair side by side with its differences. Files on a server are
    /// downloaded to a temporary folder first; a file present on one side only is compared to nothing.
    @objc func viewDifferences() {
        guard let v = table.selectedRowIndexes.first, visibleIndexes.indices.contains(v) else { return NSSound.beep() }
        let row = comparison.rows[visibleIndexes[v]]
        guard !row.isDirectory else { return NSSound.beep() }
        runDiffViewer(for: row)
    }

    private func runDiffViewer(for row: SyncRow) {
        let lookup = commander?.ftp.sessionLookup ?? { _ in nil }
        let viewer = makeDiffViewer(for: row)
        if runSynchronously {
            Self.finishDiff(Self.downloadAndCompare(row: row, lookup: lookup), on: viewer)
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let output = Self.downloadAndCompare(row: row, lookup: lookup)
            DispatchQueue.main.async { Self.finishDiff(output, on: viewer) }
        }
    }

    private static func finishDiff(_ output: (Result<FileComparison, Error>, [URL]), on viewer: DiffWindowController?) {
        guard let viewer = viewer else { return DiffWindowController.removeTemporaryFiles(output.1) }
        viewer.temporaryFiles = output.1
        switch output.0 {
        case .success(let c): viewer.show(c)
        case .failure(let e): viewer.showError("Cannot compare: \((e as? FTPError)?.message ?? e.localizedDescription)")
        }
    }

    private static func downloadAndCompare(row: SyncRow, lookup: SyncSessionLookup) -> (Result<FileComparison, Error>, [URL]) {
        var temps: [URL] = []
        func local(_ info: SyncFileInfo?) throws -> URL {
            guard let info = info else { return URL(fileURLWithPath: "/dev/null") }
            guard let session = lookup(info.url) else { return info.url }
            let temp = FileManager.default.temporaryDirectory
                .appendingPathComponent("cc-diff-\(UUID().uuidString)").appendingPathComponent(info.url.lastPathComponent)
            temps.append(temp.deletingLastPathComponent())
            try session.client.download(RemoteSession.path(of: info.url), to: temp, expectedSize: info.size,
                                        resume: false, cancel: nil, progress: nil)
            return temp
        }
        let result = Result { try FileComparison.compare(try local(row.left), try local(row.right)) }
        return (result, temps)
    }

    private func reveal(_ url: URL, side: CommanderModel.Side) {
        guard let c = commander else { return }
        c.activate(side)
        c.reveal(url)
    }

    @objc private func showLeftInPanel() {
        guard let v = table.selectedRowIndexes.first, let info = comparison.rows[visibleIndexes[v]].left else { return NSSound.beep() }
        reveal(info.url, side: .left)
    }

    @objc private func showRightInPanel() {
        guard let v = table.selectedRowIndexes.first, let info = comparison.rows[visibleIndexes[v]].right else { return NSSound.beep() }
        reveal(info.url, side: .right)
    }

    // Context menu, rebuilt for the rows under the click.
    public func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let clicked = table.clickedRow
        if clicked >= 0 && !table.selectedRowIndexes.contains(clicked) {
            table.selectRowIndexes(IndexSet(integer: clicked), byExtendingSelection: false)
        }
        guard !table.selectedRowIndexes.isEmpty else { return }
        fillContextMenu(menu)
    }

    /// The context menu's commands (they act on the selected rows).
    func fillContextMenu(_ menu: NSMenu) {
        addMenuItems([
            ("Remove selection", #selector(unmark), "⌃M"),
            ("Copy default direction", #selector(markDefault), "⌃D"),
            ("Copy →  (left to right)", #selector(markLeftToRight), "⌃L"),
            ("Copy ←  (right to left)", #selector(markRightToLeft), "⌃R"),
            ("Reverse direction", #selector(reverse), "⌃W"),
            ("Copy properties →  (left to right)…", #selector(copyPropertiesToRight), ""),
            ("Copy properties ←  (right to left)…", #selector(copyPropertiesToLeft), ""),
        ], to: menu)
        menu.addItem(.separator())
        addMenuItems([
            ("View left", #selector(showLeftInPanel), ""),
            ("View right", #selector(showRightInPanel), ""),
            ("View diff", #selector(viewDifferences), "3"),
        ], to: menu)
        menu.addItem(.separator())
        addMenuItems([
            ("Delete left", #selector(markDeleteLeft), ""),
            ("Delete right", #selector(markDeleteRight), ""),
            ("Delete on both sides", #selector(markDeleteBoth), ""),
        ], to: menu)
    }

    /// Greys out items that do not apply to the selection (no diff for folders or one-sided rows, etc.).
    public func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let rows = selectedRows
        guard !rows.isEmpty else { return false }
        guard let rule = item.action.flatMap({ Self.menuRules[$0] }) else { return true }
        return rule(rows)
    }

    /// When each context-menu item applies to the selected rows (never called with none selected).
    private static let menuRules: [Selector: ([SyncRow]) -> Bool] = {
        let onBothSides: ([SyncRow]) -> Bool = { rows in rows.contains { $0.onBothSides } }
        return [
            #selector(viewDifferences): { $0.count == 1 && $0[0].onBothSides && !$0[0].isDirectory },
            #selector(showLeftInPanel): { $0[0].left != nil },
            #selector(showRightInPanel): { $0[0].right != nil },
            #selector(markDeleteLeft): { rows in rows.contains { $0.left != nil } },
            #selector(markDeleteRight): { rows in rows.contains { $0.right != nil } },
            #selector(markDeleteBoth): onBothSides,
            #selector(copyPropertiesToRight): onBothSides,
            #selector(copyPropertiesToLeft): onBothSides,
        ]
    }()

    private func addMenuItems(_ specs: [(String, Selector, String)], to menu: NSMenu) {
        for (title, sel, key) in specs {
            let item = NSMenuItem(title: key.isEmpty ? title : "\(title)\t\(key)", action: sel, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
    }

    /// A click on a column header: sort the list by it (again: reverse).
    public func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        let selected = Set(table.selectedRowIndexes.compactMap { visibleIndexes.indices.contains($0) ? visibleIndexes[$0] : nil })
        applyFilter()
        let rows = IndexSet(visibleIndexes.indices.filter { selected.contains(visibleIndexes[$0]) })
        table.selectRowIndexes(rows, byExtendingSelection: false)
        if let first = rows.first { table.scrollRowToVisible(first) }
    }

    /// ↑ ↓ move (the table does that), ← → set the direction, Space cycles ← = delete →,
    /// 3 / F3 views the differences; plus Total Commander's Ctrl shortcuts.
    func handleTableKey(_ event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if mods.isEmpty, handleUnmodifiedTableKey(event.keyCode) { return true }
        guard event.modifierFlags.contains(.control), let ch = event.charactersIgnoringModifiers?.lowercased() else { return false }
        return handleCtrlTableKey(ch)
    }

    private func handleCtrlTableKey(_ ch: String) -> Bool {
        let map: [String: () -> Void] = [
            "l": markLeftToRight, "r": markRightToLeft, "d": markDefault, "m": unmark, "w": reverse,
        ]
        guard let fn = map[ch] else { return false }
        fn()
        return true
    }

    private func handleUnmodifiedTableKey(_ keyCode: UInt16) -> Bool {
        let selected = Array(table.selectedRowIndexes)
        switch keyCode {
        case 123: setAction(.copyToLeft, forVisible: selected)
        case 124: setAction(.copyToRight, forVisible: selected)
        case 49:
            for v in selected where visibleIndexes.indices.contains(v) {
                let i = visibleIndexes[v]
                comparison.rows[i] = SyncEngine.rotated(comparison.rows[i])
            }
            table.reloadData(forRowIndexes: IndexSet(selected), columnIndexes: IndexSet(0..<table.numberOfColumns))
            updateButtons()
        case 20, 99: viewDifferences()
        default: return false
        }
        return true
    }

    // MARK: Synchronize

    var currentPlan: SyncPlan {
        guard let cfg = config else { return SyncPlan(rows: [], config: readConfiguration()) }
        return SyncPlan(rows: comparison.rows, config: cfg)
    }

    private func updateButtons() {
        synchronizeButton.isEnabled = !isComparing && config != nil && !currentPlan.isEmpty
        for b in [leftPath, rightPath, maskField] { b.isEnabled = !isComparing }
        updateToggleStyles()
    }

    private func updateToggleStyles() {
        let isDark = window?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let colors = Self.toggleColors(isDark: isDark)
        for b in [showRight, showEqual, showDifferent, showLeft, showDuplicates, showSingles] {
            let on = b.state == .on
            b.layer?.backgroundColor = on ? colors.onFill : colors.offFill
            b.layer?.borderColor = on ? colors.onBorder : colors.offBorder
            b.alphaValue = on ? 1.0 : 0.45
        }
    }

    private static func toggleColors(isDark: Bool) -> (onFill: CGColor, offFill: CGColor, onBorder: CGColor, offBorder: CGColor) {
        let onFill = (isDark ? NSColor(white: 0.26, alpha: 1.0) : NSColor(white: 1.0, alpha: 0.95)).cgColor
        let offFill = (isDark ? NSColor(white: 1.0, alpha: 0.06) : NSColor(white: 0.0, alpha: 0.06)).cgColor
        let onBorder = (isDark ? NSColor(white: 1.0, alpha: 0.25) : NSColor(white: 0.0, alpha: 0.22)).cgColor
        let offBorder = (isDark ? NSColor(white: 1.0, alpha: 0.10) : NSColor(white: 0.0, alpha: 0.10)).cgColor
        return (onFill, offFill, onBorder, offBorder)
    }

    @objc private func buttonPressed(_ sender: NSButton) {
        if sender === compareButton { compare(); return }
        if sender === synchronizeButton { openConfirmation(); return }
        if sender === closeButton { window?.performClose(nil); return }
        if let field = browseTarget(for: sender) { browse(into: field) }
    }

    private func browseTarget(for sender: NSButton) -> NSComboBox? {
        if sender === leftBrowse { return leftPath }
        return sender === rightBrowse ? rightPath : nil
    }

    private func openConfirmation() {
        guard let cfg = config, let window = window else { return }
        let plan = currentPlan
        guard !plan.isEmpty else { return NSSound.beep() }
        let sheet = SyncConfirmationController(plan: plan, config: cfg, sessions: commander?.ftp.sessionLookup ?? { _ in nil },
                                               shown: showFilter)
        sheet.onFinished = { [weak self] report in self?.handleSyncFinished(report) }
        sheet.onClosed = { [weak self] in self?.confirmation = nil }
        confirmation = sheet
        window.beginSheet(sheet.window!)
    }

    /// The run ended; its sheet stays open (each row marked) until Close.
    private func handleSyncFinished(_ report: SyncReport) {
        let summary = Self.formatSyncSummary(report)
        commander?.reloadPanels()
        lastSyncSummary = summary
        compare()   // show the new state
        statusLabel.stringValue = summary
        let problems = report.skipped + report.errors
        statusLabel.toolTip = problems.isEmpty ? nil : problems.prefix(30).joined(separator: "\n")
    }

    private static func formatSyncSummary(_ report: SyncReport) -> String {
        let parts = summaryParts(for: report)
        return "Synchronized: " + parts.joined(separator: ", ") + (report.cancelled ? " (stopped)" : "")
    }

    private static func summaryParts(for report: SyncReport) -> [String] {
        var parts = ["\(report.copied) copied"]
        if report.created > 0 { parts.append("\(report.created) folders created") }
        if report.deleted > 0 { parts.append("\(report.deleted) deleted") }
        return parts + problemSummaryParts(for: report)
    }

    private static func problemSummaryParts(for report: SyncReport) -> [String] {
        var parts: [String] = []
        if !report.skipped.isEmpty { parts.append("\(report.skipped.count) skipped") }
        if !report.errors.isEmpty { parts.append("\(report.errors.count) failed") }
        return parts
    }

    private func browse(into field: NSComboBox) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        Modal.choose(panel, for: window) { urls in
            if let url = urls.first { field.stringValue = url.path }
        }
    }

    public func windowWillClose(_ notification: Notification) {
        cancelFlag?.cancel()
        saveOptions()
    }

    // MARK: Table

    public func numberOfRows(in tableView: NSTableView) -> Int { visibleIndexes.count }

    public func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard let id = column.flatMap({ Column(rawValue: $0.identifier.rawValue) }) else { return nil }
        let r = comparison.rows[visibleIndexes[row]]
        if id == .action, r.action.isDeletion {
            return makeDeleteActionView(for: r.action, row: r)
        }
        return makeSyncCell(id: id, row: r)
    }

    private func makeSyncCell(id: Column, row r: SyncRow) -> NSView {
        let (text, alignment) = cellContent(for: id, row: r)
        let label = NSTextField(labelWithString: text)
        label.alignment = alignment
        label.lineBreakMode = id == .leftName || id == .rightName ? .byTruncatingMiddle : .byTruncatingTail
        label.textColor = Self.color(for: r)
        if id == .action { label.font = .boldSystemFont(ofSize: 15) }
        // Dates and sizes in fixed-width digits, so they line up from row to row.
        if [.leftDate, .rightDate, .leftSize, .rightSize].contains(id) { label.font = Self.numberFont }
        return AppWindows.centeredCell(label)
    }

    private func cellContent(for id: Column, row r: SyncRow) -> (String, NSTextAlignment) {
        switch id {
        case .action: return (r.symbol, .center)
        case .leftName, .rightName: return (Self.sideName(r, left: id == .leftName), .left)
        case .leftSize, .rightSize: return (Self.sideSize(r, left: id == .leftSize), .right)
        case .leftDate, .rightDate: return (Self.sideDate(r, left: id == .leftDate), .left)
        }
    }

    private static func sideSize(_ r: SyncRow, left: Bool) -> String {
        formatSyncSize(left ? r.left : r.right)
    }

    private static func sideDate(_ r: SyncRow, left: Bool) -> String {
        formatSyncDate(left ? r.left : r.right)
    }

    private static func sideName(_ r: SyncRow, left: Bool) -> String {
        let info = left ? r.left : r.right
        return info == nil ? "" : EntryFormatter.visible(r.path)
    }

    private static func formatSyncSize(_ i: SyncFileInfo?) -> String {
        guard let i = i else { return "" }
        return i.isDirectory ? "<DIR>" : EntryFormatter.shared.grouped(i.size)
    }

    /// Dates and sizes: the system font with fixed-width digits.
    static let numberFont = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)

    /// As wide as the widest date in the list's font and the user's date format, plus the cell's padding,
    /// so a date is never cut and the column has no slack.
    static func dateColumnWidth(font: NSFont = numberFont) -> CGFloat {
        let widest = DateComponents(calendar: Calendar(identifier: .gregorian), year: 2088, month: 12, day: 28, hour: 23, minute: 58).date ?? Date()
        let text = EntryFormatter.shared.date(FileEntry(name: "", url: URL(fileURLWithPath: "/"), kind: .file, modified: widest))
        return ceil((text as NSString).size(withAttributes: [.font: font]).width) + 12
    }

    private static func formatSyncDate(_ i: SyncFileInfo?) -> String {
        guard let i = i else { return "" }
        return EntryFormatter.shared.date(FileEntry(name: "", url: i.url, kind: .file, modified: i.modified))
    }

    private func makeDeleteActionView(for action: SyncAction, row: SyncRow) -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false

        let iconView = NSImageView()
        iconView.translatesAutoresizingMaskIntoConstraints = false
        if let baseImg = Self.trashSymbolImage() {
            let conf = NSImage.SymbolConfiguration(pointSize: 11, weight: .bold)
            iconView.image = baseImg.withSymbolConfiguration(conf) ?? baseImg
            iconView.contentTintColor = .systemRed
        }
        container.addSubview(iconView)
        let (tip, edgeConstraint) = Self.deleteIconPlacement(action, path: row.path, icon: iconView, in: container)
        iconView.toolTip = tip
        NSLayoutConstraint.activate([
            iconView.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 14),
            iconView.heightAnchor.constraint(equalToConstant: 14),
            edgeConstraint,
        ])
        return container
    }

    /// The trash sits on the side it deletes from (centred for both), with a tooltip saying so.
    private static func deleteIconPlacement(_ action: SyncAction, path: String, icon: NSView, in container: NSView) -> (String, NSLayoutConstraint) {
        switch action {
        case .deleteBoth: return ("Delete on both sides: \(path)", icon.centerXAnchor.constraint(equalTo: container.centerXAnchor))
        case .deleteLeft: return ("Delete left file: \(path)", icon.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 5))
        default: return ("Delete right file: \(path)", icon.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -5))
        }
    }

    private static func trashSymbolImage() -> NSImage? {
        NSImage(systemSymbolName: "trash", accessibilityDescription: "Delete")
            ?? NSImage(systemSymbolName: "trash.fill", accessibilityDescription: "Delete")
    }

    /// Row colours like Total Commander: → green, ← blue, ≠ and deletions red, = normal.
    static func color(for row: SyncRow) -> NSColor {
        if row.action == .none { return unchangedColor(for: row.state) }
        return actionColor(for: row.action)
    }

    private static let actionColors: [SyncAction: NSColor] = [
        .copyToRight: .systemGreen,
        .copyToLeft: .systemBlue,
        .deleteLeft: .systemRed,
        .deleteRight: .systemRed,
        .deleteBoth: .systemRed,
    ]

    private static func actionColor(for action: SyncAction) -> NSColor {
        actionColors[action] ?? .labelColor
    }

    private static func unchangedColor(for state: SyncState) -> NSColor {
        state == .identical ? .labelColor : .systemRed
    }
}

/// The result list: forwards Total Commander's Ctrl shortcuts to the dialog.
public final class SyncTableView: NSTableView {
    weak var owner: SyncWindowController?

    public override func keyDown(with event: NSEvent) {
        if owner?.handleTableKey(event) == true { return }
        super.keyDown(with: event)
    }

    /// The context menu is ours (`Modal.popUpContextMenu`), square, not AppKit's: the row under the
    /// mouse is selected first (unless it already is), as AppKit does for its menu.
    public override func rightMouseDown(with event: NSEvent) {
        guard let menu = menu else { return super.rightMouseDown(with: event) }
        let row = row(at: convert(event.locationInWindow, from: nil))
        if row >= 0 && !selectedRowIndexes.contains(row) { selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false) }
        Modal.popUpContextMenu(menu, for: event, in: self)
    }

    public override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { rightMouseDown(with: event) } else { super.mouseDown(with: event) }
    }
}

/// The second stage: lists every pending operation and runs them only after "Start". It stays open
/// when they are done, each row marked (✓ done, ✗ failed, ↷ skipped), until Close.
final class SyncConfirmationController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    enum OpStatus: Equatable {
        case running, done, failed, skipped
        /// Failed or skipped: what the run reported, nothing changes it afterwards.
        var isFinal: Bool { self == .failed || self == .skipped }
    }

    private let plan: SyncPlan
    private let config: SyncConfiguration
    private let sessions: SyncSessionLookup
    /// The Show filter of the comparison: a direction starts ticked only if its rows are shown.
    private let shown: SyncShowFilter
    /// The run ended (the sheet stays open to show what happened).
    var onFinished: ((SyncReport) -> Void)?
    /// Close (or Cancel before the start) took the sheet away.
    var onClosed: (() -> Void)?
    /// Tests run synchronously.
    var runSynchronously = false

    let leftToRightBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    let rightToLeftBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    let deleteBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    let overwriteBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    let emptyDirsBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    let table = NSTableView()
    let progress = NSProgressIndicator()
    /// "3 operations", then what is being done, then "Done – 3 operations".
    let statusLabel = NSTextField(labelWithString: "")
    let startButton = NSButton(title: "Start", target: nil, action: nil)
    let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)
    private var running = false
    private(set) var finished = false
    private var cancelFlag: CancelFlag?
    /// Per row of `plan.all`: what happened to it in this run.
    private(set) var statuses: [Int: OpStatus] = [:]

    init(plan: SyncPlan, config: SyncConfiguration, sessions: @escaping SyncSessionLookup = { _ in nil },
         shown: SyncShowFilter = SyncShowFilter()) {
        self.plan = plan
        self.config = config
        self.sessions = sessions
        self.shown = shown
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 480),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: true)
        window.title = AppWindows.title("Synchronize")
        AppWindows.style(window)
        window.minSize = NSSize(width: 640, height: 320)
        window.maxSize = NSSize(width: 1200, height: 1200)
        super.init(window: window)
        window.contentView = build()
        AppWindows.fitToContent(window)
        // Only taller: the extra height goes to the list (see `build`); the width is what the content needs.
        let width = window.frame.width
        window.minSize = NSSize(width: width, height: window.minSize.height)
        window.maxSize = NSSize(width: width, height: window.maxSize.height)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// "1 file", "3 files".
    static func files(_ n: Int) -> String { EntryFormatter.counted(n, "file") }

    /// A trash symbol for text (red in Delete rows).
    static func trashAttachment(color: NSColor) -> NSAttributedString {
        guard let image = NSImage(systemSymbolName: "trash", accessibilityDescription: "Delete") else { return NSAttributedString() }
        let sized = image.withSymbolConfiguration(.init(pointSize: 11, weight: .regular)) ?? image
        let colored = NSImage(size: sized.size, flipped: false) { rect in
            sized.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        let attachment = NSTextAttachment()
        attachment.image = colored
        attachment.bounds = NSRect(x: 0, y: -2, width: colored.size.width, height: colored.size.height)
        return NSAttributedString(attachment: attachment)
    }

    /// Small capitals over a group: "LEFT", "OPTIONS".
    static func caption(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithAttributedString: NSAttributedString(string: text.uppercased(), attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.secondaryLabelColor, .kern: 0.6,
        ]))
        return label
    }

    private func configureConfirmationBoxes() {
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        func plain(_ text: String, _ color: NSColor = .labelColor) -> NSAttributedString {
            NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        }
        leftToRightBox.attributedTitle = plain("→  Left to right: copy")
        rightToLeftBox.attributedTitle = plain("←  Right to left: copy")
        let onServer = plan.deletions.filter { $0.destination.isRemoteLocation }.count
        let where_ = onServer == 0 ? "to Trash"
            : onServer == plan.deletions.count ? "PERMANENTLY, on the server"
            : "to Trash; \(onServer) PERMANENTLY on the server"
        let delete = NSMutableAttributedString(attributedString: Self.trashAttachment(color: .systemRed))
        delete.append(plain("  Delete", .systemRed))
        delete.append(plain(" (\(where_))", .secondaryLabelColor))
        deleteBox.attributedTitle = delete
        let replacing = plan.all.filter(\.overwrites).count
        overwriteBox.title = "Overwrite existing (\(replacing))"
        let folders = plan.all.filter { $0.kind == .makeDirectory }.count
        emptyDirsBox.title = "Create empty folders (\(folders))"
        for (box, ops) in [(leftToRightBox, plan.toRight), (rightToLeftBox, plan.toLeft), (deleteBox, plan.deletions)] {
            // Ticked only when the comparison shows rows of that kind (e.g. only ← shown: only right to left).
            box.state = ops.contains { shown.shows($0.row) } ? .on : .off
            box.isEnabled = !ops.isEmpty
        }
        overwriteBox.state = .on
        overwriteBox.isEnabled = replacing > 0
        emptyDirsBox.state = .on
        emptyDirsBox.isEnabled = folders > 0
    }

    static let labelWidth: CGFloat = 230, countWidth: CGFloat = 64, sizeWidth: CGFloat = 76

    /// A direction: its checkbox, then the file count and size right beside it.
    private func directionRow(_ box: NSButton, _ ops: [SyncOperation], showsSize: Bool) -> NSStackView {
        let count = NSTextField(labelWithString: Self.files(ops.count))
        let size = NSTextField(labelWithString: showsSize ? EntryFormatter.shared.compact(SyncPlan.bytes(ops)) : "—")
        for label in [count, size] {
            label.alignment = .right
            label.textColor = .secondaryLabelColor
        }
        box.widthAnchor.constraint(equalToConstant: Self.labelWidth).isActive = true
        count.widthAnchor.constraint(equalToConstant: Self.countWidth).isActive = true
        size.widthAnchor.constraint(equalToConstant: Self.sizeWidth).isActive = true
        let row = NSStackView(views: [box, count, size])
        row.spacing = 8
        return row
    }

    /// LEFT / RIGHT captions over the two folders, ⇆ between them; long paths truncate in the middle.
    private func header() -> NSStackView {
        func side(_ name: String, _ url: URL) -> NSStackView {
            let path = NSTextField(labelWithString: address(url))
            path.font = .systemFont(ofSize: 15, weight: .semibold)
            path.lineBreakMode = .byTruncatingMiddle
            path.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            path.toolTip = address(url)
            let stack = NSStackView(views: [Self.caption(name), path])
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = 1
            stack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            return stack
        }
        let arrows: NSView
        if let image = NSImage(systemSymbolName: "arrow.left.arrow.right", accessibilityDescription: "and") {
            let view = NSImageView(image: image.withSymbolConfiguration(.init(pointSize: 15, weight: .regular)) ?? image)
            view.contentTintColor = .secondaryLabelColor
            arrows = view
        } else {
            arrows = NSTextField(labelWithString: "⇆")
        }
        let left = side("Left", config.left), right = side("Right", config.right)
        let row = NSStackView(views: [left, arrows, right, NSView()])
        row.spacing = 14
        row.alignment = .bottom
        // Long paths share the width: neither side takes more than its half.
        for s in [left, right] { s.widthAnchor.constraint(lessThanOrEqualTo: row.widthAnchor, multiplier: 0.46).isActive = true }
        return row
    }

    private func optionsGroup() -> NSStackView {
        let stack = NSStackView(views: [Self.caption("Options"), overwriteBox, emptyDirsBox])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        return stack
    }

    private func build() -> NSView {
        configureConfirmationBoxes()
        let scroll = buildTable()
        configureProgressAndStatus()
        let footer = buildFooter()
        let middle = buildMiddle()
        let title = header()
        let m = AppWindows.Layout.margin
        let stack = NSStackView(views: [title, middle, scroll, progress, footer])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.distribution = .fill
        stack.spacing = AppWindows.Layout.sectionSpacing + 4
        stack.setCustomSpacing(AppWindows.Layout.sectionSpacing, after: scroll)
        // A taller window makes only the list taller: everything else keeps its height.
        for view in [title, middle, progress, footer] as [NSView] {
            view.setContentHuggingPriority(.defaultHigh, for: .vertical)
        }
        stack.edgeInsets = NSEdgeInsets(top: m, left: m, bottom: m, right: m)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let root = NSView()
        root.addSubview(stack)
        // The list as tall as its rows (a few at least, a dozen at most); the window grows from there.
        let rowsHeight = CGFloat(min(12, max(3, plan.all.count))) * (table.rowHeight + table.intercellSpacing.height) + 28
        let preferred = scroll.heightAnchor.constraint(equalToConstant: rowsHeight)
        preferred.priority = .defaultLow - 10   // gives way when the window is made taller
        let constraints = [
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 90),
            preferred,
            root.widthAnchor.constraint(greaterThanOrEqualToConstant: 720),
        ] + ([title, middle, scroll, progress, footer] as [NSView]).map {
            $0.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -2 * m)
        }
        NSLayoutConstraint.activate(constraints)
        return root
    }

    /// One row per operation: its mark, what happens, the file and its size.
    private func buildTable() -> NSScrollView {
        for (id, title, width) in [("st", "", 24), ("op", "Action", 180), ("file", "File", 380), ("size", "Size", 90)] {
            let c = NSTableColumn(identifier: .init(id))
            c.title = title
            c.width = CGFloat(width)
            if id == "st" { c.minWidth = 24; c.maxWidth = 24 }
            if id == "size" { c.headerCell.alignment = .right }
            table.addTableColumn(c)
        }
        table.dataSource = self
        table.delegate = self
        table.usesAlternatingRowBackgroundColors = true
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.rowHeight = 22
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        return scroll
    }

    private func configureProgressAndStatus() {
        progress.isIndeterminate = false
        progress.minValue = 0
        progress.maxValue = Double(max(1, plan.all.count))
        progress.isHidden = true   // from Start on
        statusLabel.stringValue = EntryFormatter.counted(plan.all.count, "operation")
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingMiddle
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    /// The status text level with the buttons; the progress bar, from Start on, a row of its own
    /// right under the list, as wide as it.
    private func buildFooter() -> NSStackView {
        for (b, sel) in [(startButton, #selector(start)), (cancelButton, #selector(cancel))] {
            b.bezelStyle = .rounded
            b.target = self
            b.action = sel
            b.widthAnchor.constraint(equalToConstant: 100).isActive = true
        }
        startButton.keyEquivalent = "\r"
        cancelButton.keyEquivalent = "\u{1b}"
        let footer = NSStackView(views: [statusLabel, NSView(), cancelButton, startButton])
        footer.alignment = .centerY
        footer.spacing = AppWindows.Layout.controlSpacing
        return footer
    }

    /// The three directions on the left, the options on the right of a vertical line.
    private func buildMiddle() -> NSStackView {
        let directions = NSStackView(views: [directionRow(leftToRightBox, plan.toRight, showsSize: true),
                                             directionRow(rightToLeftBox, plan.toLeft, showsSize: true),
                                             directionRow(deleteBox, plan.deletions, showsSize: false)])
        directions.orientation = .vertical
        directions.alignment = .leading
        directions.spacing = 10
        let divider = NSBox()
        divider.boxType = .separator
        let options = optionsGroup()
        let middle = NSStackView(views: [directions, NSView(), divider, options])
        middle.alignment = .top
        middle.spacing = 20
        divider.heightAnchor.constraint(equalTo: middle.heightAnchor).isActive = true
        divider.widthAnchor.constraint(equalToConstant: 1).isActive = true   // stays a vertical line
        return middle
    }

    var options: SyncRunOptions {
        var o = SyncRunOptions()
        o.leftToRight = leftToRightBox.state == .on
        o.rightToLeft = rightToLeftBox.state == .on
        o.delete = deleteBox.state == .on
        o.overwrite = overwriteBox.state == .on
        o.createEmptyDirectories = emptyDirsBox.state == .on
        return o
    }

    @objc func start() {
        guard !running, !finished else { return }
        running = true
        let flag = CancelFlag()
        cancelFlag = flag
        startButton.isEnabled = false
        cancelButton.title = "Stop"
        for b in [leftToRightBox, rightToLeftBox, deleteBox, overwriteBox, emptyDirsBox] { b.isEnabled = false }
        progress.isHidden = false
        let opts = options
        let step = makeProgressStep()
        runExecutor(opts: opts, flag: flag, step: step) { [weak self] report in self?.finish(report) }
    }

    /// Each operation as it starts: the one before it is done, this one runs.
    private func makeProgressStep() -> (SyncOperation) -> Void {
        var done = 0.0
        var previous: Int?
        return { [weak self] op in
            let update = {
                guard let self = self else { return }
                if let p = previous { self.statuses[p] = .done }
                let index = self.plan.all.firstIndex(of: op)
                if let i = index { self.statuses[i] = .running }
                previous = index
                done += 1
                self.progress.doubleValue = done - 1
                self.statusLabel.stringValue = (op.kind == .delete ? "Deleting " : "Copying ") + op.row.path
                self.table.reloadData()
            }
            if Thread.isMainThread { update() } else { DispatchQueue.main.async(execute: update) }
        }
    }

    /// The run ended: every row marked, the sheet stays open with Close.
    private func finish(_ report: SyncReport) {
        running = false
        finished = true
        let failedPaths = Self.paths(in: report.errors), skippedPaths = Self.paths(in: report.skipped)
        for (i, status) in statuses {
            let path = plan.all[i].row.path
            statuses[i] = Self.finalStatus(status, failed: failedPaths.contains(path), skipped: skippedPaths.contains(path),
                                           cancelled: report.cancelled)
        }
        progress.doubleValue = progress.maxValue
        statusLabel.stringValue = Self.summary(of: report, operations: statuses.count)
        statusLabel.textColor = report.errors.isEmpty ? .labelColor : AppWindows.errorText
        let problems = report.skipped + report.errors
        statusLabel.toolTip = problems.isEmpty ? nil : problems.prefix(30).joined(separator: "\n")
        cancelButton.title = "Close"
        cancelButton.keyEquivalent = "\r"
        startButton.keyEquivalent = ""
        table.reloadData()
        onFinished?(report)
    }

    /// What an operation that started ended as: failed or skipped as reported, the one running when
    /// stopped failed, the rest done. Marks already final stay.
    static func finalStatus(_ status: OpStatus, failed: Bool, skipped: Bool, cancelled: Bool) -> OpStatus {
        guard !status.isFinal else { return status }
        if failed { return .failed }
        if skipped { return .skipped }
        return status == .running && cancelled ? .failed : .done
    }

    /// "Done – 5 operations, 1 skipped, 2 failed", or "Stopped – …".
    static func summary(of report: SyncReport, operations count: Int) -> String {
        var text = (report.cancelled ? "Stopped – " : "Done – ") + EntryFormatter.counted(count, "operation")
        if !report.skipped.isEmpty { text += ", \(report.skipped.count) skipped" }
        if !report.errors.isEmpty { text += ", \(report.errors.count) failed" }
        return text
    }

    /// The files the report's "path: message" lines are about.
    static func paths(in messages: [String]) -> Set<String> {
        Set(messages.compactMap { $0.components(separatedBy: ": ").first })
    }

    private func runExecutor(
        opts: SyncRunOptions, flag: CancelFlag, step: @escaping (SyncOperation) -> Void, finish: @escaping (SyncReport) -> Void
    ) {
        let plan = self.plan
        let sessions = self.sessions
        if runSynchronously {
            finish(SyncExecutor.run(plan, options: opts, sessions: sessions, isCancelled: { flag.isCancelled }, progress: step))
        } else {
            DispatchQueue.global(qos: .userInitiated).async {
                let report = SyncExecutor.run(plan, options: opts, sessions: sessions, isCancelled: { flag.isCancelled }, progress: step)
                DispatchQueue.main.async { finish(report) }
            }
        }
    }

    /// Cancel before the start, Stop while running, Close when done.
    @objc func cancel() {
        if running { return cancelFlag?.cancel() ?? () }
        if let window = window { window.sheetParent?.endSheet(window) }
        onClosed?()
    }

    /// "Left" or "Right": the side a location belongs to.
    private func side(of url: URL) -> String {
        let right = config.right
        let prefix = right.path.hasSuffix("/") ? right.path : right.path + "/"
        let onRight = right.isRemoteLocation == url.isRemoteLocation && right.host == url.host && url.path.hasPrefix(prefix)
        return onRight ? "Right" : "Left"
    }

    /// A local path, or "sftp://user@host/path" for a folder on a server.
    private func address(_ url: URL) -> String {
        guard url.isRemoteLocation else { return url.path }
        return (sessions(url)?.addressLabel ?? "server") + RemoteSession.path(of: url)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { plan.all.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let op = plan.all[row]
        let color: NSColor = op.kind == .delete ? .systemRed : .labelColor
        let label = NSTextField(labelWithString: "")
        label.textColor = color
        switch column?.identifier.rawValue {
        case "st": fillMark(label, row: row)
        case "op": label.attributedStringValue = actionText(for: op, color: color)
        case "size":
            label.stringValue = Self.sizeText(op)
            label.alignment = .right
        default:
            label.stringValue = op.row.path
            label.lineBreakMode = .byTruncatingHead
            label.toolTip = address(op.destination)
        }
        return AppWindows.centeredCell(label)
    }

    /// The size of a copy; "—" for deletions and new folders.
    static func sizeText(_ op: SyncOperation) -> String {
        op.kind == .copy ? EntryFormatter.shared.compact(op.bytes) : "—"
    }

    private func fillMark(_ label: NSTextField, row: Int) {
        let (mark, markColor) = Self.mark(statuses[row])
        label.stringValue = mark
        label.textColor = markColor
        label.alignment = .center
    }

    /// ✓ done, ✗ failed, ↷ skipped, › running; nothing before the start.
    static func mark(_ status: OpStatus?) -> (String, NSColor) {
        switch status {
        case .done?: return ("✓", .systemGreen)
        case .failed?: return ("✗", .systemRed)
        case .skipped?: return ("↷", .systemOrange)
        case .running?: return ("›", .secondaryLabelColor)
        case nil: return ("", .labelColor)
        }
    }

    /// "→ Copy to Right", "← Overwrite on Left", "Create folder on Right", "🗑 Delete from Left".
    private func actionText(for op: SyncOperation, color: NSColor) -> NSAttributedString {
        let side = side(of: op.destination)
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: NSFont.systemFontSize), .foregroundColor: color]
        let result = NSMutableAttributedString()
        if op.kind == .delete {
            result.append(Self.trashAttachment(color: color))
        } else {
            result.append(NSAttributedString(string: side == "Right" ? "→" : "←", attributes: attrs))
        }
        result.append(NSAttributedString(string: "  " + Self.actionLabel(op, side: side), attributes: attrs))
        return result
    }

    static func actionLabel(_ op: SyncOperation, side: String) -> String {
        switch op.kind {
        case .delete: return "Delete from \(side)"
        case .makeDirectory: return "Create folder on \(side)"
        case .copy: return op.overwrites ? "Overwrite on \(side)" : "Copy to \(side)"
        }
    }
}
