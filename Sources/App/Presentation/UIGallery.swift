import AppKit

/// Debugging & verification tool: presents every window, popup, dialog, and alert in ClassicCommander
/// so they can be visually inspected and verified at any time.
public final class UIGallery: NSObject {
    public static let shared = UIGallery()
    weak var appDelegate: AppDelegate?

    /// Retains open gallery window controllers so they remain interactive on screen.
    private var activeControllers: [NSWindowController] = []
    private var tempFiles: [URL] = []
    private var paletteController: NSWindowController?
    /// The command line's list popups, shown under a field of their own small window.
    private let historyPopup = CommandHistoryPopover()
    private let autocompletePopup = AutocompletePopup()

    public override init() {
        super.init()
    }

    deinit {
        for url in tempFiles { try? FileManager.default.removeItem(at: url) }
    }

    private func getCommander() -> CommanderView {
        if let cv = appDelegate?.commanderView { return cv }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let model = CommanderModel(left: PanelModel(directory: home), right: PanelModel(directory: home))
        return CommanderView(model: model)
    }

    /// Closes every window and popup the gallery opened; the palette stays open.
    @objc public func closeAllGalleryWindows() {
        for controller in activeControllers {
            controller.close()
            controller.window?.orderOut(nil)
        }
        activeControllers.removeAll()
        historyPopup.close()
        autocompletePopup.close()
        appDelegate?.commanderView?.findFiles.close()
        appDelegate?.commanderView?.synchronize.close()
        appDelegate?.commanderView?.multiRename.close()
        appDelegate?.commanderView?.ftp.managerWindow.close()
        appDelegate?.commanderView?.ftp.transfersWindow.close()
    }

    // MARK: - Catalog

    /// One window, popup, dialog, alert or menu the gallery can show.
    struct Entry {
        let title: String
        let selector: Selector
        /// Opened by "Open group" and "Open All". Popovers and list popups close as soon as another
        /// window takes the keyboard, and menus hold the app until dismissed: those open one at a time.
        var together = true
    }

    /// A small group of related entries, opened together by its "Open group" button.
    struct Group {
        let title: String
        let entries: [Entry]
        /// The entries "Open group" opens (the group has no such button when there are none).
        var together: [Entry] { entries.filter(\.together) }
    }

