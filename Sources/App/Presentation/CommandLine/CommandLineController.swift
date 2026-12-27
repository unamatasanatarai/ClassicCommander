import AppKit

/// Coordinates the integrated command line for `CommanderView`: execution, internal `cm_`/`em_`/`cd`
/// dispatch, filename/path insertion, history, autocomplete, output window, and Command Browser.
public final class CommandLineController {
    private weak var commander: CommanderView?
    public let bar = CommandLineBarView()
    public let history: CommandHistoryStore
    private let historyNavigator = CommandHistoryNavigator()
    let historyPopover = CommandHistoryPopover()
    let autocompletePopup = AutocompletePopup()

    private var previousDirectories: [CommanderModel.Side: URL] = [:]
    private var currentRunner: CommandProcessRunner?
    private(set) var outputWindow: CommandOutputWindowController?
    private(set) var browserWindow: CommandBrowserWindowController?
    private var lastTabInput: String?
    /// The command text and caret the completion list was opened for.
    private var completionSource: (text: String, cursor: Int)?

    /// Test hook: intercepts command output windows instead of showing UI during tests.
    public var presentOutputWindow: ((CommandOutputWindowController) -> Void)?

    public init(commander: CommanderView, historyURL: URL = CommandHistoryStore.defaultStorageURL()) {
        self.commander = commander
        self.history = CommandHistoryStore(storageURL: historyURL, limit: commander.settings.commandLine.historyLimit)
        wireBar()
        wirePopovers()
    }

    private func wireBar() {
        bar.onAction = { [weak self] action in _ = self?.handle(action) }
        bar.onStop = { [weak self] in
            self?.cancelRunningCommand()
        }
        bar.onTextEdited = { [weak self] in
            self?.lastTabInput = nil
            if self?.autocompletePopup.isShown == true {
                self?.autocompletePopup.close()
            }
        }
    }

    /// ↑ in the input: the previous command (or the row above, while the history list is open).
    public func historyPrevious() {
        if historyPopover.isShown {
            historyPopover.moveSelection(delta: -1)
        } else if let entry = historyNavigator.previous(currentText: bar.commandText, history: history.entries) {
            bar.setText(entry)
            bar.isBrowsingHistory = true
        }
    }

    /// ↓ in the input: the next command (or the row below, while the history list is open).
    public func historyNext() {
        if historyPopover.isShown {
            historyPopover.moveSelection(delta: 1)
        } else if let entry = historyNavigator.next(history: history.entries) {
            bar.setText(entry)
            bar.isBrowsingHistory = !entry.isEmpty
        }
    }

    /// Esc in the input: closes a list, else clears the text, else gives the focus back to the panel.
    public func leaveCommandLine() {
        if autocompletePopup.isShown {
            autocompletePopup.close()
        } else if historyPopover.isShown {
            historyPopover.close()
        } else if !bar.commandText.isEmpty {
            clearCommandLine()
        } else if let commander = commander {
            commander.window?.makeFirstResponder(commander)
        }
    }

    private func wirePopovers() {
        historyPopover.onSelectForEdit = { [weak self] cmd in
            guard let self = self else { return }
            self.bar.setText(cmd)
            self.bar.focusInput()
            self.historyPopover.close()
        }
        historyPopover.onExecute = { [weak self] cmd, forceTerminal in
            guard let self = self else { return }
            self.historyPopover.close()
            self.execute(cmd, forceTerminal: forceTerminal)
        }
        historyPopover.onClose = { [weak self] in
            self?.bar.isHistoryPopoverShown = false
        }

        autocompletePopup.onAccept = { [weak self] candidate in
            guard let self = self else { return }
            // The text and caret as they were when the list opened: the list has the focus now,
            // so the field's own caret can no longer be trusted.
            let (current, at) = self.completionSource ?? (self.bar.commandText, self.bar.cursorUTF16Offset)
            let text = current as NSString
            let cursor = max(0, min(at, text.length))
            let prefix = text.substring(to: cursor)
            let suffix = text.substring(from: cursor)
            let parts = prefix.split(separator: " ", omittingEmptySubsequences: false)
            let before = parts.dropLast().joined(separator: " ") + (parts.count > 1 ? " " : "")
            let newPrefix = before + candidate.insertion
            self.bar.setText(newPrefix + suffix, cursorUTF16Offset: (newPrefix as NSString).length)
            self.autocompletePopup.close()
        }
        autocompletePopup.onClose = { [weak self] in
            self?.bar.isAutocompleteShown = false
        }
    }

