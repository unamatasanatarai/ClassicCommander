import Cocoa

/// The command line's windows and lists driven end to end, plus small paths elsewhere that no other
/// suite reaches (every function is called at least once: see `make coverage`).
public enum CommandLineUITests {
    struct Fail: Error, CustomStringConvertible { let description: String }

    static func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        if try !condition() { throw Fail(description: message) }
    }

    static func send(_ target: NSObject, _ selector: String, _ argument: Any? = nil) {
        CoverageTests.send(target, selector, argument)
    }
    static func wait(_ seconds: TimeInterval, until done: () -> Bool) { CoverageTests.wait(seconds, until: done) }
    static func key(_ code: UInt16, _ chars: String, _ flags: NSEvent.ModifierFlags = [], _ window: NSWindow? = nil) -> NSEvent {
        CoverageTests.key(code, chars, flags, window: window)
    }

    /// Windows of one kind that are on screen now.
    static func windows<T: NSWindowController>(_ type: T.Type) -> [T] {
        NSApp.windows.compactMap { $0.windowController as? T }
    }

    static func findView<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        (view as? T) ?? view.subviews.lazy.compactMap { findView(type, in: $0) }.first
    }

    /// Answers every dialog with Cancel and lets launches succeed again.
    static func reset() {
        CoverageTests.resetAnswers()
        Modal.launchFailure = nil
        TerminalAppRunner.runOverride = nil
        TerminalAppRunner.executeAppleScript = { _ in nil }
    }

    public static func run(testRunner: (String, () throws -> Void) -> Void) {
        runCommandLine(testRunner)
        runRunners(testRunner)
        runElsewhere(testRunner)
    }

    // MARK: - Command line

    static func runCommandLine(_ testRunner: (String, () throws -> Void) -> Void) {
        testRunner("Command line UI: insertions, history and completion lists, running, output window") {
            defer { reset() }
            let dir = try CoverageTests.tempDir("CmdUI")
            defer { try? FileManager.default.removeItem(at: dir) }
            for name in ["sub", "sub2"] {
                try FileManager.default.createDirectory(at: dir.appendingPathComponent(name), withIntermediateDirectories: true)
            }
            for name in ["a b.txt", "c.txt"] { try Data("x".utf8).write(to: dir.appendingPathComponent(name)) }
            let (window, view) = CoverageTests.windowed(dir)
            window.orderFront(nil)   // popovers only open from a window on screen
            defer { window.close() }
            let cl = view.commandLine
            let bar = cl.bar
            var outputs: [CommandOutputWindowController] = []
            cl.presentOutputWindow = { outputs.append($0) }
            let left = view.leftView.model

            // Insertions never run anything.
            left.focus(name: "c.txt", visibleRows: 20)
            bar.setText("")
            cl.insertFullFilePath()
            try expect(bar.commandText.hasSuffix("c.txt"), "full path: \(bar.commandText)")
            cl.insertActivePanelPath()
            cl.insertInactivePanelPath()
            try expect(bar.commandText.contains(dir.path), "panel paths")
            bar.setText("")
            cl.insertSelectedFiles()   // nothing marked: the file under the cursor
            try expect(bar.commandText == "c.txt", "cursor file: \(bar.commandText)")
            left.focus(name: "..", visibleRows: 20)
            bar.setText("")
            cl.insertSelectedFiles()   // the parent row is no file: beep
            try expect(bar.commandText.isEmpty, "nothing inserted on ..")

            // Hidden command line: focusing it shows it.
            var s = view.settings
            s.commandLine.showCommandLine = false
            view.settings = s
            view.perform(.focusCommandLine)
            try expect(view.settings.commandLine.showCommandLine && !bar.isHidden, "focus shows the command line")
            bar.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))

            // History list: ⇥ edits, ↩ runs, toggling closes; its rows draw, double-click runs.
            cl.history.clear()
            cl.history.record("cd ..")
            cl.history.record("cd sub")   // newest first: "cd sub", "cd .."
            bar.needsLayout = true
            window.layoutIfNeeded()   // places the input field the lists open from
            try expect(bar.placeholder(width: 400).string == "Command or path · ⌃J to focus\t⌥F8 / ⌃↓ history",
                       "the empty line names the focus and history keys: \(bar.placeholder(width: 400).string)")
            var unbound = KeyBindings.standard
            for action in [CommandAction.showCommandHistory, .focusCommandLine] {
                for combo in unbound.keys(for: action) { unbound.remove(combo, from: action) }
            }
            bar.keyBindings = unbound
            try expect(bar.placeholder(width: 400).string == "Command or path", "no key hints when nothing is bound")
            bar.keyBindings = .standard
            cl.toggleHistory()
            try expect(cl.historyPopover.isShown, "history list open")
            _ = cl.historyPopover.tableView(NSTableView(), viewFor: nil, row: 0)
            cl.historyPopover.tableView.keyDown(with: key(KeyCode.down, "", [], nil))
            try expect(cl.historyPopover.tableView.performKeyEquivalent(with: key(KeyCode.up, "", [], nil)), "↑ in the list")
            try expect(!cl.historyPopover.tableView.performKeyEquivalent(with: key(0, "a", [.command], nil)), "⌘A is no list key")
            cl.historyPopover.tableView.keyDown(with: key(0, "a", [], nil))
            cl.historyPrevious()
            cl.historyNext()
            let picked = cl.history.entries[cl.historyPopover.tableView.selectedRow]
            try expect(cl.historyPopover.handle(KeyCombo(KeyCode.tab)), "⇥ takes the command for editing")
            try expect(bar.commandText == picked, "edited: \(bar.commandText)")
            cl.toggleHistory()
            cl.toggleHistory()
            try expect(!cl.historyPopover.isShown, "toggled closed")
            cl.toggleHistory()
            try expect(cl.historyPopover.handle(KeyCombo(KeyCode.returnKey)), "↩ runs it")
            try expect(view.model.active.directory.lastPathComponent == "sub", "cd sub ran from the list")
            cl.toggleHistory()
            cl.historyPopover.tableView.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
            let second = cl.history.entries[1]
            send(cl.historyPopover, "rowDoubleClicked")
            try expect(second == "cd .." && view.model.active.directory.standardizedFileURL == dir.standardizedFileURL,
                       "double-click ran \(second): \(view.model.active.directory.path)")

            // Completion list: the second ⇥ on the same text lists the choices; ↩ takes one.
            bar.setText("cd su")
            try expect(bar.handle(KeyCombo(KeyCode.tab)) && bar.commandText == "cd sub", "common part: \(bar.commandText)")
            _ = bar.handle(KeyCombo(KeyCode.tab))
            try expect(cl.autocompletePopup.isShown, "choices listed")
            _ = cl.autocompletePopup.tableView(NSTableView(), viewFor: nil, row: 0)
            cl.autocompletePopup.tableView.keyDown(with: key(KeyCode.down, "", [], nil))
            cl.autocompletePopup.tableView.keyDown(with: key(0, "a", [], nil))
            try expect(!cl.autocompletePopup.tableView.performKeyEquivalent(with: key(0, "a", [.command], nil)), "⌘A")
            try expect(cl.autocompletePopup.tableView.performKeyEquivalent(with: key(KeyCode.up, "", [], nil)), "↑")
            try expect(cl.autocompletePopup.handle(KeyCombo(KeyCode.returnKey)), "↩ accepts")
            try expect(["cd sub/", "cd sub2/"].contains(bar.commandText), "the choice replaces the word: \(bar.commandText)")
            bar.setText("cd su")
            _ = bar.handle(KeyCombo(KeyCode.tab))
            _ = bar.handle(KeyCombo(KeyCode.tab))
            send(cl.autocompletePopup, "rowDoubleClicked")
            bar.setText("cd su")
            _ = bar.handle(KeyCombo(KeyCode.tab))
            _ = bar.handle(KeyCombo(KeyCode.tab))
            cl.leaveCommandLine()   // closes the completion list
            cl.toggleHistory()
            cl.leaveCommandLine()   // closes the history list
            bar.setText("")

            // Running: an app bundle that fails to start, a terminal that fails, a native command.
            CoverageTests.answer(.alertFirstButtonReturn)
            Modal.launchFailure = FTPError.timeout
            cl.execute("/System/Applications/Utilities/Terminal.app")
            TerminalAppRunner.runOverride = { _ in .failure(CommandLineError(message: "no terminal")) }
            cl.execute("ls", forceTerminal: true)
            TerminalAppRunner.runOverride = nil
            Modal.launchFailure = nil
            var opts = view.settings.commandLine
            opts.executionRules = [CommandExecutionRule(command: "echo", mode: .normal)]
            opts.keepOutputWindowOpen = true
            s = view.settings
            s.commandLine = opts
            view.settings = s
            cl.execute("printf '\\033[1;31mred\\033[0m plain\\033[m'; echo err 1>&2")
            try expect(bar.isRunning, "running")
            wait(10) { !bar.isRunning }
            guard let out = outputs.last else { throw Fail(description: "no output window") }
            try expect(out.outputString.contains("red plain") && out.outputString.contains("err"), "output: \(out.outputString)")
            // Stop while a command runs, from the bar.
            cl.execute("sleep 5")
            send(bar, "stopButtonClicked")
            wait(10) { !bar.isRunning }
            try expect(!bar.isRunning, "stopped")

            // The output window's own buttons and states.
            out.pasteboard = NSPasteboard.withUniqueName()
            send(out, "copyClicked")
            try expect(out.pasteboard.string(forType: .string) == out.outputString, "copied")
            out.finish(exitCode: 1)
            out.finish(exitCode: 0, cancelled: true)
            out.fail(message: "broken")
            send(out, "stopClicked")
            send(out, "closeClicked")
            try expect(cl.outputWindow !== out, "closed window forgotten")
        }

        testRunner("Command line UI: user commands (em_), the Command Browser, Options page") {
            defer { reset() }
            let dir = try CoverageTests.tempDir("CmdUser")
            defer { try? FileManager.default.removeItem(at: dir) }
            try Data("x".utf8).write(to: dir.appendingPathComponent("f.txt"))
            let (window, view) = CoverageTests.windowed(dir)
            defer { window.close() }
            view.leftView.model.focus(name: "f.txt", visibleRows: 20)
            view.rightView.model.focus(name: "f.txt", visibleRows: 20)
            let cl = view.commandLine
            var outputs: [CommandOutputWindowController] = []
            cl.presentOutputWindow = { outputs.append($0) }
            var s = view.settings
            s.commandLine.userCommands = [
                UserDefinedCommand(name: "em_echo", command: "/bin/echo", parameters: "%N %R %L"),
                UserDefinedCommand(name: "app", command: "/System/Applications/Utilities/Terminal.app"),
                UserDefinedCommand(name: "em_term", command: "/bin/echo", workingDirectory: "~", executionMode: .terminal),
            ]
            view.settings = s
            cl.execute("em_echo extra")
            wait(10) { !cl.bar.isRunning && !outputs.isEmpty }
            try expect(outputs.last?.outputString.contains("f.txt") == true, "macros expanded: \(outputs.last?.outputString ?? "")")
            CoverageTests.answer(.alertFirstButtonReturn)
            Modal.launchFailure = FTPError.timeout
            cl.execute("em_app")
            Modal.launchFailure = nil
            TerminalAppRunner.runOverride = { _ in .failure(CommandLineError(message: "no terminal")) }
            cl.execute("em_term")
            TerminalAppRunner.runOverride = nil
            cl.execute("em_missing")

            // The Command Browser edits this window's commands through its settings.
            cl.openCommandBrowser()
            guard let browser = cl.browserWindow, let content = browser.window?.contentView else { throw Fail(description: "no browser") }
            send(browser, "newCommand")
            try expect(view.settings.commandLine.userCommands.count == 4, "new command saved")
            send(browser, "saveCommand")
            Modal.answerPanel = { _ in [URL(fileURLWithPath: "/bin/echo")] }
            send(browser, "browseCommand")
            send(browser, "saveCommand")
            try expect(view.settings.commandLine.userCommands.last?.command == "/bin/echo", "chosen program saved in place: \(view.settings.commandLine.userCommands.map(\.command))")
            try expect(view.settings.commandLine.userCommands.count == 4, "saving twice adds nothing")
            send(browser, "testCommand")   // saves, then runs it here
            wait(10) { !cl.bar.isRunning }
            send(browser, "deleteCommand")
            try expect(view.settings.commandLine.userCommands.count == 3, "deleted")
            let table = findView(NSTableView.self, in: content)!
            _ = browser.tableView(table, viewFor: nil, row: 0)
            browser.tableViewSelectionDidChange(Notification(name: NSTableView.selectionDidChangeNotification))
            let tabs = findView(NSSegmentedControl.self, in: content)!
            tabs.selectedSegment = 1
            send(browser, "tabChanged")
            try expect(browser.numberOfRows(in: table) == InternalCommandDispatcher.allCommandNames.count, "internal commands")
            let row = InternalCommandDispatcher.allCommandNames.firstIndex(of: "cm_SwitchToNextTab")!
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            send(browser, "saveCommand")     // internal commands can't be edited
            send(browser, "deleteCommand")
            send(browser, "testCommand")     // runs the internal command
            _ = browser.tableView(table, viewFor: nil, row: 0)
            tabs.selectedSegment = 0
            send(browser, "tabChanged")
            browser.present(commands: [])
            try expect(browser.numberOfRows(in: table) == 0, "shows the commands as they are now")
            send(browser, "cancelClicked")

            // Options: the same browser edits the dialog's copy; Run goes to the main window.
            let suite = "CmdUI-\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let options = OptionsWindowController(store: SettingsStore(defaults: defaults))
            var ran: String?
            options.onRunCommand = { ran = $0 }
            let page = findView(CommandLineOptionsPage.self, in: options.window!.contentView!)!
            send(page, "commandBrowserPressed")
            guard let optionsBrowser = windows(CommandBrowserWindowController.self).first(where: { $0 !== browser }) else {
                throw Fail(description: "no Options browser")
            }
            send(optionsBrowser, "newCommand")
            try expect(options.working.commandLine.userCommands.count == 1 && page.options.userCommands.count == 1, "Options copy edited")
            send(optionsBrowser, "testCommand")
            try expect(ran == "em_custom1", "run in the main window: \(String(describing: ran))")
            options.openCommandBrowser()   // again: the same window, refreshed
            send(optionsBrowser, "cancelClicked")
            send(page, "controlChanged")
            var cleared = false
            options.onClearHistory = { cleared = true }
            send(page, "clearHistoryPressed")
            try expect(cleared, "clears the main window's history")
            options.onClearHistory = nil
            options.clearHistory()
            page.onClearHistory = nil
            send(page, "clearHistoryPressed")
            var o = page.options
            o.environmentVariables = ["B": "2", "A": "1"]
            o.executionRules = [CommandExecutionRule(command: "git", mode: .terminal)]
            page.options = o
            try expect(CommandLineOptionsPage.parseEnvVars("A=1, junk, =x, B = 2") == ["A": "1", "B": "2"], "env vars")
            try expect(CommandLineOptionsPage.parseRules("git=terminal, bad, x=nope") == [CommandExecutionRule(command: "git", mode: .terminal)], "rules")
            options.window?.close()
        }

        testRunner("Command line UI: every command-line action, forced terminal runs, ANSI colours, spacing, saves, Options states") {
            defer { reset() }
            let dir = try CoverageTests.tempDir("CmdActions")
            defer { try? FileManager.default.removeItem(at: dir) }
            try Data("x".utf8).write(to: dir.appendingPathComponent("f.txt"))
            let (window, view) = CoverageTests.windowed(dir)
            defer { window.close() }
            view.leftView.model.focus(name: "f.txt", visibleRows: 20)
            let cl = view.commandLine
            let bar = cl.bar
            var s = view.settings
            s.commandLine.userCommands = [UserDefinedCommand(name: "em_one", command: "/bin/echo"),
                                          UserDefinedCommand(name: "em_app", command: "/System/Applications/Utilities/Terminal.app")]
            view.settings = s
            cl.history.clear()
            cl.history.record("ls")
            bar.needsLayout = true
            window.layoutIfNeeded()   // places the input field the history list opens from

            // Every action the command line owns runs through `handle`; the rest are not its own.
            let actions: [CommandAction] = [.focusCommandLine, .showCommandHistory, .showCommandHistory, .commandHistoryPrevious,
                                            .commandHistoryNext, .clearCommandLine, .insertFileName, .insertFullFilePath,
                                            .insertActivePanelPath, .insertInactivePanelPath, .insertSelectedFiles]
            for action in actions {
                try expect(cl.handle(action), "\(action) handled")
            }
            try expect(bar.commandText.hasPrefix("f.txt ") && bar.commandText.contains(dir.path), "insertions: \(bar.commandText)")
            try expect(cl.handle(.clearCommandLine) && bar.commandText.isEmpty, "cleared")
            let entries = cl.history.entries
            try expect(cl.handle(.executeCommand) && cl.handle(.executeInTerminal) && cl.history.entries == entries, "an empty line runs nothing")
            bar.setText("zzqq-no-such-program")
            try expect(cl.handle(.autocompleteCommand) && bar.commandText == "zzqq-no-such-program", "nothing to complete")
            bar.setText("")
            let shown = view.settings.commandLine.showCommandLine
            try expect(cl.handle(.toggleCommandLine) && view.settings.commandLine.showCommandLine != shown, "toggled")
            try expect(cl.handle(.toggleCommandLine) && view.settings.commandLine.showCommandLine == shown, "toggled back")
            try expect(cl.handle(.openCommandBrowser) && cl.browserWindow != nil, "browser opened")
            cl.browserWindow?.window?.close()
            try expect(cl.handle(.leaveCommandLine), "Esc in an empty line")
            try expect(!cl.handle(.refresh), "not a command-line action")

            // Run in the terminal: an em_ app goes to the terminal too, and a run that works reports nothing.
            var requests: [String] = []
            TerminalAppRunner.runOverride = { requests.append($0.command); return .success(()) }
            bar.setText("em_app")
            _ = cl.handle(.executeInTerminal)
            bar.setText("ls")
            _ = cl.handle(.executeInTerminal)
            try expect(requests == ["/System/Applications/Utilities/Terminal.app", "ls"], "terminal runs: \(requests)")

            // History off: nothing recorded. An app that fails to start still has its %L list removed.
            s = view.settings
            s.commandLine.historyEnabled = false
            s.commandLine.userCommands.append(UserDefinedCommand(name: "em_list", command: "/System/Applications/Utilities/Terminal.app", parameters: "%L"))
            view.settings = s
            let recorded = cl.history.entries
            CoverageTests.answer(.alertFirstButtonReturn)
            Modal.launchFailure = FTPError.timeout
            cl.execute("em_list")
            Modal.launchFailure = nil
            try expect(cl.history.entries == recorded, "history off: nothing recorded")
            s.commandLine.userCommands.removeLast()
            view.settings = s

            // Insertions get a space after a word, none after a space or a tab; editing or not.
            bar.setText("ls")
            bar.focusInput()
            bar.insertAtCursor("x")
            try expect(bar.commandText == "ls x", "spaced: \(bar.commandText)")
            let lone = CommandLineBarView()
            for (before, after) in [("ls", "ls a"), ("ls ", "ls a"), ("ls\t", "ls\ta"), ("", "a")] {
                lone.setText(before)
                lone.insertAtCursor("a")
                try expect(lone.commandText == after, "appended to \(before): \(lone.commandText)")
            }

            // ANSI colours: SGR codes, bold on / off, default colour, bright, unknown codes, resets.
            let out = CommandOutputWindowController(command: "colours")
            out.appendOutput("\u{1B}[31mr\u{1B}[1;32mg\u{1B}[22;39md\u{1B}[90mk\u{1B}[37mw\u{1B}[34m\u{1B}[5mb\u{1B}[mz", isError: false)
            out.appendOutput("\u{1B}[33my\u{1B}[0mE", isError: true)
            guard let text = findView(NSTextView.self, in: out.window!.contentView!)?.textStorage else { throw Fail(description: "no output text") }
            try expect(text.string == "rgdkwbzyE", "text: \(text.string)")
            let colours = (0..<text.length).map { text.attribute(.foregroundColor, at: $0, effectiveRange: nil) as? NSColor }
            let expected: [NSColor] = [.systemRed, .systemGreen, .textColor, .darkGray, .textColor, .systemBlue, .textColor, .systemYellow, .systemRed]
            try expect(colours == expected, "colours: \(colours)")
            let bold = (0..<text.length).map {
                (text.attribute(.font, at: $0, effectiveRange: nil) as? NSFont)?.fontDescriptor.symbolicTraits.contains(.bold) == true
            }
            try expect(bold == [false, true, false, false, false, false, false, false, false], "bold: \(bold)")

            // The Command Browser: no name saves nothing; with no row selected Save adds a command.
            func field(_ placeholder: String, in view: NSView) -> NSTextField? {
                if let found = view as? NSTextField, found.placeholderString == placeholder { return found }
                return view.subviews.lazy.compactMap { field(placeholder, in: $0) }.first
            }
            cl.openCommandBrowser()
            guard let browser = cl.browserWindow, let content = browser.window?.contentView,
                  let table = findView(NSTableView.self, in: content), let name = field("em_mycommand", in: content) else {
                throw Fail(description: "no browser")
            }
            table.deselectAll(nil)
            name.stringValue = "  "
            send(browser, "saveCommand")
            try expect(view.settings.commandLine.userCommands.count == 2, "a nameless command is not saved")
            name.stringValue = "added"
            send(browser, "saveCommand")
            try expect(view.settings.commandLine.userCommands.map(\.name) == ["em_one", "em_app", "em_added"],
                       "added: \(view.settings.commandLine.userCommands.map(\.name))")
            send(browser, "cancelClicked")

            // Options page: every switch follows the options, on and off.
            let page = CommandLineOptionsPage(options: .standard)
            var flipped = CommandLineOptions.standard
            flipped.showCommandLine.toggle()
            flipped.historyEnabled.toggle()
            flipped.autocompleteEnabled.toggle()
            flipped.keepOutputWindowOpen.toggle()
            flipped.synchronizeCdWithActivePanel.toggle()
            flipped.terminalUseNewWindow.toggle()
            flipped.workingDirectoryMode = .custom
            page.options = flipped
            func checkbox(_ title: String, in view: NSView) -> NSButton? {
                if let found = view as? NSButton, found.title == title { return found }
                return view.subviews.lazy.compactMap { checkbox(title, in: $0) }.first
            }
            for (title, on) in [("Show command line", flipped.showCommandLine), ("Command history", flipped.historyEnabled),
                                ("Synchronize cd with active panel", flipped.synchronizeCdWithActivePanel)] {
                try expect(checkbox(title, in: page)?.state == (on ? .on : .off), "\(title) follows the options")
            }
            page.options = .standard
            try expect(checkbox("Show command line", in: page)?.state == (CommandLineOptions.standard.showCommandLine ? .on : .off), "and back")
        }
    }

    // MARK: - Process and terminal runners

    static func runRunners(_ testRunner: (String, () throws -> Void) -> Void) {
        testRunner("Command line runners: failures before start, stubborn processes, quit, Terminal scripts") {
            defer { reset() }
            func runAndWait(_ command: String, _ options: CommandLineOptions, dir: URL) -> CommandProcessRunner.Completion? {
                var done: CommandProcessRunner.Completion?
                CommandProcessRunner().start(command: command, workingDirectory: dir, options: options,
                                             onOutput: { _ in }, onCompletion: { done = $0 })
                wait(5) { done != nil }
                return done
            }
            var badShell = CommandLineOptions.standard
            badShell.shellPath = "/nonexistent/shell"
            try expect(runAndWait("true", badShell, dir: URL(fileURLWithPath: "/"))?.errorMessage?.contains("not executable") == true, "bad shell")
            try expect(runAndWait("true", .standard, dir: URL(fileURLWithPath: "/nonexistent-dir"))?.errorMessage?.contains("unavailable") == true,
                       "missing folder")
            // A process that ignores Ctrl+C is terminated after a moment.
            var done: CommandProcessRunner.Completion?
            let stubborn = CommandProcessRunner()
            stubborn.start(command: "trap '' INT; sleep 3", workingDirectory: URL(fileURLWithPath: "/"), options: .standard,
                           onOutput: { _ in }, onCompletion: { done = $0 })
            wait(0.3) { false }
            stubborn.cancel()
            wait(5) { done != nil }
            wait(0.6) { false }   // the last check after terminating runs too
            try expect(done?.wasCancelled == true, "cancelled")
            // Quitting kills what still runs.
            done = nil
            CommandProcessRunner().start(command: "sleep 5", workingDirectory: URL(fileURLWithPath: "/"), options: .standard,
                                         onOutput: { _ in }, onCompletion: { done = $0 })
            wait(0.3) { false }
            CommandProcessRunner.terminateAll()
            wait(5) { done != nil }
            try expect(done != nil, "terminated on quit")

            // Terminal: scripts (a harmless one for real), permission errors, a failing external terminal.
            try expect(TerminalAppRunner.runAppleScript("return 1") == nil, "AppleScript runs")
            try expect(TerminalAppRunner.runAppleScript("this is ( not a script") != nil, "AppleScript errors come back")
            try expect(CommandLineError(message: "m").errorDescription == "m", "error text")
            // A context built by hand: no selection, a file under the cursor.
            let tmp = URL(fileURLWithPath: "/tmp")
            let only = FileEntry(name: "a.txt", url: tmp.appendingPathComponent("a.txt"), kind: .file)
            let handMade = CommandContext(activeDirectory: tmp, inactiveDirectory: tmp, activeFile: only)
            let expanded = try MacroExpander.expand(template: "ls %S", context: handMade)
            try expect(expanded.commandString.contains("a.txt"), "%S falls back to the cursor file: \(expanded.commandString)")
            var results: [Result<Void, CommandLineError>] = []
            let request = TerminalAppRunner.Request(command: "ls", workingDirectory: URL(fileURLWithPath: "/"))
            for answer in [(number: -1743, message: "denied"), (number: 1, message: "other")] {
                TerminalAppRunner.executeAppleScript = { _ in answer }
                TerminalAppRunner.run(request) { results.append($0) }
            }
            TerminalAppRunner.executeAppleScript = { _ in nil }
            TerminalAppRunner.run(request) { results.append($0) }
            wait(5) { results.count == 3 }
            try expect(results.count == 3, "three results")
            Modal.launchFailure = FTPError.timeout   // the configured terminal fails: Terminal.app takes over
            let external = TerminalAppRunner.Request(command: "ls", workingDirectory: URL(fileURLWithPath: "/"), terminalAppPath: "/bin")
            TerminalAppRunner.run(external) { results.append($0) }
            TerminalAppRunner.openTerminalWithFallback(appPath: "/bin", template: "", folder: URL(fileURLWithPath: "/")) { results.append($0) }
            TerminalAppRunner.openTerminalWithFallback(appPath: "", template: "", folder: URL(fileURLWithPath: "/")) { results.append($0) }
            wait(5) { results.count >= 7 }
            try expect(results.count >= 7, "fallbacks reported: \(results.count)")
        }
    }

    // MARK: - Elsewhere

    /// Prompts that only answer text questions: the rest comes from the protocol's defaults.
    final class TextPrompts: FileCommandPrompts {
        func askText(title: String, message: String, defaultValue: String, okTitle: String) -> String? { defaultValue }
        func confirm(title: String, message: String, okTitle: String) -> Bool { true }
        func resolveConflict(_ conflict: TransferConflict) -> ConflictDecision { .skip }
        func showProblems(title: String, report: OperationReport) {}
    }

    static func runElsewhere(_ testRunner: (String, () throws -> Void) -> Void) {
        testRunner("Gaps: app delegate, menus, About, Chmod presets, small core helpers") {
            defer { reset() }
            let suite = "Gaps-\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let store = SettingsStore(defaults: defaults)
            try expect(store.commandLine == .standard && SizeFormat.bytes.label.hasPrefix("Bytes"), "getters")
            try expect(FileMask("*.txt") == FileMask("*.txt") && FileMask("*.txt") != FileMask("*.md"), "masks compare")
            let app = AppDelegate(settings: store, windowAutosaveName: "")
            app.activatesApp = false
            let savedMenu = NSApp.mainMenu
            defer { NSApp.mainMenu = savedMenu }
            app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
            guard let commander = app.commanderView else { throw Fail(description: "not launched") }
            let viewMenu = NSApp.mainMenu!.items.compactMap(\.submenu).first { $0.title == "View" }!
            app.menuWillOpen(viewMenu)
            let tick = viewMenu.items.first { ($0.representedObject as? String) == CommandAction.toggleCommandLine.rawValue }!
            _ = app.validateMenuItem(tick)
            try expect(tick.state == .on, "Command Line ticked from the window's settings")
            app.showAboutPanel()
            AboutWindowController.shared.window?.close()
            var opened: URL?
            Modal.opened = { opened = $0 }
            send(AboutWindowController.shared, "openGitHub")
            Modal.opened = { _ in }
            try expect(opened != nil, "GitHub link")
            app.showOptions()
            app.optionsController.onRunCommand?("cd /")
            try expect(commander.model.active.directory.path == "/", "Options ran a command in the window")
            commander.commandLine.history.record("x")
            app.optionsController.onClearHistory?()
            try expect(commander.commandLine.history.entries.isEmpty, "the window's history cleared")
            app.optionsController.onOpenFTPManager?()
            app.optionsController.window?.close()
            commander.ftp.managerWindow.window?.close()
            app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
            commander.window?.close()

            let entry = FileEntry(name: "f", url: URL(fileURLWithPath: "/tmp/f"), kind: .file, size: 1, modified: Date(), permissions: 0o644)
            let chmod = ChmodDialogController(targets: [entry]) { _ in }
            for preset in ["preset600Pressed", "preset444Pressed", "preset000Pressed", "checkboxChanged"] { send(chmod, preset) }
            try expect(chmod.state.mode == 0, "000")
            send(chmod, "cancelPressed")

            var proxied = FTPProfile()
            proxied.proxyKind = .http
            proxied.proxyHost = "proxy:8080"
            proxied.proxyUsername = "me"
            let curl = FTPClient(profile: proxied, password: nil).baseArguments()
            try expect(curl.args.contains("http://proxy:8080") && curl.config.contains("proxy-user"), "curl proxy")
        }

        testRunner("Gaps: commander actions, reveal on a server, zip files, terminal failure") {
            defer { reset() }
            let dir = try CoverageTests.tempDir("GapsCmd")
            defer { try? FileManager.default.removeItem(at: dir) }
            try Data("inside".utf8).write(to: dir.appendingPathComponent("in.txt"))
            let zip = Process()
            zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
            zip.currentDirectoryURL = dir
            zip.arguments = ["-q", "a.zip", "in.txt"]
            try zip.run()
            zip.waitUntilExit()
            let (window, view) = CoverageTests.windowed(dir)
            defer { window.close() }
            view.perform(.cursorUp)
            for action in [CommandAction.findFiles, .synchronizeDirs, .ftpConnect, .ftpNewConnection, .ftpTransfers] {
                view.perform(action)
            }
            view.findFiles.window?.close()
            view.synchronize.window?.close()
            view.ftp.managerWindow.window?.close()
            view.ftp.transfersWindow.window?.close()
            view.reveal(URL(string: "ccftp://\(UUID().uuidString)/x")!)
            // A file inside a zip opens from a temporary copy.
            var opened: URL?
            view.onOpenFile = { opened = $0 }
            view.activeView.model.focus(name: "a.zip", visibleRows: 20)
            view.perform(.open)
            view.activeView.model.focus(name: "in.txt", visibleRows: 20)
            view.perform(.open)
            try expect(opened?.lastPathComponent == "in.txt", "zip file opened: \(String(describing: opened))")
            // The terminal fails to start: reported.
            CoverageTests.answer(.alertFirstButtonReturn)
            Modal.launchFailure = FTPError.timeout
            view.perform(.parentFolder)
            view.perform(.openTerminal)
            Modal.launchFailure = nil
            let tabs = TabBarView()
            tabs.mouseExited(with: NSEvent.enterExitEvent(with: .mouseExited, location: .zero, modifierFlags: [], timestamp: 0,
                                                          windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!)
            view.activeView.remote = (status: "Connected", address: "ftp://h", insecure: true)
            _ = view.activeView.bitmapImageRepForCachingDisplay(in: view.activeView.bounds).map { view.activeView.cacheDisplay(in: view.activeView.bounds, to: $0) }
            view.activeView.remote = nil
            // Quick filter emptied: everything shows again.
            view.quickSearch.open(in: view.activeView, mode: .filter, text: "in")
            view.quickSearch.field.stringValue = ""
            view.quickSearch.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
            try expect(view.activeView.model.quickFilter == nil, "filter cleared")
        }

        testRunner("Gaps: progress windows go to the background, planning failures, pack cancel, prompts") {
            defer { reset() }
            let dir = try CoverageTests.tempDir("GapsXfer")
            defer { try? FileManager.default.removeItem(at: dir) }
            let src = dir.appendingPathComponent("src"), dst = dir.appendingPathComponent("dst")
            for d in [src, dst] { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
            try Data(repeating: 7, count: 300_000).write(to: src.appendingPathComponent("big.bin"))
            let (window, view) = CoverageTests.windowed(src)
            defer { window.close() }
            view.rightView.model.go(to: dst, visibleRows: 20)
            func toBackground() {
                for pw in windows(TransferProgressWindowController.self) { send(pw, "backgroundPressed") }
            }
            // A job started without a window gets one; Background hands it to the queue.
            let job = TransferJob(title: "copy", items: [TransferItem(source: .local(src.appendingPathComponent("big.bin")),
                destination: .local(dst.appendingPathComponent("big.bin")), size: 300_000, isFolder: false)], isMove: false)
            view.ftp.startJob(job)
            toBackground()
            wait(10) { job.state == .finished }
            // Planning fails (a server with no address): the error is reported and the window closes.
            var reported: String?
            Modal.answerAlert = { reported = $0.messageText; return .alertFirstButtonReturn }
            let nowhere = RemoteSession(client: FTPClient(profile: FTPProfile(), password: nil))
            view.ftp.runSynchronously = true
            view.ftp.runRemoteTransferPlan(sources: [.init(location: .remote(nowhere, "/www"), isFolder: true, size: 0)],
                                           what: "www", destination: .local(dst), verb: "Copy", move: false,
                                           answer: TransferAnswer(target: dst.path), source: nil, commander: view)
            view.ftp.runSynchronously = false
            // Planned in the background, its window sent to the background while it plans.
            view.ftp.runRemoteTransferPlan(sources: [.init(location: .local(src), isFolder: true, size: 0)],
                                           what: "src", destination: .local(dir.appendingPathComponent("planned")), verb: "Copy",
                                           move: false, answer: TransferAnswer(target: dst.path), source: nil, commander: view)
            toBackground()
            wait(10) { FileManager.default.fileExists(atPath: dir.appendingPathComponent("planned/src/big.bin").path) }
            try expect(reported == "Copy failed", "planning failure reported: \(String(describing: reported))")
            CoverageTests.resetAnswers()
            // F5 with a background progress window.
            view.fileCommands.prompts = TextPrompts()
            view.fileCommands.runInBackground = true
            view.activeView.model.focus(name: "big.bin", visibleRows: 20)
            view.fileCommands.copy()
            toBackground()
            wait(1) { false }
            view.ftp.transfersWindow.window?.close()
            // The default Unpack question asks for the folder only.
            try expect(TextPrompts().askUnpack(archiveName: "a.zip", defaultTarget: "/x")! == ("/x", false), "unpack default")
            // Cancel in the Pack window.
            view.activeView.model.focus(name: "big.bin", visibleRows: 20)
            view.fileCommands.pack()
            if let packWindow = NSApp.windows.first(where: { $0.title.contains("Pack Files") && $0.isVisible }) {
                CoverageTests.button("Cancel", in: packWindow.contentView!)?.performClick(nil)
            }
            wait(2) { false }
            // A progress window's Cancel.
            let flag = CancelFlag()
            var cancelled = false
            let pw = TransferProgressWindowController(title: "Copy", from: "a", to: "b", cancelFlag: flag, onCancel: { cancelled = true }) {}
            pw.present()
            send(pw, "cancelPressed")
            try expect(flag.isCancelled && cancelled, "cancel")
            // The queue window picks the unfinished (or last) job when none is selected.
            let queue = TransferManager()
            let pending = TransferJob(title: "copy", items: [TransferItem(source: .local(src.appendingPathComponent("big.bin")),
                destination: .local(dir.appendingPathComponent("queued.bin")), size: 300_000, isFolder: false)], isMove: false)
            let queueWindow = TransfersWindowController(manager: queue, defaults: UserDefaults(suiteName: "Gaps-\(UUID().uuidString)")!)
            queue.enqueue(pending)   // the list hasn't caught up yet: no line is selected
            try expect(queueWindow.table.selectedRow < 0 && queueWindow.selectedJob === pending, "no selection: the job still to finish")
            wait(10) { pending.state == .finished }
            // Verify with the source already moved away; a direct move that fails falls back to copying.
            let manager = TransferManager()
            let copied = dst.appendingPathComponent("big.bin")
            try manager.verify(TransferItem(source: .local(dir.appendingPathComponent("moved")), destination: .local(copied),
                                            size: 300_000, isFolder: false), at: .local(copied))
            let locked = dir.appendingPathComponent("locked")
            try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
            try Data("m".utf8).write(to: locked.appendingPathComponent("m.txt"))
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
            let move = TransferJob(title: "move", items: [TransferItem(source: .local(locked.appendingPathComponent("m.txt")),
                destination: .local(dst.appendingPathComponent("m.txt")), size: 1, isFolder: false)], isMove: true)
            manager.enqueue(move, synchronously: true)
            try expect(FileManager.default.fileExists(atPath: dst.appendingPathComponent("m.txt").path), "copied when it couldn't move")
        }

        testRunner("Gaps: Find Files lister stepping, Synchronize errors, profile editor tabs, shortcuts menu, gallery") {
            defer { reset() }
            let dir = try CoverageTests.tempDir("GapsWin")
            defer { try? FileManager.default.removeItem(at: dir) }
            for i in 0..<3 { try Data("x".utf8).write(to: dir.appendingPathComponent("f\(i).txt")) }
            let (window, view) = CoverageTests.windowed(dir)
            defer { window.close() }
            let suite = "Gaps-\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let find = FindFilesWindowController(commander: view, defaults: defaults)
            find.present()
            find.searchFor.stringValue = "*.txt"
            find.searchIn.stringValue = dir.path
            find.startSearch()
            wait(10) { !find.isSearching && find.rows.count == 3 }
            // The first line is the summary: the first file line opens in Lister.
            var first = -1
            var lister: ListerWindowController?
            for line in 0..<find.table.numberOfRows where lister == nil {
                find.table.selectRowIndexes(IndexSet(integer: line), byExtendingSelection: false)
                if line == 0 { send(find, "buttonPressed:", find.viewButton) }   // on the summary: nothing to view
                lister = find.viewFile()
                first = line
            }
            guard let lister = lister else { throw Fail(description: "no file line opens in Lister") }
            _ = lister.handleKey(key(45, "n"))   // next found file: the list follows
            try expect(find.table.selectedRow == first + 1, "list follows Lister: \(find.table.selectedRow)")
            for l in windows(ListerWindowController.self) { l.window?.close() }
            find.window?.close()

            let sync = SyncWindowController(commander: view, defaults: defaults)
            sync.runSynchronously = true
            sync.present()
            sync.leftPath.stringValue = "/nonexistent-\(UUID().uuidString)"
            sync.compare()
            sync.window?.close()

            let editor = FTPProfileEditorController(profile: FTPProfile(), password: nil, folders: [], isNew: true)
            editor.tabs.selectTabViewItem(at: 1)
            editor.updateTabOrder()
            editor.close()

            let page = ShortcutsPage()
            page.select(.parentFolder)
            let keys = page.bindings.keys(for: .parentFolder)
            let menu = page.makeRemoveMenu(for: keys)
            menu.performActionForItem(at: 0)
            try expect(page.bindings.keys(for: .parentFolder).count == keys.count - 1, "one removed from the menu")

            // Gallery windows' own buttons.
            let gallery = UIGallery()
            gallery.showChmodFile()
            gallery.showChmodFolder()
            gallery.showChmodSeveral()
            for c in windows(ChmodDialogController.self) { send(c, "applyPressed") }
            gallery.showFTPProfileEditor()
            for e in windows(FTPProfileEditorController.self) { e.onSave?(FTPProfile(), nil); e.onCancel?() }
            gallery.showCommandBrowser()   // its Run / Test saves the selected command, then runs it: nothing in the gallery
            for b in windows(CommandBrowserWindowController.self) { send(b, "testCommand") }
            gallery.showTransferProgressActive()
            gallery.showTransferProgressPreparing()
            for pw in windows(TransferProgressWindowController.self) { send(pw, "backgroundPressed") }
            let before = Set(NSApp.windows.map(ObjectIdentifier.init))
            gallery.showSelectMaskPrompt()
            for w in NSApp.windows where !before.contains(ObjectIdentifier(w)) {
                CoverageTests.allButtons(in: w.contentView!).first?.performClick(nil)
            }
            gallery.closeAllGalleryWindows()

            // Modal: a real modal alert of this app, ended by its own button.
            Modal.answerAlert = nil
            DispatchQueue.main.async {
                if let modal = NSApp.modalWindow { CoverageTests.allButtons(in: modal.contentView!).first?.performClick(nil) }
            }
            let alert = NSAlert()
            alert.messageText = "Modal"
            _ = Modal.run(alert)
            CoverageTests.resetAnswers()
            // Launches that fail are reported (a fake workspace: nothing real is ever opened).
            var failures = 0
            let fake = FakeWorkspace()
            fake.failure = FTPError.timeout
            Modal.workspace = fake
            defer { Modal.workspace = FakeWorkspace() }
            let missing = URL(fileURLWithPath: "/nonexistent.app")
            Modal.performWorkspaceLaunch(.run(app: missing, arguments: []), result: Modal.LaunchResult(failed: { _ in failures += 1 }))
            Modal.performWorkspaceLaunch(.openFolder(app: missing, folder: dir), result: Modal.LaunchResult(failed: { _ in failures += 1 }))
            try expect(failures == 2, "failed launches reported: \(failures)")
        }
    }
}
