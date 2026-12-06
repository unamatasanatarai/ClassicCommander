import AppKit

/// Command Browser for viewing internal `cm_` commands and managing user-defined `em_` commands.
public final class CommandBrowserWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    /// Saves the edited user commands wherever the browser was opened from (the main window or Options).
    private let onCommandsChange: ([UserDefinedCommand]) -> Void
    private let onExecuteCommand: (String) -> Void

    private let tabs = UI.segments(["User Commands (em_)", "Internal Commands (cm_)"])
    private let tableView = NSTableView()
    private lazy var scrollView = ListView(table: tableView, columns: [.init("name", width: 220, sortable: false)],
                                           header: false, alternating: false)

    // Editor fields for em_ commands
    private let nameField = UI.textField()
    /// The executable or application, and its `>>`.
    private let command = PickerField(tooltip: "Choose the executable or application")
    private let paramsField = UI.textField()
    private let workDirField = UI.textField()
    private let modePopup = UI.select()
    private let addButton = UI.button("New")
    private let saveButton = UI.primaryButton("Save")
    private let cancelButton = UI.cancelButton()
    private let deleteButton = UI.button("Delete")
    private let testButton = UI.button("Run / Test")
    private let macroHint = UI.note("Macros: %P active dir  %T inactive dir  %N active file  %M inactive file  %S selected  %R inactive selected  %L list file  %O name  %E ext",
                                    width: 300)   // the form column's width: one long line made the window wider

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

        tableView.dataSource = self
        tableView.delegate = self

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(scrollView)

        addButton.target = self
        addButton.action = #selector(newCommand)

        deleteButton.target = self
        deleteButton.action = #selector(deleteCommand)

        nameField.placeholderString = "em_mycommand"
        command.field.placeholderString = "/usr/bin/diff or /Applications/MyApp.app"
        command.button.target = self
        command.button.action = #selector(browseCommand)

        paramsField.placeholderString = "-r %P %T"
        workDirField.placeholderString = "(Optional — defaults to active panel)"
        for mode in CommandLineExecutionMode.allCases {
            modePopup.addItem(withTitle: mode.label)
        }

        macroHint.maximumNumberOfLines = 3

        // The standard form: labels right-aligned beside their fields, the macros note under them.
        let form = UI.formGrid([
            [UI.label("Name (em_…):"), nameField],
            [UI.label("Executable or app:"), command],
            [UI.label("Parameters:"), paramsField],
            [UI.label("Working directory:"), workDirField],
            [UI.label("Execution mode:"), modePopup],
            [NSGridCell.emptyContentView, macroHint],
        ])
        form.cell(for: modePopup)?.xPlacement = .leading
        form.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(form)
        // The fields and the note fill the column, out to the window's margin.
        NSLayoutConstraint.activate([nameField, command, paramsField, workDirField, macroHint].map {
            $0.trailingAnchor.constraint(equalTo: form.trailingAnchor)
        })

        cancelButton.target = self
        cancelButton.action = #selector(cancelClicked)

        saveButton.target = self
        saveButton.action = #selector(saveCommand)

        testButton.target = self
        testButton.action = #selector(testCommand)

        // New, Delete and Run / Test are the other actions: on the left; Cancel and Save (Return) on the right.
        let buttons = ButtonRow(leading: [addButton, deleteButton, testButton], cancel: cancelButton, primary: saveButton)
        buttons.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(buttons)

        let m = AppWindows.Layout.margin, gap = AppWindows.Layout.sectionSpacing
        NSLayoutConstraint.activate([
            tabs.topAnchor.constraint(equalTo: root.topAnchor, constant: m),
            tabs.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: m),

            scrollView.topAnchor.constraint(equalTo: tabs.bottomAnchor, constant: gap),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: m),
            scrollView.widthAnchor.constraint(equalToConstant: 230),
            scrollView.bottomAnchor.constraint(equalTo: buttons.topAnchor, constant: -m),

            form.topAnchor.constraint(equalTo: scrollView.topAnchor),
            form.leadingAnchor.constraint(equalTo: scrollView.trailingAnchor, constant: m),
            form.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -m),

            buttons.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: m),
            buttons.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -m),
            buttons.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -m),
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
        for v: NSControl in [nameField, paramsField, workDirField, modePopup, addButton, saveButton, deleteButton] {
            v.isEnabled = editable
        }
        command.isEnabled = editable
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
            command: command.stringValue.trimmingCharacters(in: .whitespacesAndNewlines),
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
            if let url = urls.first { self?.command.stringValue = url.path }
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
            command.stringValue = "(Built-in ClassicCommander internal command)"
            paramsField.stringValue = ""
            workDirField.stringValue = ""
            return
        }
        guard row >= 0, row < userCommands.count else {
            nameField.stringValue = ""
            command.stringValue = ""
            paramsField.stringValue = ""
            workDirField.stringValue = ""
            return
        }
        let cmd = userCommands[row]
        nameField.stringValue = cmd.canonicalName
        command.stringValue = cmd.command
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