    public func syncFromCommander() {
        guard let commander = commander else { return }
        let opts = commander.settings.commandLine
        bar.theme = commander.settings.theme
        bar.keyBindings = commander.settings.keys
        historyPopover.keyBindings = commander.settings.keys
        autocompletePopup.keyBindings = commander.settings.keys
        bar.isHidden = !opts.showCommandLine
        history.limit = opts.historyLimit
        bar.directoryPath = commander.model.active.isRemote ? "(remote)" : commander.model.active.directory.path
    }

    /// What each command-line action does here; actions not in the table are not the command line's.
    private static let actionHandlers: [CommandAction: (CommandLineController) -> Void] = [
        .focusCommandLine: { $0.focusCommandLine() },
        .showCommandHistory: { $0.toggleHistory() },
        .insertFileName: { $0.insertFileName() },
        .insertFullFilePath: { $0.insertFullFilePath() },
        .insertActivePanelPath: { $0.insertActivePanelPath() },
        .insertInactivePanelPath: { $0.insertInactivePanelPath() },
        .insertSelectedFiles: { $0.insertSelectedFiles() },
        .clearCommandLine: { $0.clearCommandLine() },
        .toggleCommandLine: { $0.toggleCommandLineShown() },
        .openCommandBrowser: { $0.openCommandBrowser() },
        .executeCommand: { $0.execute($0.bar.commandText) },
        .executeInTerminal: { $0.execute($0.bar.commandText, forceTerminal: true) },
        .autocompleteCommand: { $0.handleAutocomplete(text: $0.bar.commandText, cursorUTF16: $0.bar.cursorUTF16Offset) },
        .commandHistoryPrevious: { $0.historyPrevious() },
        .commandHistoryNext: { $0.historyNext() },
        .leaveCommandLine: { $0.leaveCommandLine() },
    ]

    public func handle(_ action: CommandAction) -> Bool {
        guard let run = Self.actionHandlers[action] else { return false }
        run(self)
        return true
    }

    private func toggleCommandLineShown() {
        guard let commander = commander else { return }
        var s = commander.settings
        s.commandLine.showCommandLine.toggle()
        commander.change(s)
    }

    public func focusCommandLine() {
        guard let commander = commander else { return }
        if !commander.settings.commandLine.showCommandLine {
            var s = commander.settings
            s.commandLine.showCommandLine = true
            commander.change(s)
        }
        bar.focusInput()
    }

    public func toggleHistory() {
        if historyPopover.isShown {
            historyPopover.close()
            return
        }
        bar.isHistoryPopoverShown = true
        historyPopover.show(entries: history.entries, relativeTo: bar.anchorViewForPopovers)
    }

    public func clearCommandLine() {
        bar.setText("")
        bar.isBrowsingHistory = false
        historyNavigator.reset()
        lastTabInput = nil
        autocompletePopup.close()
    }

    // MARK: - Panel Insertion (never executes)

    public func insertFileName() {
        guard let commander = commander else { return }
        let ctx = CommandContext(model: commander.model)
        guard let file = ctx.activeFile else { NSSound.beep(); return }
        bar.insertAtCursor(ShellEscaping.quote(file.name))
    }