    /// Everything the gallery shows, in the palette's order (`paletteColumns` groups to a column).
    static let groups: [Group] = [
        Group(title: "Controls", entries: [
            Entry(title: "All controls on one screen", selector: #selector(showControlsShowcase)),
        ]),
        Group(title: "Find, View & Compare", entries: [
            Entry(title: "Find Files", selector: #selector(showFindFiles)),
            Entry(title: "Find Files: calendar", selector: #selector(showFindFilesCalendar), together: false),
            Entry(title: "Find Files: error", selector: #selector(showFindFilesError)),
            Entry(title: "Lister", selector: #selector(showLister)),
            Entry(title: "Compare / Diff", selector: #selector(showDiff)),
        ]),
        Group(title: "Synchronize", entries: [
            Entry(title: "Synchronize Directories", selector: #selector(showSynchronize)),
            Entry(title: "Synchronize plan", selector: #selector(showSyncConfirmation)),
            Entry(title: "Copy properties", selector: #selector(showCopyPropertiesConfirm)),
        ]),
        Group(title: "Rename & Permissions", entries: [
            Entry(title: "Multi-Rename Tool", selector: #selector(showMultiRename)),
            Entry(title: "Permissions (file)", selector: #selector(showChmodFile)),
            Entry(title: "Permissions (folder)", selector: #selector(showChmodFolder)),
        ]),
        Group(title: "Copy & Move", entries: [
            Entry(title: "Copy", selector: #selector(showCopyDialog)),
            Entry(title: "Move", selector: #selector(showMoveDialog)),
            Entry(title: "Target file exists", selector: #selector(showConflictDialog)),
            Entry(title: "Rename the copy", selector: #selector(showRenameCopyPrompt)),
        ]),
        Group(title: "Progress", entries: [
            Entry(title: "Copying", selector: #selector(showTransferProgressActive)),
            Entry(title: "Preparing", selector: #selector(showTransferProgressPreparing)),
            Entry(title: "Packing", selector: #selector(showPackFilesProgress)),
        ]),
        Group(title: "Pack & Unpack", entries: [
            Entry(title: "Pack files", selector: #selector(showPackPrompt)),
            Entry(title: "Unpack files", selector: #selector(showUnpackPrompt)),
        ]),
        Group(title: "Delete & Problems", entries: [
            Entry(title: "Move to Trash", selector: #selector(showDeleteTrashConfirm)),
            Entry(title: "Delete permanently", selector: #selector(showDeletePermanentConfirm)),
            Entry(title: "Operation problems", selector: #selector(showOperationProblems)),
        ]),
        Group(title: "Create & Save", entries: [
            Entry(title: "New folder", selector: #selector(showNewFolderPrompt)),
            Entry(title: "Edit new file", selector: #selector(showEditNewFilePrompt)),
            Entry(title: "Save current location", selector: #selector(showSaveLocationPrompt)),
            Entry(title: "No editor chosen", selector: #selector(showNoEditorAlert)),
        ]),
        Group(title: "Select & Filter", entries: [
            Entry(title: "Select by mask", selector: #selector(showSelectMaskPrompt)),
            Entry(title: "Deselect by mask", selector: #selector(showDeselectMaskPrompt)),
            Entry(title: "Show only matching", selector: #selector(showShowMaskPrompt)),
        ]),
        Group(title: "Menus", entries: [
            Entry(title: "Panel context menu", selector: #selector(showPanelContextMenu), together: false),
            Entry(title: "Quick locations menu", selector: #selector(showQuickLocationsMenu), together: false),
        ]),
        Group(title: "Command Line", entries: [
            Entry(title: "Command output", selector: #selector(showCommandOutput)),
            Entry(title: "Command Browser", selector: #selector(showCommandBrowser)),
            Entry(title: "Command error", selector: #selector(showCommandLineError)),
            Entry(title: "History popup", selector: #selector(showCommandHistoryPopup), together: false),
            Entry(title: "Autocomplete popup", selector: #selector(showAutocompletePopup), together: false),
        ]),
        Group(title: "FTP Windows", entries: [
            Entry(title: "Connection Manager", selector: #selector(showFTPConnectionManager)),
            Entry(title: "Connection Settings", selector: #selector(showFTPProfileEditor)),
            Entry(title: "Transfer Queue", selector: #selector(showQueue)),
        ]),
        Group(title: "FTP Prompts", entries: [
            Entry(title: "Password", selector: #selector(showFTPPasswordPrompt)),
            Entry(title: "Key passphrase", selector: #selector(showFTPPassphrasePrompt)),
            Entry(title: "New from URL", selector: #selector(showFTPNewURLPrompt)),
            Entry(title: "New connection folder", selector: #selector(showFTPNewFolderPrompt)),
            Entry(title: "Delete saved connection", selector: #selector(showFTPDeleteConnectionConfirm)),
        ]),
        Group(title: "FTP Alerts", entries: [
            Entry(title: "Certificate trust", selector: #selector(showCertTrustAlert)),
            Entry(title: "SSH host key", selector: #selector(showHostKeyAlert)),
            Entry(title: "Delete on server", selector: #selector(showFTPDeleteOnServerConfirm)),
            Entry(title: "Server message", selector: #selector(showFTPMessage)),
        ]),
        Group(title: "Popups", entries: [
            Entry(title: "Combo box list", selector: #selector(showComboList), together: false),
            Entry(title: "Select box menu", selector: #selector(showSelectMenu), together: false),
            Entry(title: "Location / drive menu", selector: #selector(showLocationMenu), together: false),
            Entry(title: "Find Files: drives", selector: #selector(showFindFilesDrives), together: false),
        ]),
        Group(title: "More Menus", entries: [
            Entry(title: "Synchronize: row menu", selector: #selector(showSyncRowMenu), together: false),
            Entry(title: "Colour scheme actions", selector: #selector(showSchemesMenu), together: false),
            Entry(title: "Remove shortcut", selector: #selector(showRemoveShortcutMenu), together: false),
            Entry(title: "Shortcut row menu", selector: #selector(showShortcutRowMenu), together: false),
            Entry(title: "Menu bar icon menu", selector: #selector(showStatusBarMenu), together: false),
        ]),
        Group(title: "File Panels", entries: [
            Entry(title: "Choose a folder", selector: #selector(showChooseFolderPanel), together: false),
            Entry(title: "Choose an application", selector: #selector(showChooseAppPanel), together: false),
            Entry(title: "Save / export", selector: #selector(showSavePanel), together: false),
        ]),
        Group(title: "More Alerts & States", entries: [
            Entry(title: "Compare: error", selector: #selector(showDiffError)),
            Entry(title: "Compare: binary", selector: #selector(showDiffBinary)),
            Entry(title: "Permissions (several)", selector: #selector(showChmodSeveral)),
            Entry(title: "Delete colour scheme", selector: #selector(showDeleteSchemeConfirm)),
            Entry(title: "Colour scheme name", selector: #selector(showSchemeNamePrompt)),
        ]),
        Group(title: "More FTP & Panel", entries: [
            Entry(title: "New folder on server", selector: #selector(showFTPServerFolderPrompt)),
            Entry(title: "Delete connection folder", selector: #selector(showFTPDeleteFolderConfirm)),
            Entry(title: "Quick search box", selector: #selector(showQuickSearchBox), together: false),
            Entry(title: "Panel hint", selector: #selector(showPanelHint), together: false),
        ]),
        Group(title: "Options Pages", entries: [
            Entry(title: "Options: Command Line", selector: #selector(showCommandLineOptions), together: false),
            Entry(title: "Options: Formats", selector: #selector(showFormatsOptions), together: false),
            Entry(title: "Options: FTP", selector: #selector(showFTPOptions), together: false),
            Entry(title: "Options: Confirmations", selector: #selector(showConfirmationsOptions), together: false),
        ]),
        Group(title: "App & Settings", entries: [
            Entry(title: "Options", selector: #selector(showOptions)),
            Entry(title: "Imported terminal", selector: #selector(showTerminalChangeConfirm)),
            Entry(title: "Settings message", selector: #selector(showSettingsMessage)),
            Entry(title: "About", selector: #selector(showAboutPanel), together: false),
        ]),
    ]

    /// Groups in each column of the palette.
    static let paletteColumns = 4

    /// Closes the gallery's windows, shows `entries`, and lays them out.
    private func open(_ entries: [Entry]) {
        closeAllGalleryWindows()
        for entry in entries { perform(entry.selector) }
        arrangeGalleryColumns()
    }

    /// Opens the windows of group `index` (the palette's "Open group" buttons).
    func openGroup(_ index: Int) {
        guard Self.groups.indices.contains(index) else { return }
        open(Self.groups[index].together)
    }

    /// Opens every window, dialog and alert at once, laid out in columns across the screen
    /// (popups and menus, which open one at a time, are left out).
    @objc public func openAllWindows() {
        open(Self.groups.flatMap(\.together))
    }

    private func arrangeGalleryColumns() {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 20, y: 20, width: 1440, height: 900)
        let colWidth = (screen.width - 40) / 4
        for (colIdx, wins) in groupedGalleryColumns().enumerated() {
            placeGalleryColumn(wins, colX: screen.minX + 10 + CGFloat(colIdx) * colWidth, colWidth: colWidth, screen: screen)
        }
    }

    private func groupedGalleryColumns() -> [[NSWindow]] {
        var cols: [[NSWindow]] = [[], [], [], []]
        for ctrl in activeControllers {
            guard let win = ctrl.window else { continue }
            cols[columnIndex(for: win.title.lowercased())].append(win)
        }
        return cols
    }

    private func columnIndex(for title: String) -> Int {
        if ["find files", "synchronize", "multi-rename", "lister", "compare", "command"].contains(where: { title.contains($0) }) { return 0 }
        if ["copy", "move", "conflict", "transfer", "pack", "queue", "target file"].contains(where: { title.contains($0) }) { return 1 }
        if ["chmod", "permission", "options", "connection", "profile", "problem"].contains(where: { title.contains($0) }) { return 2 }
        return 3
    }

    private func placeGalleryColumn(_ wins: [NSWindow], colX: CGFloat, colWidth: CGFloat, screen: NSRect) {
        var currentY = screen.maxY - 10
        for win in wins {
            let winW = min(win.frame.width, colWidth - 8)
            let winH = win.frame.height
            if currentY - winH < screen.minY { currentY = screen.maxY - 40 }
            let targetX = max(screen.minX, min(colX, screen.maxX - winW))
            let targetY = max(screen.minY, currentY - winH)
            win.setFrameOrigin(NSPoint(x: targetX, y: targetY))
            win.makeKeyAndOrderFront(nil)
            currentY = targetY - 14
        }
    }

    // MARK: - Palette

    /// The palette's window (it stays open through "Close All").
    var paletteWindow: NSWindow? { paletteController?.window }

    /// A floating palette with every window, popup, dialog, alert and menu of the gallery: small groups
    /// in columns, a button for each entry, "Open group" for each group, and Open All / Close All on top.
    static let paletteOnTopKey = "debugPalette.alwaysOnTop"

    /// Whether the palette floats over every other window (remembered; on unless turned off).
    static var paletteOnTop: Bool {
        get { UserDefaults.standard.object(forKey: paletteOnTopKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: paletteOnTopKey) }
    }

    /// "Always on top": the palette floats over the other windows, or takes its turn among them.
    @objc func paletteOnTopToggled(_ sender: NSButton) {
        Self.paletteOnTop = sender.state == .on
        (paletteController?.window as? NSPanel)?.isFloatingPanel = Self.paletteOnTop
    }

    @objc public func showGalleryPalette() {
        if let pc = paletteController {
            pc.window?.makeKeyAndOrderFront(nil)
            return
        }
        let win = NSPanel(contentRect: NSRect(x: 80, y: 150, width: 900, height: 600),
                          styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
        win.title = "UI Debug Palette"
        win.isFloatingPanel = Self.paletteOnTop
        win.hidesOnDeactivate = false
        win.isReleasedWhenClosed = false

        let openAll = paletteButton("Open All", action: #selector(openAllWindows))
        openAll.keyEquivalent = "\r"
        let closeAll = paletteButton("Close All", action: #selector(closeAllGalleryWindows))
        let note = NSTextField(labelWithString: "Popups and menus (◦) open one at a time.")
        note.textColor = .secondaryLabelColor
        let onTop = NSButton(checkboxWithTitle: "Always on top", target: self, action: #selector(paletteOnTopToggled(_:)))
        onTop.state = Self.paletteOnTop ? .on : .off
        let top = NSStackView(views: [openAll, closeAll, note, NSView(), onTop])
        top.spacing = AppWindows.Layout.controlSpacing

        let stack = NSStackView(views: [top, paletteGrid()])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        win.contentView = stack
        top.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32).isActive = true   // the checkbox at the right
        AppWindows.styleButtons(in: win)
        win.setContentSize(stack.fittingSize)

        let pc = NSWindowController(window: win)
        paletteController = pc
        pc.showWindow(nil)
        win.makeKeyAndOrderFront(nil)
    }

    /// The groups, `paletteColumns` to a column, side by side.
    private func paletteGrid() -> NSView {
        let sections = Self.groups.enumerated().map { paletteSection($1, index: $0) }
        let columns = stride(from: 0, to: sections.count, by: Self.paletteColumns).map { start -> NSView in
            let column = NSStackView(views: Array(sections[start..<min(start + Self.paletteColumns, sections.count)]))
            column.orientation = .vertical
            column.alignment = .leading
            column.spacing = 14
            return column
        }
        let row = NSStackView(views: columns)
        row.alignment = .top
        row.spacing = 20
        return row
    }

    /// Width of an entry's button in the palette.
    private static let paletteButtonWidth: CGFloat = 200

    /// A group: its title, "Open group" (when some of its entries open together), and a button per entry.
    private func paletteSection(_ group: Group, index: Int) -> NSView {
        let title = NSTextField(labelWithString: group.title)
        title.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        var headerViews: [NSView] = [title, NSView()]
        if !group.together.isEmpty {
            let openGroup = paletteButton("Open group", action: #selector(paletteOpenGroup(_:)))
            openGroup.controlSize = .small
            openGroup.tag = index
            headerViews.append(openGroup)
        }
        let header = NSStackView(views: headerViews)
        header.widthAnchor.constraint(equalToConstant: Self.paletteButtonWidth).isActive = true
        let buttons = group.entries.map { entry -> NSButton in
            let button = paletteButton(entry.together ? entry.title : "◦ " + entry.title, action: #selector(paletteOpenEntry(_:)))
            button.identifier = NSUserInterfaceItemIdentifier(NSStringFromSelector(entry.selector))
            button.widthAnchor.constraint(equalToConstant: Self.paletteButtonWidth).isActive = true
            return button
        }
        let section = NSStackView(views: [header] + buttons)
        section.orientation = .vertical
        section.alignment = .leading
        section.spacing = 6
        return section
    }

    private func paletteButton(_ title: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        return button
    }

    @objc func paletteOpenEntry(_ sender: NSButton) {
        guard let name = sender.identifier?.rawValue else { return }
        perform(NSSelectorFromString(name))
    }

    @objc func paletteOpenGroup(_ sender: NSButton) { openGroup(sender.tag) }

    // MARK: - Controls

    /// Every control the app uses, in every state (`ControlsShowcase`), in the current colour scheme.
    @objc public func showControlsShowcase() {
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 600), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        win.title = ControlsShowcase.title
        win.isReleasedWhenClosed = false
        let root = ControlsShowcase.content(theme: appDelegate?.commanderView?.settings.theme ?? .standard)
        win.contentView = root
        AppWindows.styleButtons(in: win)
        win.setContentSize(root.fittingSize)
        win.center()
        let controller = NSWindowController(window: win)
        activeControllers.append(controller)
        controller.showWindow(nil)
        win.makeKeyAndOrderFront(nil)
    }

    static func showcaseRows() -> [[NSView]] {
        func row(_ views: NSView...) -> NSStackView {
            let stack = NSStackView(views: views)
            stack.spacing = 8
            return stack
        }
        func apart(_ views: NSView...) -> NSStackView {
            let stack = NSStackView(views: views)
            stack.spacing = 16
            return stack
        }
        func field(_ text: String, placeholder: String = "", enabled: Bool = true) -> NSTextField {
            let f = NSTextField(string: text)
            f.placeholderString = placeholder
            f.isEnabled = enabled
            f.widthAnchor.constraint(equalToConstant: 150).isActive = true
            return f
        }
        let password = NSSecureTextField(string: "secret")
        password.widthAnchor.constraint(equalToConstant: 150).isActive = true
        let disabledPassword = NSSecureTextField(string: "secret")
        disabledPassword.isEnabled = false
        disabledPassword.widthAnchor.constraint(equalToConstant: 150).isActive = true
        let search = NSSearchField()
        search.placeholderString = "Search"
        search.widthAnchor.constraint(equalToConstant: 310).isActive = true
        let combo = NSComboBox()
        combo.addItems(withObjectValues: ["*.txt", "*.swift", "*.md"])
        combo.stringValue = "*.txt"
        combo.widthAnchor.constraint(equalToConstant: 150).isActive = true
        let disabledCombo = NSComboBox()
        disabledCombo.stringValue = "*.md"
        disabledCombo.isEnabled = false
        disabledCombo.widthAnchor.constraint(equalToConstant: 150).isActive = true
        let select = NSPopUpButton()
        select.addItems(withTitles: ["First choice", "Second choice", "Third choice"])
        let pullDown = NSPopUpButton(frame: .zero, pullsDown: true)
        pullDown.addItems(withTitles: ["Actions", "Copy", "Move", "Delete"])
        let disabledSelect = NSPopUpButton()
        disabledSelect.addItems(withTitles: ["Disabled"])
        disabledSelect.isEnabled = false
        let normal = NSButton(title: "Button", target: nil, action: nil)
        let primary = NSButton(title: "Active", target: nil, action: nil)   // the main action: Return presses it
        primary.keyEquivalent = "\r"
        let disabledButton = NSButton(title: "Disabled", target: nil, action: nil)
        disabledButton.isEnabled = false
        func checkbox(_ title: String, _ state: NSControl.StateValue, enabled: Bool = true) -> NSButton {
            let b = NSButton(checkboxWithTitle: title, target: nil, action: nil)
            b.allowsMixedState = state == .mixed
            b.state = state
            b.isEnabled = enabled
            return b
        }
        func radio(_ title: String, on: Bool, enabled: Bool = true) -> NSButton {
            let b = NSButton(radioButtonWithTitle: title, target: nil, action: nil)
            b.state = on ? .on : .off
            b.isEnabled = enabled
            return b
        }
        let segments = NSSegmentedControl(labels: ["Left", "Middle", "Right"], trackingMode: .selectOne, target: nil, action: nil)
        segments.selectedSegment = 0
        let number = field("3")
        number.alignment = .right
        number.widthAnchor.constraint(equalToConstant: 60).isActive = true
        let stepper = NSStepper()
        stepper.integerValue = 3
        let pressedNumber = field("4")
        pressedNumber.alignment = .right
        pressedNumber.widthAnchor.constraint(equalToConstant: 60).isActive = true
        let pressedStepper = NSStepper()
        (pressedStepper.cell as? SquareStepperCell)?.shownPressed = true
        let disabledNumber = field("5", enabled: false)
        disabledNumber.alignment = .right
        disabledNumber.widthAnchor.constraint(equalToConstant: 60).isActive = true
        let disabledStepper = NSStepper()
        disabledStepper.isEnabled = false
        let disabledSegments = NSSegmentedControl(labels: ["On", "Off"], trackingMode: .selectOne, target: nil, action: nil)
        disabledSegments.selectedSegment = 0
        disabledSegments.isEnabled = false
        let disabledDate = DateField()
        disabledDate.dateValue = Date(timeIntervalSince1970: 1_764_806_400)
        disabledDate.isEnabled = false
        let date = DateField()
        date.dateValue = Date(timeIntervalSince1970: 1_764_806_400)
        let well = SquareColorWell()
        well.color = AppWindows.accent
        well.widthAnchor.constraint(equalToConstant: 44).isActive = true
        well.heightAnchor.constraint(equalToConstant: 21).isActive = true
        let textView = NSTextView()
        textView.string = "A text area,\nseveral lines."
        let area = NSScrollView()
        area.documentView = textView
        area.hasVerticalScroller = true
        area.borderType = .bezelBorder
        area.widthAnchor.constraint(equalToConstant: 310).isActive = true
        area.heightAnchor.constraint(equalToConstant: 60).isActive = true
        textView.frame = NSRect(x: 0, y: 0, width: 310, height: 60)
        textView.autoresizingMask = [.width]
        let label = { (s: String) in NSTextField(labelWithString: s) }
        return [
            [label("Text:"), row(field("Text"), field("", placeholder: "Placeholder"))],
            [label("Disabled:"), row(field("Disabled", enabled: false), disabledPassword)],
            [label("Password:"), row(password)],
            [label("Search:"), search],
            [label("Combo box:"), row(combo, disabledCombo)],
            [label("Select:"), row(select, pullDown, disabledSelect)],
            [label("Buttons:"), row(normal, primary, disabledButton)],
            [label("Checkboxes:"), row(checkbox("Off", .off), checkbox("On", .on), checkbox("Mixed", .mixed), checkbox("Disabled", .on, enabled: false))],
            [label("Radio buttons:"), row(radio("One", on: true), radio("Two", on: false), radio("Disabled", on: false, enabled: false))],
            [label("Segments:"), row(segments, disabledSegments)],
            [label("Number:"), apart(row(number, stepper), row(pressedNumber, pressedStepper), row(disabledNumber, disabledStepper))],
            [label("Date:"), row(date, disabledDate)],
            [label("Colour:"), well],
            [label("Text area:"), area],
        ]
    }

    // MARK: - Windows & Tools

    @objc public func showFindFiles() {
        if let ff = appDelegate?.commanderView?.findFiles {
            ff.present()
        } else {
            let ff = FindFilesWindowController(commander: getCommander())
            activeControllers.append(ff)
            ff.present()
        }
    }

    @objc public func showSynchronize() {
        if let sync = appDelegate?.commanderView?.synchronize {
            sync.present()
        } else {
            let sync = SyncWindowController(commander: getCommander())
            activeControllers.append(sync)
            sync.present()
        }
    }

    @objc public func showMultiRename() {
        let commander = getCommander()
        commander.multiRename.present(for: commander.activeView)
    }

    @objc public func showChmodFile() {
        let entry = FileEntry(name: "artcraft-launcher.dmg", url: URL(fileURLWithPath: "/Users/citizen/Downloads/artcraft-launcher.dmg"),
                              kind: .file, size: 20_971_520, modified: Date(), permissions: 0o755)
        let dlg = ChmodDialogController(targets: [entry]) { _ in }
        activeControllers.append(dlg)
        dlg.present()
    }

    @objc public func showChmodFolder() {
        let entry = FileEntry(name: "Application Documents", url: URL(fileURLWithPath: "/Users/citizen/Documents"),
                              kind: .directory, size: 0, modified: Date(), permissions: 0o755)
        let dlg = ChmodDialogController(targets: [entry]) { _ in }
        activeControllers.append(dlg)
        dlg.present()
    }

    @objc public func showLister() {
        let sampleURL = prepareSampleFile(name: "SAMPLE.md", content: """
        # ClassicCommander Lister Preview

        This is a live visual test of the **Lister** window.
        Use `1` (Text), `2` (Binary), `3` (Hex), `4` (Preview) to switch modes.

        ### Features:
        - Monospaced editing font with line wrapping (`w`)
        - Real-time encoding selection
        - Keyboard navigation (`n` / `p`) synchronizing with panels
        - Markdown and text rendering

        | Shortcut | Action |
        | --- | --- |
        | F3 / 3 | Open Lister |
        | Esc / q | Close Lister |
        | n / p | Next / Previous file |
        """)
        let lister = ListerWindowController(files: [sampleURL], index: 0)
        activeControllers.append(lister)
        lister.present()
    }

    @objc public func showDiff() {
        let leftURL = URL(fileURLWithPath: "/Original/server.conf")
        let rightURL = URL(fileURLWithPath: "/Modified/server.conf")
        let diff = DiffWindowController(leftTitle: leftURL.path, rightTitle: rightURL.path)
        let leftLines = [
            "# Server Configuration (v1.0)",
            "port = 8080",
            "host = 127.0.0.1",
            "max_connections = 100",
            "timeout = 30",
            "enable_ssl = false",
            "cache_size = 256MB"
        ]
        let rightLines = [
            "# Server Configuration (v2.0)",
            "port = 8443",
            "host = 0.0.0.0",
            "max_connections = 500",
            "timeout = 60",
            "enable_ssl = true",
            "ssl_cert = /etc/ssl/cert.pem",
            "cache_size = 512MB"
        ]
        diff.show(.text(TextDiff(left: leftLines, right: rightLines)))
        activeControllers.append(diff)
        diff.showWindow(nil)
        diff.window?.makeKeyAndOrderFront(nil)
    }

    @objc public func showOptions() {
        appDelegate?.showOptions()
    }

    @objc public func showFTPConnectionManager() {
        if let ftp = appDelegate?.commanderView?.ftp {
            ftp.managerWindow.present()
        }
    }

    @objc public func showFTPProfileEditor() {
        var profile = FTPProfile()
        profile.name = "Production SFTP Server"
        profile.host = "sftp.production.internal"
        profile.port = 22
        profile.username = "deploy"
        profile.connectionProtocol = .sftp
        let editor = FTPProfileEditorController(profile: profile, password: "sample_password", folders: ["Websites", "Databases", "Backups"], isNew: false)
        editor.window?.center()
        editor.onCancel = { [weak editor] in editor?.close() }
        editor.onSave = { [weak editor] (saved: FTPProfile, pw: String?) in editor?.close() }
        activeControllers.append(editor)
        editor.showWindow(nil)
        editor.window?.makeKeyAndOrderFront(nil)
    }

    @objc public func showQueue() {
        if let ftp = appDelegate?.commanderView?.ftp {
            ftp.transfersWindow.present()
        }
    }

    // MARK: - Transfer & Operation Popups

    @objc public func showCopyDialog() {
        let entry = FileEntry(name: "wolfs.mp4", url: URL(fileURLWithPath: "/Movies/wolfs.mp4"),
                              kind: .file, size: 1_101_493_179, modified: Date(), permissions: 0o644)
        let question = FileCommands.question(verb: "Copy", items: [entry], target: "/Volumes/BB/movies/")
        let dlg = TransferDialogController(question: question, sizeFormat: .readable)
        activeControllers.append(dlg)
        dlg.showWindow(nil)
        dlg.window?.makeKeyAndOrderFront(nil)
    }

    @objc public func showMoveDialog() {
        let entry = FileEntry(name: "superman.mp4", url: URL(fileURLWithPath: "/Movies/superman.mp4"),
                              kind: .file, size: 2_785_283_877, modified: Date(), permissions: 0o644)
        let question = FileCommands.question(verb: "Move", items: [entry], target: "/Volumes/BB/movies/")
        let dlg = TransferDialogController(question: question, sizeFormat: .readable)
        activeControllers.append(dlg)
        dlg.showWindow(nil)
        dlg.window?.makeKeyAndOrderFront(nil)
    }

    @objc public func showConflictDialog() {
        let conflict = TransferConflict(
            source: .local(URL(fileURLWithPath: "/Users/citizen/dwhelper/scripts/.DS_Store")),
            target: .local(URL(fileURLWithPath: "/Users/citizen/Downloads/scripts/.DS_Store")),
            sourceSize: 6148,
            sourceDate: Date(),
            targetSize: 6148,
            targetDate: Date().addingTimeInterval(-3600)
        )
        let dlg = ConflictDialogController(conflict: conflict, sizeFormat: .readable)
        activeControllers.append(dlg)
        if let win = dlg.window { AppWindows.place(win) }
        dlg.showWindow(nil)
        dlg.window?.makeKeyAndOrderFront(nil)
    }

    @objc public func showTransferProgressActive() {
        let item1 = TransferItem(source: .local(URL(fileURLWithPath: "/dwhelper/scripts/.DS_Store")),
                                 destination: .local(URL(fileURLWithPath: "/Downloads/scripts/.DS_Store")),
                                 size: 6148, isFolder: false)
        let item2 = TransferItem(source: .local(URL(fileURLWithPath: "/dwhelper/scripts/build.sh")),
                                 destination: .local(URL(fileURLWithPath: "/Downloads/scripts/build.sh")),
                                 size: 8452, isFolder: false)
        let job = TransferJob(title: "Copying 2 files", items: [item1, item2], isMove: false)
        job.state = .running
        job.started = Date().addingTimeInterval(-10)
        job.active.insert(0)
        job.partial[0] = 3074
        let pw = TransferProgressWindowController(job: job) {}
        activeControllers.append(pw)
        pw.present()
    }

    @objc public func showTransferProgressPreparing() {
        let cancel = CancelFlag()
        let pw = TransferProgressWindowController(title: "Copying", from: "/Users/citizen/Projects", to: "/Volumes/Backup/Projects", cancelFlag: cancel) {}
        activeControllers.append(pw)
        pw.present()
    }

    @objc public func showPackFilesProgress() {
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 116), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        win.title = AppWindows.title("Pack Files")
        AppWindows.style(win)
        let content = NSView()
        let label = NSTextField(labelWithString: "Packing release-archive.zip…")
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.lineBreakMode = .byTruncatingMiddle
        let bar = NSProgressIndicator()
        bar.style = .bar
        bar.isIndeterminate = true
        bar.startAnimation(nil)
        let cancelBtn = NSButton(title: "Cancel", target: win, action: #selector(NSWindow.performClose(_:)))
        cancelBtn.bezelStyle = .rounded
        cancelBtn.keyEquivalent = "\u{1b}"
        cancelBtn.widthAnchor.constraint(greaterThanOrEqualToConstant: AppWindows.Layout.buttonMinWidth).isActive = true
        let btnRow = NSStackView(views: [NSView(), cancelBtn])
        let m = AppWindows.Layout.margin
        let stack = NSStackView(views: [label, bar, btnRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = AppWindows.Layout.controlSpacing
        stack.edgeInsets = NSEdgeInsets(top: m, left: m, bottom: m, right: m)
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            content.widthAnchor.constraint(equalToConstant: 400),
            label.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -m * 2),
            bar.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -m * 2),
            btnRow.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -m * 2),
        ])
        win.contentView = content
        AppWindows.place(win)
        let wc = NSWindowController(window: win)
        activeControllers.append(wc)
        win.makeKeyAndOrderFront(nil)
    }

    @objc public func showSyncConfirmation() {
        let f1 = SyncFileInfo(url: URL(fileURLWithPath: "/Left/photo1.jpg"), size: 2_450_000, modified: Date(), isDirectory: false)
        let f2 = SyncFileInfo(url: URL(fileURLWithPath: "/Right/notes.md"), size: 8192, modified: Date().addingTimeInterval(-3600), isDirectory: false)
        let f3 = SyncFileInfo(url: URL(fileURLWithPath: "/Left/temp.cache"), size: 14_000, modified: Date(), isDirectory: false)

        let row1 = SyncRow(path: "photo1.jpg", left: f1, right: nil, state: .leftOnly, action: .copyToRight, recommended: .copyToRight)
        let row2 = SyncRow(path: "notes.md", left: nil, right: f2, state: .rightOnly, action: .copyToLeft, recommended: .copyToLeft)
        let row3 = SyncRow(path: "temp.cache", left: f3, right: nil, state: .different, action: .deleteLeft, recommended: .deleteLeft)

        let cfg = SyncConfiguration(left: URL(fileURLWithPath: "/Left"), right: URL(fileURLWithPath: "/Right"))
        let plan = SyncPlan(rows: [row1, row2, row3], config: cfg)
        let conf = SyncConfirmationController(plan: plan, config: cfg)
        activeControllers.append(conf)
        conf.showWindow(nil)
        conf.window?.makeKeyAndOrderFront(nil)
    }

    @objc public func showRenameCopyPrompt() {
        showText(title: "Rename", message: "New name for the copy of “.DS_Store”:", defaultValue: ".DS_Store (2)", okTitle: "Rename")
    }

    // MARK: - Pack & Unpack

    @objc public func showPackPrompt() {
        showText(title: "Pack Files", message: "Pack 3 files and 1 folder to:", defaultValue: "/Volumes/BB/release-archive.zip", okTitle: "Pack")
    }

    @objc public func showUnpackPrompt() {
        showModelessAlert(AlertPrompts.unpackAlert(archiveName: "release-archive.zip", defaultTarget: "/Users/citizen/Downloads").0)
    }

    // MARK: - Delete & Problems

    @objc public func showDeleteTrashConfirm() {
        showModelessAlert(AlertPrompts.confirmAlert(title: "Delete", message: "Move 4 files to the Trash?", okTitle: "Move to Trash"))
    }

    @objc public func showDeletePermanentConfirm() {
        showModelessAlert(AlertPrompts.confirmAlert(
            title: "Delete permanently",
            message: "Permanently delete 4 files?\nThey don't go to the Trash and can't be restored.", okTitle: "Delete Permanently"))
    }

    @objc public func showOperationProblems() {
        var report = OperationReport()
        report.errors = [
            "/Volumes/BB/system/config.sys: Permission denied",
            "/Volumes/Backup/photos: The volume is read-only",
            "build.sh: Connection reset by peer",
        ]
        showModelessAlert(AlertPrompts.problemsAlert(title: "Copy problems", report: report))
    }

    // MARK: - Create & Save

    @objc public func showNewFolderPrompt() {
        showText(title: "New Folder", message: "New folder (directory):", defaultValue: "", okTitle: "Create")
    }

    @objc public func showEditNewFilePrompt() {
        showText(title: "Edit New File", message: "File name (any extension):", defaultValue: "notes.txt", okTitle: "Edit")
    }

    @objc public func showSaveLocationPrompt() {
        showText(title: "Save Current Location", message: "Name for /Users/citizen/Documents in the quick locations:",
                 defaultValue: "Documents", okTitle: "Save")
    }

    @objc public func showNoEditorAlert() {
        showModelessAlert(CommanderView.noEditorAlert())
    }

    // MARK: - Select & Filter

    @objc public func showSelectMaskPrompt() {
        showText(title: "Select Files", message: "Select files matching (e.g. *.txt;*.jpg — end a mask with / for folders):",
                 defaultValue: "*.*", okTitle: "Select")
    }

    @objc public func showDeselectMaskPrompt() {
        showText(title: "Deselect Files", message: "Deselect files matching (e.g. *.txt;*.jpg — end a mask with / for folders):",
                 defaultValue: "*.tmp;*.bak", okTitle: "Deselect")
    }

    @objc public func showShowMaskPrompt() {
        showModelessAlert(CommanderView.showMaskAlert(current: "*.* | *.tmp *.log").0)
    }

    // MARK: - Menus

    /// The panel's context menu (right click) at the middle of the active panel. Nothing chosen
    /// in it is done: the gallery only shows it.
    @objc public func showPanelContextMenu() {
        let panel = getCommander().activeView
        showMenu(getCommander().contextMenu(for: panel), at: NSPoint(x: panel.bounds.midX, y: panel.bounds.midY), in: panel)
    }

    /// The quick locations (hotlist) menu under the top of the active panel.
    @objc public func showQuickLocationsMenu() {
        let commander = getCommander()
        let panel = commander.activeView
        showMenu(commander.hotlistMenu(for: commander.model.activeSide), at: NSPoint(x: 0, y: panel.isFlipped ? 0 : panel.bounds.maxY), in: panel)
    }

    private func showMenu(_ menu: NSMenu, at point: NSPoint, in view: NSView) {
        if let poppedUp = Modal.poppedUp { return poppedUp(menu) }
        guard let window = view.window else { return NSSound.beep() }
        let screenPoint = window.convertPoint(toScreen: view.convert(point, to: nil))
        HeldMenu(menu, at: screenPoint, appearance: view.effectiveAppearance).run(performing: false)
    }

    // MARK: - Command Line

    @objc public func showCommandOutput() {
        let command = "swift build --product ClassicCommander"
        let output = CommandOutputWindowController(command: command)
        output.beginRunning(command: command)
        output.appendOutput("\u{1B}[1mBuilding for debugging...\u{1B}[0m\n[1/3] Compiling App UIGallery.swift\n", isError: false)
        output.appendOutput("warning: variable 'x' was never used\n", isError: true)
        output.appendOutput("\u{1B}[32mBuild complete!\u{1B}[0m (4.21s)\n", isError: false)
        output.finish(exitCode: 0)
        activeControllers.append(output)
        output.showWindow(nil)
        output.window?.makeKeyAndOrderFront(nil)
    }

    @objc public func showCommandBrowser() {
        let commands = [
            UserDefinedCommand(name: "em_gitstatus", command: "/usr/bin/git", parameters: "status", workingDirectory: "%P"),
            UserDefinedCommand(name: "em_zipsel", command: "/usr/bin/zip", parameters: "-r archive.zip %S"),
        ]
        let browser = CommandBrowserWindowController(commands: commands, onCommandsChange: { _ in }, onExecuteCommand: { _ in })
        activeControllers.append(browser)
        browser.present(commands: commands)
    }

    @objc public func showCommandLineError() {
        showModelessAlert(CommandLineController.errorAlert("Unknown internal command: cm_FooBar"))
    }

    @objc public func showCommandHistoryPopup() {
        historyPopup.show(entries: ["git status", "ls -la", "open .", "swift build", "make coverage"], relativeTo: popupHostField())
    }

    @objc public func showAutocompletePopup() {
        let candidates = ["Applications/", "Desktop/", "Documents/", "Downloads/", "notes.txt"].map {
            CommandAutocomplete.Candidate(display: $0, insertion: $0, isDirectory: $0.hasSuffix("/"))
        }
        autocompletePopup.show(suggestions: candidates, relativeTo: popupHostField())
    }

    /// A small window with a command field for the list popups to open from.
    private func popupHostField() -> NSTextField {
        popupHost(NSTextField(string: "cd ~/D"), title: "Command Line")
    }

    /// A small window holding `field`, for a popup to open from.
    private func popupHost<Field: NSView>(_ field: Field, title: String) -> Field {
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 60), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        win.title = AppWindows.title(title)
        win.isReleasedWhenClosed = false
        AppWindows.style(win)
        let root = NSStackView(views: [field])
        root.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        field.widthAnchor.constraint(equalToConstant: 480).isActive = true
        win.contentView = root
        AppWindows.place(win)
        let controller = NSWindowController(window: win)
        activeControllers.append(controller)
        win.makeKeyAndOrderFront(nil)
        root.layoutSubtreeIfNeeded()
        return field
    }

    // MARK: - Popups & Menus

    @objc public func showComboList() {
        let combo = popupHost(NSComboBox(), title: "Combo Box")
        combo.addItems(withObjectValues: ["*.*", "*.txt;*.md", "*.jpg;*.png", "* | *.tmp"])
        combo.stringValue = "*.*"
        _ = ComboList.open(for: combo)
    }

    @objc public func showSelectMenu() {
        let popup = popupHost(NSPopUpButton(), title: "Select Box")
        popup.addItems(withTitles: ["day(s)", "week(s)", "month(s)", "year(s)"])
        popup.performClick(nil)
    }

    @objc public func showLocationMenu() {
        getCommander().showLocationMenu(for: .left)
    }

    @objc public func showFindFilesDrives() {
        let ff = FindFilesWindowController(commander: getCommander())
        activeControllers.append(ff)
        ff.present()
        clickButton("Drives", in: ff.window)
    }

    @objc public func showSyncRowMenu() {
        let sync = SyncWindowController(commander: getCommander())
        activeControllers.append(sync)
        sync.present()
        let menu = NSMenu(title: "Synchronize")
        sync.fillContextMenu(menu)
        showMenu(menu, at: NSPoint(x: 40, y: 40), in: sync.table)
    }

    @objc public func showSchemesMenu() {
        guard let options = optionsWindow(page: "Appearance") else { return NSSound.beep() }
        showMenu(options.schemesMenu(), at: NSPoint(x: 40, y: 40), in: options.window!.contentView!)
    }

    @objc public func showRemoveShortcutMenu() {
        guard let options = optionsWindow(page: "Shortcuts") else { return NSSound.beep() }
        let page = options.shortcutsPage
        page.select(.parentFolder)
        showMenu(page.makeRemoveMenu(for: page.bindings.keys(for: .parentFolder)), at: NSPoint(x: 40, y: 40), in: page)
    }

    @objc public func showShortcutRowMenu() {
        guard let options = optionsWindow(page: "Shortcuts") else { return NSSound.beep() }
        showMenu(options.shortcutsPage.rowMenu(at: 0), at: NSPoint(x: 40, y: 40), in: options.shortcutsPage)
    }

    @objc public func showStatusBarMenu() {
        guard let menu = appDelegate?.statusBarController?.currentMenu else { return NSSound.beep() }
        showMenu(menu, at: NSPoint(x: 40, y: 40), in: getCommander())
    }

    @objc public func showCommandLineOptions() {
        _ = optionsWindow(page: "Command Line")
    }

    @objc public func showFormatsOptions() {
        _ = optionsWindow(page: "Formats")
    }

    @objc public func showFTPOptions() {
        _ = optionsWindow(page: "FTP")
    }

    @objc public func showConfirmationsOptions() {
        _ = optionsWindow(page: "Confirmations")
    }

    /// Options, open on one of its pages (by title); nil without the app (as in some tests).
    private func optionsWindow(page: String) -> OptionsWindowController? {
        guard let app = appDelegate else { return nil }
        app.showOptions()
        app.optionsController.showPage(app.optionsController.pageIndex(for: page) ?? 0)
        return app.optionsController
    }

    @objc public func showQuickSearchBox() {
        let commander = getCommander()
        commander.quickSearch.open(in: commander.activeView, mode: .search, text: "rea")
    }

    @objc public func showPanelHint() {
        getCommander().showHint("No editor could be started: /usr/local/bin/subl", duration: 4)
    }

    /// Presses the button titled `title` in `window`, as a click would.
    private func clickButton(_ title: String, in window: NSWindow?) {
        func find(_ view: NSView) -> NSButton? {
            if let b = view as? NSButton, b.title == title { return b }
            return view.subviews.lazy.compactMap(find).first
        }
        window?.contentView.flatMap(find)?.performClick(nil)
    }

    // MARK: - File Panels

    @objc public func showChooseFolderPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Search Here"
        Modal.choose(panel, for: popupHostField().window) { _ in }
    }

    @objc public func showChooseAppPanel() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.prompt = "Open With"
        Modal.choose(panel, for: popupHostField().window) { _ in }
    }

    @objc public func showSavePanel() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "ClassicCommander Settings.json"
        panel.prompt = "Export"
        Modal.choose(panel, for: popupHostField().window) { _ in }
    }

    // MARK: - More Alerts & States

    @objc public func showDiffError() {
        let diff = DiffWindowController(leftTitle: "/Original/photo.raw", rightTitle: "/Modified/photo.raw")
        diff.showError("Cannot compare: /Modified/photo.raw could not be read (permission denied).")
        activeControllers.append(diff)
        diff.showWindow(nil)
    }

    @objc public func showDiffBinary() {
        let diff = DiffWindowController(leftTitle: "/Original/app.bin", rightTitle: "/Modified/app.bin")
        diff.show(.binary(identical: false, firstDifference: 1234))
        activeControllers.append(diff)
        diff.showWindow(nil)
    }

    @objc public func showChmodSeveral() {
        let entries = [
            FileEntry(name: "notes.txt", url: URL(fileURLWithPath: "/Users/citizen/notes.txt"), kind: .file, size: 812, modified: Date(), permissions: 0o644),
            FileEntry(name: "run.sh", url: URL(fileURLWithPath: "/Users/citizen/run.sh"), kind: .file, size: 120, modified: Date(), permissions: 0o755),
            FileEntry(name: "Projects", url: URL(fileURLWithPath: "/Users/citizen/Projects"), kind: .directory, size: 0, modified: Date(), permissions: 0o700),
        ]
        let dlg = ChmodDialogController(targets: entries) { _ in }
        activeControllers.append(dlg)
        dlg.present()
    }

    @objc public func showDeleteSchemeConfirm() {
        showModelessAlert(OptionsWindowController.deleteSchemeAlert(name: "Midnight Blue"))
    }

    @objc public func showSchemeNamePrompt() {
        showText(title: "Save Scheme As", message: "Name of the new colour scheme:", defaultValue: "Midnight Blue", okTitle: "Save")
    }

    @objc public func showFTPServerFolderPrompt() {
        showText(title: "New Folder", message: "New folder (directory) on the server:", defaultValue: "releases", okTitle: "OK")
    }

    @objc public func showFTPDeleteFolderConfirm() {
        showModelessAlert(FTPConnectionManagerController.deleteAlert(folder: "Websites", profileName: nil))
    }

    // MARK: - FTP Prompts & Alerts

    @objc public func showFTPPasswordPrompt() {
        var profile = FTPProfile()
        profile.host = "ftp.example.com"
        profile.username = "deploy"
        profile.security = .none
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 21))
        showModelessAlert(FTPConnectionManagerController.passwordAlert(for: profile, field: field))
    }

    @objc public func showFTPPassphrasePrompt() {
        var profile = FTPProfile()
        profile.host = "sftp.example.com"
        profile.connectionProtocol = .sftp
        profile.sshAuth = .keyFile
        profile.keyFile = "~/.ssh/id_ed25519"
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 21))
        showModelessAlert(FTPConnectionManagerController.passwordAlert(for: profile, field: field))
    }

    @objc public func showFTPNewURLPrompt() {
        showModelessAlert(FTPConnectionManagerController.newURLAlert().0)
    }

    @objc public func showFTPNewFolderPrompt() {
        showModelessAlert(FTPConnectionManagerController.newFolderAlert().0)
    }

    @objc public func showFTPDeleteConnectionConfirm() {
        showModelessAlert(FTPConnectionManagerController.deleteAlert(folder: nil, profileName: "Production SFTP Server"))
    }

    @objc public func showCertTrustAlert() {
        showModelessAlert(FTPController.trustAlert(summary: """
        Server: ftp.example.com (port 21)
        Problem: The certificate expired on 2026-10-15
        Issuer: Let's Encrypt R3
        SHA-256: 3A:5B:C8:41:9E:52:19:D4:E8:22:15:AC…
        """))
    }

    @objc public func showHostKeyAlert() {
        showModelessAlert(FTPController.hostKeyAlert(text: """
        Server: sftp.example.com (port 22)
        Key type: ED25519 (256 bit)
        Fingerprint: SHA256:4d82f7c00643ea1824c77609a84b067d983415eb…
        """))
    }

    @objc public func showFTPDeleteOnServerConfirm() {
        showModelessAlert(AlertPrompts.confirmAlert(
            title: "Delete on server",
            message: "Permanently delete 2 files from sftp.example.com/var/www?\nThis cannot be undone (there is no Trash on the server).",
            okTitle: "Delete"))
    }

    @objc public func showFTPMessage() {
        showModelessAlert(FTPController.messageAlert(title: "Connect", text: "Could not connect to ftp.example.com:21: Connection refused."))
    }

    // MARK: - Find Files & Synchronize alerts

    /// Find Files with the date calendar open (its own window: the app's Find Files keeps its settings).
    @objc public func showFindFilesCalendar() {
        let ff = FindFilesWindowController(commander: getCommander())
        activeControllers.append(ff)
        ff.present()
        ff.tabs.selectTabViewItem(at: 1)
        if ff.dateBetweenBox.state == .off { ff.dateBetweenBox.performClick(nil) }
        ff.dateCalendar.show(for: ff.dateFromPicker)
    }

    /// The sheet Find Files shows for a search it can't start.
    @objc public func showFindFilesError() {
        let alert = NSAlert()
        alert.messageText = "Find Files"
        alert.informativeText = "The folder /Volumes/Missing does not exist."
        showModelessAlert(alert)
    }

    @objc public func showCopyPropertiesConfirm() {
        showModelessAlert(SyncWindowController.copyPropertiesAlert(toRight: true, files: 3))
    }

    // MARK: - App & Settings

    @objc public func showTerminalChangeConfirm() {
        showModelessAlert(OptionsWindowController.terminalChangeAlert(command: "/Applications/iTerm.app --args cd %P"))
    }

    @objc public func showSettingsMessage() {
        showModelessAlert(OptionsWindowController.reportAlert("The settings file could not be read: it is not valid JSON."))
    }

    @objc public func showAboutPanel() {
        AboutWindowController.shared.present()
        if !activeControllers.contains(AboutWindowController.shared) {
            activeControllers.append(AboutWindowController.shared)
        }
    }

    // MARK: - Alerts

    /// Shows an alert as the app does, but without blocking: any of its buttons closes it.
    private func showModelessAlert(_ alert: NSAlert) {
        var winRef: NSWindow?
        let win = Modal.dialogWindow(for: alert) { _ in
            winRef?.performClose(nil)
        }
        winRef = win
        let wc = NSWindowController(window: win)
        activeControllers.append(wc)
        AppWindows.place(win)
        win.makeKeyAndOrderFront(nil)
    }

    /// The app's one-line text prompt.
    private func showText(title: String, message: String, defaultValue: String, okTitle: String) {
        showModelessAlert(AlertPrompts.textAlert(title: title, message: message, defaultValue: defaultValue, okTitle: okTitle).0)
    }

    // MARK: - Helpers

    private func prepareSampleFile(name: String, content: String) -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("CC-Gallery-\(name)")
        try? content.data(using: .utf8)?.write(to: url)
        tempFiles.append(url)
        return url
    }
}
