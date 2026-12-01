import AppKit

/// The queue: every copy and move (local, upload, download) with progress, speed, elapsed time,
/// and each file as pending, copying, copied, skipped or failed. Cancel stops a job (nothing
/// unfinished is reported as done); Retry re-runs the failed files, resuming partial ones where
/// the server allows. "Remove completed" takes finished files and jobs off the lists at once.
public final class TransfersWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    private let manager: TransferManager
    let table = NSTableView()
    /// The files of the selected job.
    let files = NSTableView()
    let removeCompletedBox = NSButton(checkboxWithTitle: "Remove completed", target: nil, action: nil)
    private let defaults: UserDefaults
    /// Sizes as chosen in Options → Display.
    var sizeFormat: SizeFormat = .readable { didSet { refresh() } }
    /// Rows of `files`: indexes into the selected job's items (completed ones left out when removing them).
    private(set) var fileRows: [Int] = []
    private let allDoneBadge = NSTextField(labelWithString: "")
    private let clearButton = NSButton(title: "Clear Finished", target: nil, action: nil)
    private var monitor: Any?
    private let closeButton = NSButton(title: "Close", target: nil, action: nil)

    init(manager: TransferManager, defaults: UserDefaults = .standard) {
        self.manager = manager
        self.defaults = defaults
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 940, height: 480), styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered, defer: true)
        window.title = AppWindows.title("Queue")
        AppWindows.style(window)
        window.minSize = NSSize(width: 720, height: 300)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        window.contentView = build()
        window.setFrameAutosaveName("TransfersWindow2")
        setupKeyMonitor()
    }

    deinit {
        if let monitor = monitor { NSEvent.removeMonitor(monitor) }
    }

    private func setupKeyMonitor() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.filterKey(event) ?? event
        }
    }

    /// The key monitor: keys of this window that it handles are swallowed, everything else passes.
    func filterKey(_ event: NSEvent) -> NSEvent? {
        guard window?.isKeyWindow == true, handleKey(event) else { return event }
        return nil
    }

    func handleKey(_ event: NSEvent) -> Bool {
        if event.keyCode == 53 { // Escape
            let active = manager.jobs.contains { TransferManager.isUnfinished($0) }
            if !active {
                close()
                return true
            }
        }
        return false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    public func present() {
        refresh()
        if let window = window { AppWindows.place(window) }
        showWindow(nil)
        window?.orderFront(nil)
    }

    /// Jobs on the left (one card each), the files of the selected job on the right, buttons below.
    private func build() -> NSView {
        let jobColumn = NSTableColumn(identifier: .init("job"))
        jobColumn.resizingMask = .autoresizingMask
        table.addTableColumn(jobColumn)
        table.headerView = nil
        table.style = .inset
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 68
        table.allowsEmptySelection = false   // a click beside the cards must not drop the selection (and flicker)
        table.intercellSpacing = NSSize(width: 0, height: 4)
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        table.backgroundColor = .clear
        let detailScroll = buildFilesTable()
        buildButtonRow()

        let splitView = NSSplitView()
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        splitView.autosaveName = NSSplitView.AutosaveName("QueueSplitView2")
        splitView.translatesAutoresizingMaskIntoConstraints = false
        let jobsPane = buildJobsPane(scroll)
        splitView.addSubview(jobsPane)
        splitView.addSubview(detailScroll)
        splitView.setHoldingPriority(.defaultLow + 1, forSubviewAt: 0)
        return layOut(splitView: splitView, jobsPane: jobsPane, detailScroll: detailScroll)
    }

    /// Status, file and size of the selected job's files, each column sortable.
    private func buildFilesTable() -> NSScrollView {
        for (id, title, width) in [("state", "Status", 130), ("file", "File", 360), ("size", "Size", 110)] {
            let c = NSTableColumn(identifier: .init(id))
            c.title = title
            c.width = CGFloat(width)
            c.minWidth = 70
            c.resizingMask = id == "file" ? [.autoresizingMask, .userResizingMask] : .userResizingMask
            c.sortDescriptorPrototype = NSSortDescriptor(key: id, ascending: true)
            if id == "size" { c.headerCell.alignment = .right }
            files.addTableColumn(c)
        }
        files.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        files.dataSource = self
        files.delegate = self
        files.rowHeight = 26
        files.intercellSpacing = NSSize(width: 6, height: 0)
        files.usesAlternatingRowBackgroundColors = true
        let detailScroll = NSScrollView()
        detailScroll.documentView = files
        detailScroll.hasVerticalScroller = true
        detailScroll.borderType = .noBorder
        return detailScroll
    }

    private func buildButtonRow() {
        removeCompletedBox.target = self
        removeCompletedBox.action = #selector(removeCompletedToggled)
        removeCompletedBox.state = defaults.bool(forKey: "queue.removeCompleted") ? .on : .off

        allDoneBadge.font = .systemFont(ofSize: 13)
        allDoneBadge.lineBreakMode = .byTruncatingTail
        allDoneBadge.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        for (b, sel) in [(clearButton, #selector(clearFinished)), (closeButton, #selector(closeWindow))] {
            b.bezelStyle = .rounded
            b.target = self
            b.action = sel
        }
    }

    /// "Clear Finished" empties the job list, so it sits under that list, not with the window's buttons.
    private func buildJobsPane(_ scroll: NSScrollView) -> NSView {
        let jobsPane = NSView()
        clearButton.translatesAutoresizingMaskIntoConstraints = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        jobsPane.addSubview(scroll)
        jobsPane.addSubview(clearButton)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: jobsPane.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: jobsPane.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: jobsPane.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: clearButton.topAnchor, constant: -8),
            clearButton.leadingAnchor.constraint(equalTo: jobsPane.leadingAnchor, constant: 16),
            clearButton.bottomAnchor.constraint(equalTo: jobsPane.bottomAnchor, constant: -8),
        ])
        return jobsPane
    }

    /// The split view above, the window's buttons below a separator.
    private func layOut(splitView: NSSplitView, jobsPane: NSView, detailScroll: NSView) -> NSView {
        let buttons = NSStackView(views: [allDoneBadge, NSView(), removeCompletedBox, closeButton])
        buttons.spacing = 10
        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        let root = NSView()
        buttons.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(splitView)
        root.addSubview(separator)
        root.addSubview(buttons)

        NSLayoutConstraint.activate([
            splitView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            splitView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            splitView.topAnchor.constraint(equalTo: root.topAnchor),
            splitView.bottomAnchor.constraint(equalTo: separator.topAnchor),
            separator.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: buttons.topAnchor, constant: -10),
            buttons.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            buttons.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            buttons.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12),
            buttons.heightAnchor.constraint(equalToConstant: 24),
            jobsPane.widthAnchor.constraint(greaterThanOrEqualToConstant: 300),
            detailScroll.widthAnchor.constraint(greaterThanOrEqualToConstant: 260),
        ])
        return root
    }

    var selectedJob: TransferJob? {
        if manager.jobs.indices.contains(table.selectedRow) {
            return manager.jobs[table.selectedRow]
        }
        return manager.jobs.first { TransferManager.isUnfinished($0) } ?? manager.jobs.last
    }

    /// Redraws rows and the details of the selected job (called on every progress update).
    public func refresh() {
        if removeCompletedBox.state == .on { manager.removeCompleted() }
        let selected = table.selectedRow
        table.reloadData()
        if selected >= 0 && selected < manager.jobs.count {
            table.selectRowIndexes(IndexSet(integer: selected), byExtendingSelection: false)
        } else if !manager.jobs.isEmpty {
            let defaultIdx = manager.jobs.firstIndex(where: { TransferManager.isUnfinished($0) }) ?? (manager.jobs.count - 1)
            table.selectRowIndexes(IndexSet(integer: defaultIdx), byExtendingSelection: false)
        }
        showDetails()
        updateCloseAvailability()
    }

    /// While anything is copying the window can't be closed (hide it behind others instead): the
    /// Close button goes away and so does the red window button. It closes again once all is done.
    private func updateCloseAvailability() {
        let busy = manager.jobs.contains { TransferManager.isUnfinished($0) }
        closeButton.isHidden = busy
        clearButton.isEnabled = manager.jobs.contains { !TransferManager.isUnfinished($0) }
        window?.standardWindowButton(.closeButton)?.isEnabled = !busy
    }

    public func windowShouldClose(_ sender: NSWindow) -> Bool {
        !manager.jobs.contains { TransferManager.isUnfinished($0) }
    }

    private func showDetails() {
        guard let job = selectedJob else { clearDetails(); return }
        let hideDone = removeCompletedBox.state == .on
        fileRows = sortedFileRows(job.items.indices.filter { !(hideDone && job.results[$0] == .done) }, of: job)
        files.reloadData()
        updateAllDoneStatus()
    }

    /// Sorted order of a job's files by a column that never changes while it runs (file, size):
    /// worked out once, since a big job has tens of thousands of files and this runs several times a second.
    private var staticOrder: (job: UUID, key: String, ascending: Bool, order: [Int])?

    /// The files in the order of the clicked column header (job order when none is chosen).
    private func sortedFileRows(_ rows: [Int], of job: TransferJob) -> [Int] {
        guard let sort = files.sortDescriptors.first, let key = sort.key else { return rows }
        if key == "state" { return Self.sortedByState(rows, of: job, ascending: sort.ascending) }
        let order = staticOrder(of: job, key: key, ascending: sort.ascending)
        let wanted = Set(rows)
        return order.filter { wanted.contains($0) }
    }

    /// Ranks files by what happened (copying, pending, done, skipped, failed): integers, so it stays cheap.
    static func stateRank(_ result: TransferItemResult, active: Bool) -> Int {
        switch result {
        case .pending: return active ? 0 : 1
        case .done: return 2
        case .skipped: return 3
        case .failed: return 4
        }
    }

    /// Files by state; within one state they keep their job order either way.
    static func sortedByState(_ rows: [Int], of job: TransferJob, ascending: Bool) -> [Int] {
        let results = job.results, active = job.active
        let ranked = rows.map { (stateRank(results[$0], active: active.contains($0)), $0) }
        let sorted = ascending ? ranked.sorted(by: <) : ranked.sorted { ($0.0, $1.1) > ($1.0, $0.1) }
        return sorted.map { $0.1 }
    }

    /// All files of the job by file or size, cached until the job, column or direction changes.
    private func staticOrder(of job: TransferJob, key: String, ascending: Bool) -> [Int] {
        if let cached = staticOrder, (cached.job, cached.key, cached.ascending) == (job.id, key, ascending) { return cached.order }
        let sorted = Self.sortedIndices(of: job, by: key)
        let order = ascending ? sorted : Array(sorted.reversed())
        staticOrder = (job.id, key, ascending, order)
        return order
    }

    static func sortedIndices(of job: TransferJob, by key: String) -> [Int] {
        let all = Array(job.items.indices)
        if key == "size" { return all.sorted { (job.items[$0].size, $0) < (job.items[$1].size, $1) } }
        let paths = job.items.map { $0.destination.displayPath }
        return all.sorted { paths[$0].localizedStandardCompare(paths[$1]) == .orderedAscending }
    }

    private func isCancelling(_ job: TransferJob) -> Bool {
        job.cancelFlag.isCancelled && job.state != .cancelled
    }

    private func canRetry(_ job: TransferJob) -> Bool {
        (job.state == .finished || job.state == .cancelled) && job.failedCount > 0
    }

    private func clearDetails() {
        fileRows = []
        files.reloadData()
        updateAllDoneStatus()
    }

    private func updateAllDoneStatus() {
        guard !manager.jobs.isEmpty, !manager.jobs.contains(where: { TransferManager.isUnfinished($0) }) else {
            allDoneBadge.stringValue = ""
            return
        }
        let totalFailed = manager.jobs.reduce(0) { $0 + $1.failedCount }
        let text = NSMutableAttributedString(string: "● ", attributes: [.foregroundColor: totalFailed > 0 ? NSColor.systemOrange : NSColor.systemGreen])
        text.append(NSAttributedString(string: totalFailed > 0 ? "Finished (\(totalFailed) failed)" : "All transfers done",
                                       attributes: [.foregroundColor: NSColor.labelColor]))
        allDoneBadge.attributedStringValue = text
    }

    /// "Pending", "Copying 45 %", "Copied", "Moved", "Skipped: …", "Failed: …", "Not done".
    static func status(of job: TransferJob, at index: Int) -> (String, NSColor) {
        switch job.results[index] {
        case .pending: return pendingStatus(of: job, at: index)
        case .done: return (doneLabel(for: job, at: index), .systemGreen)
        case .skipped(let why): return ("Skipped: \(why)", .systemOrange)
        case .failed(let why): return ("Failed: \(why)", .systemRed)
        }
    }

    private static func doneLabel(for job: TransferJob, at index: Int) -> String {
        if job.items[index].isFolder { return "Created" }
        return job.isMove ? "Moved" : "Copied"
    }

    private static func pendingStatus(of job: TransferJob, at index: Int) -> (String, NSColor) {
        if job.active.contains(index) { return activePendingStatus(of: job, at: index) }
        let cancelled = job.cancelFlag.isCancelled || job.state == .cancelled
        return (cancelled ? "Not done" : "Pending", .secondaryLabelColor)
    }

    private static func activePendingStatus(of job: TransferJob, at index: Int) -> (String, NSColor) {
        if job.cancelFlag.isCancelled { return ("Cancelling…", .systemOrange) }
        let size = Double(job.items[index].size)
        let done = Double(job.partial[index] ?? 0)
        let percent: String = size > 0 ? " \(Int(100 * done / size)) %" : "…"
        let verb: String = job.isMove ? "Moving" : "Copying"
        return (verb + percent, .systemBlue)
    }

    @objc private func closeWindow() { close() }

    @objc func removeCompletedToggled() {
        defaults.set(removeCompletedBox.state == .on, forKey: "queue.removeCompleted")
        refresh()
    }

    /// The ✕ on a job's card: stops that job (nothing unfinished is reported as done).
    func cancel(_ job: TransferJob) {
        manager.cancel(job)
        refresh()
    }

    /// The ↻ on a job's card: runs its failed files again.
    func retry(_ job: TransferJob) {
        guard let retry = job.retryJob() else { return NSSound.beep() }
        manager.enqueue(retry)
        refresh()
    }

    @objc private func clearFinished() {
        manager.clearFinished()
        refresh()
    }

    public func numberOfRows(in tableView: NSTableView) -> Int {
        tableView === files ? fileRows.count : manager.jobs.count
    }

    public func tableViewSelectionDidChange(_ notification: Notification) {
        if (notification.object as? NSTableView) !== files { showDetails() }
    }

    public func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        if tableView === files { showDetails() }
    }

    public func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        if tableView === files { return fileCell(column?.identifier.rawValue, row: row) }
        return makeJobCell(for: manager.jobs[row])
    }

    private func makeJobCell(for job: TransferJob) -> NSView {
        let f = EntryFormatter.shared
        return QueueJobCell(title: job.title.isEmpty ? "Transfer" : job.title, status: job.statusText, failed: job.failedCount > 0,
                            speed: Self.speedText(of: job),
                            bytes: "\(f.size(job.bytesProcessed, as: sizeFormat)) of \(f.size(job.bytesTotal, as: sizeFormat))",
                            progress: Self.progress(of: job),
                            onCancel: canCancel(job) ? { [weak self] in self?.cancel(job) } : nil,
                            onRetry: canRetry(job) ? { [weak self] in self?.retry(job) } : nil)
    }

    /// "1.2 MB/s · 0:42" on a job's card; nothing while it waits in the queue.
    static func speedText(of job: TransferJob) -> String {
        guard job.state != .queued else { return "" }
        let time = Int(job.elapsed)
        return "\(EntryFormatter.shared.compact(Int64(job.speed)))/s · \(time / 60):\(String(format: "%02d", time % 60))"
    }

    /// The card's bar: bytes done, or full once the job finished without failures.
    static func progress(of job: TransferJob) -> Double {
        if job.state == .finished && job.failedCount == 0 { return 1 }
        return Double(job.bytesProcessed) / Double(max(1, job.bytesTotal))
    }

    private func canCancel(_ job: TransferJob) -> Bool {
        TransferManager.isUnfinished(job) && !isCancelling(job)
    }

    /// Status glyph of one file.
    static func symbol(of job: TransferJob, at index: Int) -> String {
        switch job.results[index] {
        case .done: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        case .skipped: return "minus.circle.fill"
        case .pending: return job.active.contains(index) ? "arrow.right.circle.fill" : "clock"
        }
    }

    /// A cell with a tinted SF Symbol before its label.
    static func iconCell(_ symbol: String, _ tint: NSColor, _ label: NSTextField) -> NSTableCellView {
        let cell = NSTableCellView()
        let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        icon.contentTintColor = tint
        cell.imageView = icon
        cell.textField = label
        for v in [icon, label] { v.translatesAutoresizingMaskIntoConstraints = false; cell.addSubview(v) }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    /// One file of the selected job: its status, where it goes, and its size.
    private func fileCell(_ column: String?, row: Int) -> NSView? {
        guard let job = selectedJob, fileRows.indices.contains(row) else { return nil }
        let index = fileRows[row]
        let item = job.items[index]
        switch column {
        case "state":
            let (text, color) = Self.status(of: job, at: index)
            let label = NSTextField(labelWithString: text)
            label.textColor = color
            label.toolTip = text
            label.lineBreakMode = .byTruncatingTail
            return Self.iconCell(Self.symbol(of: job, at: index), color, label)
        case "size":
            let label = NSTextField(labelWithString: item.isFolder ? "folder" : EntryFormatter.shared.size(item.size, as: sizeFormat))
            label.alignment = .right
            return AppWindows.centeredCell(label)
        default:
            let label = NSTextField(labelWithString: EntryFormatter.visible(item.destination.displayPath))
            label.lineBreakMode = .byTruncatingMiddle
            label.toolTip = "From \(item.source.displayPath)"
            return AppWindows.centeredCell(label)
        }
    }
}