    public func insertFullFilePath() {
        guard let commander = commander else { return }
        let ctx = CommandContext(model: commander.model)
        guard let file = ctx.activeFile else { NSSound.beep(); return }
        let url = file.url.isFileURL ? file.url : ctx.activeDirectory.appendingPathComponent(file.name)
        bar.insertAtCursor(ShellEscaping.quote(url.path))
    }

    public func insertActivePanelPath() {
        guard let commander = commander else { return }
        let ctx = CommandContext(model: commander.model)
        bar.insertAtCursor(ShellEscaping.quote(CommandContext.directoryPathWithSlash(ctx.activeDirectory)))
    }

    public func insertInactivePanelPath() {
        guard let commander = commander else { return }
        let ctx = CommandContext(model: commander.model)
        bar.insertAtCursor(ShellEscaping.quote(CommandContext.directoryPathWithSlash(ctx.inactiveDirectory)))
    }

    public func insertSelectedFiles() {
        guard let commander = commander else { return }
        let ctx = CommandContext(model: commander.model)
        let items = ctx.selectedFiles   // the marked files, else the one under the cursor
        guard !items.isEmpty else { NSSound.beep(); return }
        let joined = items.map { ShellEscaping.quote($0.name) }.joined(separator: " ")
        bar.insertAtCursor(joined)
    }

    /// The browser edits this window's user commands through the usual settings path (saved and
    /// shown in Options), and runs commands here.
    public func openCommandBrowser() {
        guard let commander = commander else { return }
        if browserWindow == nil {
            browserWindow = CommandBrowserWindowController(
                commands: commander.settings.commandLine.userCommands,
                onCommandsChange: { [weak self] commands in self?.saveUserCommands(commands) },
                onExecuteCommand: { [weak self] cmd in self?.execute(cmd, forceTerminal: false) })
        }
        browserWindow?.present(commands: commander.settings.commandLine.userCommands)
    }

    private func saveUserCommands(_ commands: [UserDefinedCommand]) {
        guard let commander = commander else { return }
        var s = commander.settings
        s.commandLine.userCommands = commands
        commander.change(s)
    }

    // MARK: - Autocomplete

    private func handleAutocomplete(text: String, cursorUTF16: Int) {
        guard let commander = commander, commander.settings.commandLine.autocompleteEnabled else { return }
        let ctx = CommandContext(model: commander.model)
        let isRepeat = (lastTabInput == text)
        guard let res = CommandAutocomplete.complete(
            input: text,
            cursorUTF16Offset: cursorUTF16,
            activeDirectory: ctx.activeDirectory,
            userCommands: commander.settings.commandLine.userCommands
        ) else {
            return
        }

        bar.setText(res.updatedText, cursorUTF16Offset: res.updatedCursorUTF16Offset)
        lastTabInput = res.updatedText

        if res.candidates.count > 1 && (isRepeat || res.updatedText == text) {
            bar.isAutocompleteShown = true
            completionSource = (res.updatedText, res.updatedCursorUTF16Offset)
            autocompletePopup.show(suggestions: res.candidates, relativeTo: bar.anchorViewForPopovers)
        } else {
            autocompletePopup.close()
        }
    }

    // MARK: - Execution

    public func execute(_ rawCommand: String, forceTerminal: Bool = false) {
        guard let commander = commander else { return }
        let trimmed = rawCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let options = commander.settings.commandLine
        recordInHistory(trimmed, options: options)
        clearCommandLine()

        let ctx = CommandContext(model: commander.model)
        let workingDir = resolveWorkingDirectory(options: options, context: ctx)
        let mode = ExecutionModeResolver.resolve(trimmed, activeDirectory: workingDir, options: options, shiftPressed: forceTerminal)

        switch mode {
        case let .changeDirectory(arg):
            executeChangeDirectory(arg: arg, in: commander)
        case let .internalCommand(name, _):
            executeInternalCommand(name, in: commander)
        case let .userCommand(name, extraArgs):
            executeUserCommand(name: name, extraArgs: extraArgs, context: ctx, options: options, forceTerminal: forceTerminal, commander: commander)
        default:
            runExternal(mode, workingDirectory: workingDir, options: options, commander: commander)
        }
    }

