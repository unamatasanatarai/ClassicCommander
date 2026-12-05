import AppKit

/// Command Browser for viewing internal `cm_` commands and managing user-defined `em_` commands.
public final class CommandBrowserWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    /// Saves the edited user commands wherever the browser was opened from (the main window or Options).
    private let onCommandsChange: ([UserDefinedCommand]) -> Void
    private let onExecuteCommand: (String) -> Void

    private let tabs = NSSegmentedControl(labels: ["User Commands (em_)", "Internal Commands (cm_)"], trackingMode: .selectOne, target: nil, action: nil)
    private let tableView = NSTableView()
    private let scrollView = NSScrollView()

    // Editor fields for em_ commands
    private let nameField = NSTextField()
    private let commandField = NSTextField()
    private let browseButton = NSButton(title: ">>", target: nil, action: nil)
    private let paramsField = NSTextField()
    private let workDirField = NSTextField()
    private let modePopup = NSPopUpButton()
    private let addButton = NSButton(title: "New", target: nil, action: nil)
    private let saveButton = NSButton(title: "Save", target: nil, action: nil)
    private let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)
    private let deleteButton = NSButton(title: "Delete", target: nil, action: nil)
    private let testButton = NSButton(title: "Run / Test", target: nil, action: nil)
    private let macroHint = NSTextField(wrappingLabelWithString: "Macros: %P active dir  %T inactive dir  %N active file  %M inactive file  %S selected  %R inactive selected  %L list file  %O name  %E ext")

    private var userCommands: [UserDefinedCommand] = []
    private var showingInternal = false

    public init(commands: [UserDefinedCommand], onCommandsChange: @escaping ([UserDefinedCommand]) -> Void,
                onExecuteCommand: @escaping (String) -> Void) {
        self.onCommandsChange = onCommandsChange
        self.onExecuteCommand = onExecuteCommand
        self.userCommands = commands

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 460),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = AppWindows.title("Command Browser")
        win.center()
        super.init(window: win)
        setupUI()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func setupUI() {
        guard let root = window?.contentView else { return }

        tabs.selectedSegment = 0
        tabs.target = self
        tabs.action = #selector(tabChanged)
        tabs.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(tabs)

        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        col.width = 220
        tableView.addTableColumn(col)
        tableView.headerView = nil
        tableView.dataSource = self
        tableView.delegate = self

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(scrollView)

        addButton.bezelStyle = .rounded
        addButton.target = self
        addButton.action = #selector(newCommand)

        deleteButton.bezelStyle = .rounded
        deleteButton.target = self
        deleteButton.action = #selector(deleteCommand)

        let leftButtons = NSStackView(views: [addButton, deleteButton])
        leftButtons.orientation = .horizontal
        leftButtons.spacing = 8
        leftButtons.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(leftButtons)

        let formStack = NSStackView()
        formStack.orientation = .vertical
        formStack.alignment = .leading
        formStack.spacing = 10
        formStack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(formStack)

        func makeLabeled(_ label: String, view: NSView) -> NSStackView {
            let lbl = NSTextField(labelWithString: label)
            lbl.font = .systemFont(ofSize: 11.5, weight: .medium)
            let s = NSStackView(views: [lbl, view])
            s.orientation = .vertical
            s.alignment = .leading
            s.spacing = 4
            return s
        }

        nameField.placeholderString = "em_mycommand"
        commandField.placeholderString = "/usr/bin/diff or /Applications/MyApp.app"
        browseButton.bezelStyle = .rounded
        browseButton.widthAnchor.constraint(equalToConstant: 40).isActive = true
        browseButton.toolTip = "Choose the executable or application"
        browseButton.setAccessibilityLabel(browseButton.toolTip)
        browseButton.target = self
        browseButton.action = #selector(browseCommand)

        let cmdRow = NSStackView(views: [commandField, browseButton])
        cmdRow.orientation = .horizontal
        cmdRow.spacing = 8

        paramsField.placeholderString = "-r %P %T"
        workDirField.placeholderString = "(Optional — defaults to active panel)"
        for mode in CommandLineExecutionMode.allCases {
            modePopup.addItem(withTitle: mode.label)
        }

        macroHint.font = .systemFont(ofSize: 11)
        macroHint.textColor = .secondaryLabelColor
        macroHint.maximumNumberOfLines = 3

        let nameGroup = makeLabeled("Command name (em_…):", view: nameField)
        let cmdGroup = makeLabeled("Executable or application:", view: cmdRow)
        let paramsGroup = makeLabeled("Parameters:", view: paramsField)
        let workDirGroup = makeLabeled("Working directory:", view: workDirField)
        let modeGroup = makeLabeled("Execution mode:", view: modePopup)

        for v in [nameGroup, cmdGroup, paramsGroup, workDirGroup, modeGroup, macroHint] {
            formStack.addArrangedSubview(v)
        }
        NSLayoutConstraint.activate([
            nameField.widthAnchor.constraint(equalTo: formStack.widthAnchor),
            cmdRow.widthAnchor.constraint(equalTo: formStack.widthAnchor),
            paramsField.widthAnchor.constraint(equalTo: formStack.widthAnchor),
            workDirField.widthAnchor.constraint(equalTo: formStack.widthAnchor),
            macroHint.widthAnchor.constraint(equalTo: formStack.widthAnchor),
        ])

        cancelButton.bezelStyle = .rounded
        cancelButton.keyEquivalent = "\u{1b}"
        cancelButton.target = self
        cancelButton.action = #selector(cancelClicked)

        saveButton.bezelStyle = .rounded
        saveButton.keyEquivalent = "\r"
        saveButton.target = self
        saveButton.action = #selector(saveCommand)

        testButton.bezelStyle = .rounded
        testButton.target = self
        testButton.action = #selector(testCommand)

        let rightButtons = NSStackView(views: [cancelButton, saveButton, testButton])
        rightButtons.orientation = .horizontal
        rightButtons.spacing = 8
        rightButtons.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(rightButtons)

        NSLayoutConstraint.activate([
            tabs.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            tabs.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),

            scrollView.topAnchor.constraint(equalTo: tabs.bottomAnchor, constant: 12),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            scrollView.widthAnchor.constraint(equalToConstant: 230),
            scrollView.bottomAnchor.constraint(equalTo: leftButtons.topAnchor, constant: -12),

            formStack.topAnchor.constraint(equalTo: scrollView.topAnchor),
            formStack.leadingAnchor.constraint(equalTo: scrollView.trailingAnchor, constant: 18),
            formStack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),

            leftButtons.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            leftButtons.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),

            rightButtons.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            rightButtons.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),
        ])

        if !userCommands.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            loadSelected()
        }
    }

    @objc private func cancelClicked() {
        window?.close()
    }

    @objc private func tabChanged() {
        showingInternal = tabs.selectedSegment == 1
        let editable = !showingInternal
        for v: NSControl in [nameField, commandField, paramsField, workDirField, modePopup, browseButton, addButton, saveButton, deleteButton] {
            v.isEnabled = editable
        }
        tableView.reloadData()
        if tableView.numberOfRows > 0 {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            loadSelected()
        }
    }

    @objc private func newCommand() {
        let item = UserDefinedCommand(name: "em_custom\(userCommands.count + 1)", command: "")
        userCommands.append(item)
        persist()
        reload(selecting: userCommands.count - 1)
    }

    @objc private func saveCommand() {
        guard !showingInternal else { return }
        let row = tableView.selectedRow
        let rawName = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawName.isEmpty else { NSSound.beep(); return }
        let canonical = rawName.lowercased().hasPrefix("em_") ? rawName : "em_" + rawName
        let mode = CommandLineExecutionMode.allCases[max(0, modePopup.indexOfSelectedItem)]
        let updated = UserDefinedCommand(
            name: canonical,
            command: commandField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines),
            parameters: paramsField.stringValue,
            workingDirectory: workDirField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines),
            executionMode: mode
        )
        if row >= 0, row < userCommands.count {
            userCommands[row] = updated
        } else {
            userCommands.append(updated)
        }
        persist()
        reload(selecting: row >= 0 ? row : userCommands.count - 1)
    }

    @objc private func deleteCommand() {
        guard !showingInternal else { return }
        let row = tableView.selectedRow
        guard row >= 0, row < userCommands.count else { return }
        userCommands.remove(at: row)
        persist()
        reload(selecting: min(row, userCommands.count - 1))
    }

    @objc private func browseCommand() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        Modal.choose(panel, for: window) { [weak self] urls in
            if let url = urls.first { self?.commandField.stringValue = url.path }
        }
    }

    @objc private func testCommand() {
        let row = tableView.selectedRow
        if showingInternal {
            guard row >= 0, row < InternalCommandDispatcher.allCommandNames.count else { return }
            onExecuteCommand(InternalCommandDispatcher.allCommandNames[row])
        } else {
            saveCommand()
            guard row >= 0, row < userCommands.count else { return }
            onExecuteCommand(userCommands[row].canonicalName)
        }
    }

    /// Reloading the list drops its selection: select `row` again (none when out of range), then show it.
    private func reload(selecting row: Int) {
        tableView.reloadData()
        if row >= 0, row < tableView.numberOfRows {
            tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        loadSelected()
    }

    private func persist() {
        onCommandsChange(userCommands)
    }

    /// Shows the commands as they are now (they may have changed since the window was last open).
    public func present(commands: [UserDefinedCommand]) {
        if commands != userCommands {
            let row = tableView.selectedRow
            userCommands = commands
            reload(selecting: min(row, commands.count - 1))
        }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    private func loadSelected() {
        let row = tableView.selectedRow
        if showingInternal {
            nameField.stringValue = (row >= 0 && row < InternalCommandDispatcher.allCommandNames.count)
                ? InternalCommandDispatcher.allCommandNames[row] : ""
            commandField.stringValue = "(Built-in ClassicCommander internal command)"
            paramsField.stringValue = ""
            workDirField.stringValue = ""
            return
        }
        guard row >= 0, row < userCommands.count else {
            nameField.stringValue = ""
            commandField.stringValue = ""
            paramsField.stringValue = ""
            workDirField.stringValue = ""
            return
        }
        let cmd = userCommands[row]
        nameField.stringValue = cmd.canonicalName
        commandField.stringValue = cmd.command
        paramsField.stringValue = cmd.parameters
        workDirField.stringValue = cmd.workingDirectory
        if let idx = CommandLineExecutionMode.allCases.firstIndex(of: cmd.executionMode) {
            modePopup.selectItem(at: idx)
        }
    }

    public func numberOfRows(in tableView: NSTableView) -> Int {
        showingInternal ? InternalCommandDispatcher.allCommandNames.count : userCommands.count
    }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        // The name in the middle of its row's height (a bare label would sit at the row's top).
        let name = showingInternal ? InternalCommandDispatcher.allCommandNames[row] : userCommands[row].canonicalName
        return ListPopup.cell(in: tableView, identifier: "cbCell", text: name, truncation: .byTruncatingTail)
    }

    public func tableViewSelectionDidChange(_ notification: Notification) {
        loadSelected()
    }
}