/// One job in the list: title, status with progress bar and speed · time, and the bytes done.
final class QueueJobCell: NSTableCellView {
    private let statusLabel: NSTextField
    private let speedLabel: NSTextField
    private let bytesLabel: NSTextField
    private let statusColor: NSColor
    private let onCancel: (() -> Void)?
    private let onRetry: (() -> Void)?
    private var iconButtons: [NSButton] = []

    init(title: String, status: String, failed: Bool, speed: String, bytes: String, progress: Double,
         onCancel: (() -> Void)? = nil, onRetry: (() -> Void)? = nil) {
        let titleLabel = NSTextField(labelWithString: title)
        statusLabel = NSTextField(labelWithString: status)
        speedLabel = NSTextField(labelWithString: speed)
        bytesLabel = NSTextField(labelWithString: bytes)
        statusColor = failed ? .systemRed : .labelColor
        self.onCancel = onCancel
        self.onRetry = onRetry
        super.init(frame: .zero)
        textField = titleLabel
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.font = .systemFont(ofSize: 13, weight: .medium)
        statusLabel.lineBreakMode = .byTruncatingTail
        speedLabel.alignment = .right
        speedLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        bytesLabel.font = .systemFont(ofSize: 11)
        let bar = Self.progressBar(progress)
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let line = NSStackView(views: [statusLabel, bar, speedLabel])
        line.spacing = 10
        titleLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        // Per-job actions as icons on the card itself: they act on this job only, not on the whole queue.
        if onRetry != nil { iconButtons.append(iconButton("arrow.clockwise.circle.fill", "Retry the failed files of this transfer", #selector(retryTapped))) }
        if onCancel != nil { iconButtons.append(iconButton("xmark.circle.fill", "Cancel this transfer", #selector(cancelTapped))) }
        let titleRow = NSStackView(views: [titleLabel] + iconButtons)
        titleRow.spacing = 6
        let stack = NSStackView(views: [titleRow, line, bytesLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 3
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            line.widthAnchor.constraint(equalTo: stack.widthAnchor),
            titleRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            bar.widthAnchor.constraint(equalToConstant: 110),
            speedLabel.widthAnchor.constraint(equalToConstant: 96),
        ])
        recolor()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private static func progressBar(_ progress: Double) -> NSProgressIndicator {
        let bar = NSProgressIndicator()
        bar.isIndeterminate = false
        bar.minValue = 0
        bar.maxValue = 1
        bar.doubleValue = progress
        bar.controlSize = .small
        return bar
    }

    private func iconButton(_ symbol: String, _ tip: String, _ action: Selector) -> NSButton {
        let button = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: tip) ?? NSImage(), target: self, action: action)
        button.isBordered = false
        button.toolTip = tip
        button.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 16, weight: .regular)
        return button
    }

    @objc private func cancelTapped() { onCancel?() }
    @objc private func retryTapped() { onRetry?() }

    /// On the blue selection everything turns white, as in any list.
    override var backgroundStyle: NSView.BackgroundStyle { didSet { recolor() } }

    private func recolor() {
        textField?.textColor = tint(.labelColor)
        statusLabel.textColor = tint(statusColor)
        speedLabel.textColor = tint(.labelColor)
        bytesLabel.textColor = tint(.secondaryLabelColor)
        for b in iconButtons { b.contentTintColor = tint(.secondaryLabelColor) }
    }

    private func tint(_ normal: NSColor) -> NSColor {
        backgroundStyle == .emphasized ? .white : normal
    }
}