    private func recordInHistory(_ command: String, options: CommandLineOptions) {
        guard options.historyEnabled else { return }
        history.limit = options.historyLimit
        history.record(command)
    }

    /// The modes the system runs: an app bundle, a native process with the output window, or Terminal.app
    /// (`.empty` runs nothing).
    private func runExternal(_ mode: ExecutionModeResolver.ResolvedMode, workingDirectory: URL, options: CommandLineOptions,
                             commander: CommanderView) {
        switch mode {
        case let .appBundle(appURL, appArgs):
            Modal.launch(.run(app: appURL, arguments: appArgs)) { [weak self] err in
                self?.showError("Failed to launch \(appURL.lastPathComponent): \(err.localizedDescription)")
            }
        case let .nativeProcess(command):
            runNativeProcess(command: command, workingDirectory: workingDirectory, options: options, tempFiles: [])
        case let .terminalApp(command):
            runInTerminal(command, workingDirectory: workingDirectory, options: options, commander: commander)
        default:
            break   // `.empty`; the in-app modes never get here: `execute` runs them itself
        }
    }

    private func runInTerminal(_ command: String, workingDirectory: URL, options: CommandLineOptions, commander: CommanderView) {
        let ops = commander.settings.operation
        let req = TerminalAppRunner.Request(
            command: command,
            workingDirectory: workingDirectory,
            useNewWindow: options.terminalUseNewWindow,
            shellPath: options.resolvedShellPath,
            terminalAppPath: ops.terminalApp,
            terminalArgumentsTemplate: ops.terminalArguments
        )
        TerminalAppRunner.run(req) { [weak self] result in
            if case let .failure(err) = result { self?.showError(err.message) }
        }
    }

    private func resolveWorkingDirectory(options: CommandLineOptions, context: CommandContext) -> URL {
        if options.workingDirectoryMode == .custom, !options.customWorkingDirectory.isEmpty {
            return ShellEscaping.resolvePath(options.customWorkingDirectory, relativeTo: context.activeDirectory)
        }
        return context.activeDirectory
    }

    private func executeChangeDirectory(arg: String, in commander: CommanderView) {
        let activeView = commander.activeView
        guard !activeView.model.isRemote else {
            commander.showHint("cd works on local folders (this panel shows a remote server).", duration: 2.5)
            NSSound.beep()
            return
        }
        let side = commander.model.activeSide
        let currentDir = activeView.model.directory
        switch InternalCommandDispatcher.resolveChangeDirectory(argument: arg, activeDirectory: currentDir, previousDirectory: previousDirectories[side]) {
        case let .navigateActivePanel(dest):
            previousDirectories[side] = currentDir
            _ = activeView.model.go(to: dest, visibleRows: activeView.visibleRows)
            activeView.needsDisplay = true
            bar.directoryPath = dest.path
        case let .error(message):
            showError(message)
        default:
            break
        }
    }

    private func executeInternalCommand(_ name: String, in commander: CommanderView) {
        if let action = InternalCommandDispatcher.resolveInternalCommand(named: name) {
            commander.perform(action)
        } else {
            showError("Unknown internal command: \(name)")
        }
    }

    private func executeUserCommand(
        name: String,
        extraArgs: String,
        context: CommandContext,
        options: CommandLineOptions,
        forceTerminal: Bool,
        commander: CommanderView
    ) {
        let outcome = InternalCommandDispatcher.resolveUserCommand(named: name, extraArguments: extraArgs, context: context, options: options)
        switch outcome {
        case let .performAction(action):
            commander.perform(action)
        case let .error(message):
            showError(message)
        case let .executeUserCommand(userCmd, _, arguments, workingDirectory, mode, tempFiles):
            var modOptions = options
            modOptions.executionMode = forceTerminal ? .terminal : mode
            runUserProgram(userCmd.command, arguments: arguments, workingDirectory: workingDirectory, options: modOptions,
                           forceTerminal: forceTerminal, tempFiles: tempFiles, commander: commander)
        default:
            break
        }
    }

    /// Runs a user command's program: an `.app` bundle is launched directly (unless forced into the terminal),
    /// anything else goes through the shell in the command's execution mode (`options.executionMode`).
    private func runUserProgram(_ program: String, arguments: [String], workingDirectory: URL, options: CommandLineOptions,
                                forceTerminal: Bool, tempFiles: [URL], commander: CommanderView) {
        if !forceTerminal, let appURL = Self.appBundle(named: program) {
            Modal.launch(.run(app: appURL, arguments: arguments)) { [weak self] err in
                for url in tempFiles { try? FileManager.default.removeItem(at: url) }
                self?.showError(err.localizedDescription)
            }
            return
        }

        let fullShell = ([ShellEscaping.quote(program)] + arguments.map(ShellEscaping.quote)).joined(separator: " ")
        let mode = ExecutionModeResolver.resolve(fullShell, activeDirectory: workingDirectory, options: options, shiftPressed: forceTerminal)
        if case let .terminalApp(cmd) = mode {
            runInTerminal(cmd, workingDirectory: workingDirectory, options: options, commander: commander)
        } else {
            runNativeProcess(command: fullShell, workingDirectory: workingDirectory, options: options, tempFiles: tempFiles)
        }
    }

    /// The `.app` bundle folder a user command's program names, if it is one.
    private static func appBundle(named program: String) -> URL? {
        let appURL = URL(fileURLWithPath: (program as NSString).expandingTildeInPath)
        var isDir: ObjCBool = false
        guard program.lowercased().hasSuffix(".app"), FileManager.default.fileExists(atPath: appURL.path, isDirectory: &isDir),
              isDir.boolValue else { return nil }
        return appURL
    }

    private func runNativeProcess(
        command: String,
        workingDirectory: URL,
        options: CommandLineOptions,
        tempFiles: [URL]
    ) {
        let controller = CommandOutputWindowController(command: command)
        controller.beginRunning(command: command)
        controller.onStop = { [weak self] in
            self?.cancelRunningCommand()
        }
        controller.onClose = { [weak self, weak controller] in
            if self?.outputWindow === controller {
                self?.outputWindow = nil
            }
        }
        self.outputWindow = controller

        if let present = presentOutputWindow {
            present(controller)
        } else {
            controller.showWindow(nil)
        }

        bar.isRunning = true
        let runner = CommandProcessRunner()
        currentRunner = runner
        runner.start(
            command: command,
            workingDirectory: workingDirectory,
            options: options,
            temporaryFiles: tempFiles,
            onOutput: { [weak controller] chunk in
                let text = String(decoding: chunk.data, as: UTF8.self)
                controller?.appendOutput(text, isError: chunk.isError)
            },
            onCompletion: { [weak self, weak controller] completion in
                self?.bar.isRunning = false
                self?.currentRunner = nil
                if let err = completion.errorMessage {
                    controller?.fail(message: err)
                } else {
                    controller?.finish(exitCode: completion.exitCode, cancelled: completion.wasCancelled)
                    if !options.keepOutputWindowOpen && completion.exitCode == 0 && !completion.wasCancelled,
                       let text = controller?.outputString,
                       text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        controller?.window?.close()
                    }
                }
            }
        )
    }

    public func cancelRunningCommand() {
        currentRunner?.cancel()
    }

    private func showError(_ message: String) {
        Modal.run(Self.errorAlert(message))
    }

    static func errorAlert(_ message: String) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Command Line Error"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        return alert
    }
}
