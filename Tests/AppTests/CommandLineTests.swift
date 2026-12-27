import Cocoa

public enum CommandLineTests {
    struct TestFailure: Error, CustomStringConvertible {
        let description: String
    }

    static func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        if try !condition() { throw TestFailure(description: message) }
    }

    static func makeCommander(left: URL, right: URL) -> CommanderView {
        let l = PanelModel(directory: left, lister: FileSystemLister(showHidden: false))
        let r = PanelModel(directory: right, lister: FileSystemLister(showHidden: false))
        let view = CommanderView(model: CommanderModel(left: l, right: r))
        view.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        view.layoutSubtreeIfNeeded()
        return view
    }

    static func runProcessAndWait(_ command: String, dir: URL, options: CommandLineOptions = .standard) throws -> (stdout: String, stderr: String, code: Int32) {
        var out = ""
        var err = ""
        var completion: CommandProcessRunner.Completion?
        let runner = CommandProcessRunner()

        runner.start(
            command: command,
            workingDirectory: dir,
            options: options,
            onOutput: { chunk in
                let text = String(decoding: chunk.data, as: UTF8.self)
                if chunk.isError { err += text } else { out += text }
            },
            onCompletion: { comp in
                completion = comp
            }
        )

        let deadline = Date().addingTimeInterval(5)
        while completion == nil && Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
        guard let comp = completion else { throw TestFailure(description: "Timed out waiting for: \(command)") }
        if let errMsg = comp.errorMessage { throw TestFailure(description: errMsg) }
        return (out, err, comp.exitCode)
    }

    public static func run(testRunner: (String, () throws -> Void) -> Void) {
        testRunner("Shell escaping & quoting") {
            try expect(ShellEscaping.quote("README.md") == "README.md", "plain name stays unquoted")
            try expect(ShellEscaping.quote("My Project (Final).txt") == "'My Project (Final).txt'", "spaces/parens single-quoted")
            try expect(ShellEscaping.quote("it's.txt") == "'it'\\''s.txt'", "embedded single quote escaped")
            try expect(ShellEscaping.tokenize("echo 'hello world' \"foo bar\"") == ["echo", "hello world", "foo bar"], "tokenize quotes")
        }

        testRunner("Macro expansion %P %T %N %S %L and cleanup") {
            let fm = FileManager.default
            let dirA = fm.temporaryDirectory.appendingPathComponent("cc-macro-a-\(UUID().uuidString)")
            let dirB = fm.temporaryDirectory.appendingPathComponent("cc-macro-b-\(UUID().uuidString)")
            try fm.createDirectory(at: dirA, withIntermediateDirectories: true)
            try fm.createDirectory(at: dirB, withIntermediateDirectories: true)
            defer {
                try? fm.removeItem(at: dirA)
                try? fm.removeItem(at: dirB)
            }

            let f1 = FileEntry(name: "file 1.txt", url: dirA.appendingPathComponent("file 1.txt"), kind: .file, size: 10, modified: Date(), permissions: 0o644)
            let f2 = FileEntry(name: "file2.txt", url: dirA.appendingPathComponent("file2.txt"), kind: .file, size: 20, modified: Date(), permissions: 0o644)
            let ctx = CommandContext(activePanel: .left, activeDirectory: dirA, inactiveDirectory: dirB, activeFile: f1, selectedFiles: [f1, f2])

            let diffExp = try MacroExpander.expand(template: "-r %P %T", context: ctx)
            try expect(diffExp.arguments == ["-r", dirA.path + "/", dirB.path + "/"], "P and T expand to panel paths")

            let multiExp = try MacroExpander.expand(template: "-c %S out.zip", context: ctx)
            try expect(multiExp.arguments == ["-c", f1.url.path, f2.url.path, "out.zip"], "%S expands to separate args")

            let listExp = try MacroExpander.expand(template: "--files %L", context: ctx)
            try expect(listExp.temporaryFiles.count == 1, "%L creates temp list file")
            let listContents = try String(contentsOf: listExp.temporaryFiles[0], encoding: .utf8)
            try expect(listContents == "\(f1.url.path)\n\(f2.url.path)\n", "UTF-8 list contents")
            listExp.cleanupTemporaryFiles()
            try expect(!fm.fileExists(atPath: listExp.temporaryFiles[0].path), "temp list file cleaned up")
        }

        testRunner("Execution mode resolver (internal, app, interactive, native, Shift+Enter)") {
            let dir = FileManager.default.temporaryDirectory
            let opts = CommandLineOptions.standard

            try expect(ExecutionModeResolver.resolve("cd ~/Documents", activeDirectory: dir, options: opts) == .changeDirectory(argument: "~/Documents"), "cd resolved internally")
            try expect(ExecutionModeResolver.resolve("cd foo && ls", activeDirectory: dir, options: opts) == .nativeProcess(command: "cd foo && ls"), "compound cd goes to shell")
            try expect(ExecutionModeResolver.resolve("cm_Refresh", activeDirectory: dir, options: opts) == .internalCommand(name: "cm_Refresh", arguments: ""), "cm_ resolved")
            try expect(ExecutionModeResolver.resolve("em_myeditor %N", activeDirectory: dir, options: opts) == .userCommand(name: "em_myeditor", arguments: "%N"), "em_ resolved")
            try expect(ExecutionModeResolver.resolve("ls -la", activeDirectory: dir, options: opts) == .nativeProcess(command: "ls -la"), "ls is nativeProcess")
            try expect(ExecutionModeResolver.resolve("ls -la", activeDirectory: dir, options: opts, shiftPressed: true) == .terminalApp(command: "ls -la"), "Shift+Enter forces Terminal.app")
            try expect(ExecutionModeResolver.resolve("vim README.md", activeDirectory: dir, options: opts) == .terminalApp(command: "vim README.md"), "vim uses Terminal")
            try expect(ExecutionModeResolver.resolve("ssh user@host", activeDirectory: dir, options: opts) == .terminalApp(command: "ssh user@host"), "ssh uses Terminal")
            try expect(ExecutionModeResolver.resolve("python3", activeDirectory: dir, options: opts) == .terminalApp(command: "python3"), "interactive python3 uses Terminal")
            try expect(ExecutionModeResolver.resolve("python3 script.py", activeDirectory: dir, options: opts) == .nativeProcess(command: "python3 script.py"), "python3 script.py uses nativeProcess")
            try expect(ExecutionModeResolver.resolve("node", activeDirectory: dir, options: opts) == .terminalApp(command: "node"), "interactive node uses Terminal")
            try expect(ExecutionModeResolver.resolve("zsh", activeDirectory: dir, options: opts) == .terminalApp(command: "zsh"), "zsh uses Terminal")

            if FileManager.default.fileExists(atPath: "/System/Applications/Calculator.app") {
                let res = ExecutionModeResolver.resolve("/System/Applications/Calculator.app", activeDirectory: dir, options: opts)
                try expect(res == .appBundle(url: URL(fileURLWithPath: "/System/Applications/Calculator.app"), arguments: []), ".app bundle detected")
            }
        }

        testRunner("Native ProcessRunner: pwd, stdout/stderr, pipes, exit code, cancel") {
            let fm = FileManager.default
            let dir = fm.temporaryDirectory.appendingPathComponent("cc-proc-\(UUID().uuidString)")
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let canonicalPath = dir.withUnsafeFileSystemRepresentation { ptr -> String in
                guard let ptr = ptr, let rp = realpath(ptr, nil) else { return dir.path }
                defer { free(rp) }
                return String(cString: rp)
            }
            defer { try? fm.removeItem(at: dir) }

            let pwdRes = try runProcessAndWait("pwd", dir: dir)
            try expect(pwdRes.code == 0 && pwdRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == canonicalPath,
                       "pwd uses active panel dir (got code=\(pwdRes.code) stdout='\(pwdRes.stdout)' expected='\(canonicalPath)')")

            let pipeRes = try runProcessAndWait("printf 'alpha\\nbeta\\n' | grep beta", dir: dir)
            try expect(pipeRes.code == 0 && pipeRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "beta", "pipes work")

            let errRes = try runProcessAndWait("echo out; echo err >&2; exit 7", dir: dir)
            try expect(errRes.code == 7 && errRes.stdout.contains("out") && errRes.stderr.contains("err"), "captures stdout, stderr, and exit code")

            // Cancellation
            var completion: CommandProcessRunner.Completion?
            let runner = CommandProcessRunner()
            runner.start(
                command: "sleep 10",
                workingDirectory: dir,
                options: .standard,
                onOutput: { _ in },
                onCompletion: { comp in completion = comp }
            )
            runner.cancel()
            let deadline = Date().addingTimeInterval(3)
            while completion == nil && Date() < deadline {
                RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
            }
            try expect(completion?.wasCancelled == true, "running command cancelled cleanly")
        }

        testRunner("TerminalAppRunner AppleScript & independent fallback") {
            let folder = URL(fileURLWithPath: "/tmp/My Folder")
            let req = TerminalAppRunner.Request(command: "vim \"file.txt\"", workingDirectory: folder, useNewWindow: true, shellPath: "/bin/zsh")
            let script = TerminalAppRunner.appleScriptSource(for: req)
            try expect(script.contains("tell application \"Terminal\""), "targets Terminal.app")
            try expect(script.contains("cd '/tmp/My Folder'"), "quotes folder path")

            var fallbackRequests: [TerminalAppRunner.Request] = []
            let prevOverride = TerminalAppRunner.runOverride
            TerminalAppRunner.runOverride = { req in
                fallbackRequests.append(req)
                return .success(())
            }
            defer { TerminalAppRunner.runOverride = prevOverride }

            TerminalAppRunner.openTerminalWithFallback(
                appPath: "/Applications/NonExistentTerminal999.app",
                template: "--working-directory {dir}",
                folder: folder,
                fallbackOnError: { _ in }
            )
            try expect(fallbackRequests.count == 1, "fallback launched once")
            try expect(fallbackRequests[0] == TerminalAppRunner.Request(command: "", workingDirectory: folder, useNewWindow: true),
                       "fallback uses Terminal.app independently without third-party arguments")

            if FileManager.default.fileExists(atPath: "/Applications/Alacritty.app") {
                TerminalAppRunner.runOverride = nil
                var launchedExternal: [TerminalLauncher.Launch] = []
                let prevLaunched = Modal.launched
                Modal.launched = { launchedExternal.append($0) }
                defer { Modal.launched = prevLaunched }

                let req = TerminalAppRunner.Request(
                    command: "vim README.md",
                    workingDirectory: folder,
                    shellPath: "/bin/zsh",
                    terminalAppPath: "/Applications/Alacritty.app",
                    terminalArgumentsTemplate: "--working-directory {dir}"
                )
                TerminalAppRunner.run(req) { _ in }
                try expect(launchedExternal.count == 1, "Alacritty launched when installed")
                if case let .run(app, args) = launchedExternal[0] {
                    try expect(app.path == "/Applications/Alacritty.app", "uses Alacritty.app")
                    try expect(args.prefix(3) == ["--working-directory", folder.path, "-e"], "passes working dir and -e command")
                } else {
                    throw TestFailure(description: "expected .run launch for Alacritty")
                }
            }
        }

        testRunner("CommandHistoryStore persistence, deduplication, and clear") {
            let histURL = FileManager.default.temporaryDirectory.appendingPathComponent("cc-hist-\(UUID().uuidString).json")
            defer { try? FileManager.default.removeItem(at: histURL) }

            let store1 = CommandHistoryStore(storageURL: histURL, limit: 3)
            store1.record("")
            store1.record("   ")
            store1.record("ls -la")
            store1.record("ls -la") // consecutive duplicate ignored
            store1.record("cm_Refresh")
            store1.record("git status")
            store1.record("pwd")
            try expect(store1.entries == ["pwd", "git status", "cm_Refresh"], "limit and deduplication enforced")

            let store2 = CommandHistoryStore(storageURL: histURL, limit: 3)
            try expect(store2.entries == ["pwd", "git status", "cm_Refresh"], "history persists across restarts")
            store2.clear()
            try expect(store2.entries.isEmpty, "clear removes all history")
        }

        testRunner("CommandAutocomplete completes executables, cm_/em_, files, and cd dirs without executing") {
            let fm = FileManager.default
            let dir = fm.temporaryDirectory.appendingPathComponent("cc-auto-\(UUID().uuidString)")
            try fm.createDirectory(at: dir.appendingPathComponent("Docs Folder"), withIntermediateDirectories: true)
            try Data("hi".utf8).write(to: dir.appendingPathComponent("README.md"))
            defer { try? fm.removeItem(at: dir) }

            let userCmds = [UserDefinedCommand(name: "em_customtest", command: "/usr/bin/true")]

            let cmRes = CommandAutocomplete.complete(input: "cm_Ref", cursorUTF16Offset: 6, activeDirectory: dir, userCommands: userCmds)
            try expect(cmRes?.updatedText == "cm_Refresh", "completes cm_Refresh")

            let emRes = CommandAutocomplete.complete(input: "em_cust", cursorUTF16Offset: 7, activeDirectory: dir, userCommands: userCmds)
            try expect(emRes?.updatedText == "em_customtest", "completes em_ user command")

            let fileRes = CommandAutocomplete.complete(input: "open READ", cursorUTF16Offset: 9, activeDirectory: dir, userCommands: userCmds)
            try expect(fileRes?.updatedText == "open README.md", "completes filename")

            let cdRes = CommandAutocomplete.complete(input: "cd Docs", cursorUTF16Offset: 7, activeDirectory: dir, userCommands: userCmds)
            try expect(cdRes?.updatedText == "cd 'Docs Folder/'", "completes and quotes directory with spaces")
        }

        testRunner("CommanderView integration: cd, cm_, insertion shortcuts, and layout") {
            let fm = FileManager.default
            let root = fm.temporaryDirectory.appendingPathComponent("cc-ui-\(UUID().uuidString)").resolvingSymlinksInPath()
            let sub = root.appendingPathComponent("sub")
            let right = fm.temporaryDirectory.appendingPathComponent("cc-ui-r-\(UUID().uuidString)").resolvingSymlinksInPath()
            try fm.createDirectory(at: sub, withIntermediateDirectories: true)
            try fm.createDirectory(at: right, withIntermediateDirectories: true)
            try Data("x".utf8).write(to: root.appendingPathComponent("hello world.txt"))
            defer {
                try? fm.removeItem(at: root)
                try? fm.removeItem(at: right)
            }

            let commander = makeCommander(left: root, right: right)
            try expect(commander.commandLine.bar.frame.height == CommandLineBarView.height, "command bar is laid out at bottom")
            try expect(CommandHistoryStore.defaultStorageURL().path.hasPrefix(FileManager.default.temporaryDirectory.path),
                       "tests keep away from the real history")

            // Insert filename without executing
            let fileRow = commander.leftView.model.entries.firstIndex { $0.name == "hello world.txt" } ?? 1
            commander.leftView.model.setCursor(fileRow, visibleRows: 10)
            commander.commandLine.insertFileName()
            try expect(commander.commandLine.bar.commandText.contains("hello"), "inserted filename into command bar")
            commander.commandLine.clearCommandLine()

            // cd sub & cd -
            commander.commandLine.execute("cd sub")
            try expect(commander.model.active.directory.resolvingSymlinksInPath().path == sub.path,
                       "cd sub navigated active panel (got \(commander.model.active.directory.path) expected \(sub.path))")
            commander.commandLine.execute("cd -")
            try expect(commander.model.active.directory.resolvingSymlinksInPath().path == root.path,
                       "cd - returned to previous dir (got \(commander.model.active.directory.path) expected \(root.path))")

            // cm_SwitchToNextTab & unknown cm_
            let initialTabs = commander.tabs[.left]?.tabs.count ?? 1
            commander.newTab(.left)
            try expect((commander.tabs[.left]?.tabs.count ?? 0) == initialTabs + 1, "new tab added")
            commander.commandLine.execute("cm_SwitchToNextTab")

            var alerted = false
            let prevAlert = Modal.answerAlert
            Modal.answerAlert = { _ in alerted = true; return .alertFirstButtonReturn }
            defer { Modal.answerAlert = prevAlert }
            commander.commandLine.execute("cm_DoesNotExist")
            try expect(alerted, "unknown cm_ command reports error")

            // Binary / high-volume output handling (e.g. /dev/urandom)
            let winCtrl = CommandOutputWindowController(command: "cat /dev/urandom")
            winCtrl.beginRunning(command: "cat /dev/urandom")
            let bigBinary = String(repeating: "A\u{00}\u{1B}[xyz", count: 60_000)
            winCtrl.appendOutput(bigBinary, isError: false)
            try expect(winCtrl.outputString.count <= 250_000, "output window caps stored characters")
            // The status line: grey while running, when done and when cancelled; a failure says so in the error colour.
            let status = winCtrl.statusLabel
            try expect(status.stringValue == "Running…" && status.textColor == .secondaryLabelColor, "running: grey")
            winCtrl.finish(exitCode: 0)
            try expect(status.stringValue == "Completed" && status.textColor == .secondaryLabelColor, "completed: grey")
            winCtrl.finish(exitCode: 2)
            try expect(status.stringValue == "Failed (exit 2)" && status.textColor == AppWindows.errorText, "failed: \(status.stringValue)")
            winCtrl.finish(exitCode: 15, cancelled: true)
            try expect(status.stringValue == "Cancelled" && status.textColor == .secondaryLabelColor, "cancelled: grey")

            // CommandLineOptionsPage has non-zero layout height
            let optsPage = CommandLineOptionsPage(options: .standard)
            try expect(optsPage.fittingSize.height > 100, "CommandLineOptionsPage has non-zero fitting height")

            // Every command line key comes from Options → Shortcuts: rebind or remove, and the input follows.
            let bar = commander.commandLine.bar
            let field = bar.inputField
            let editor = field.cell!.fieldEditor(for: field) as! CommandLineFieldEditor
            try expect(field.cell!.fieldEditor(for: field) === editor, "one field editor per command line")
            func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags = [], _ chars: String = "") -> NSEvent {
                NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                                 context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
            }
            bar.setText("cd sub")
            editor.keyDown(with: key(KeyCode.returnKey, [], "\r"))   // ↩ via the field editor runs it
            try expect(commander.model.active.directory.lastPathComponent == "sub", "↩ runs the command")
            try expect(bar.commandText.isEmpty, "input cleared after running")
            editor.keyDown(with: key(0, [], "a"))   // an unbound key is typed as usual
            bar.setText("")
            try expect(bar.handle(KeyCombo(35, .control)) && bar.commandText == "cd sub", "⌃P recalls the previous command")
            try expect(bar.handle(KeyCombo(45, .control)) && bar.commandText.isEmpty, "⌃N goes back to the empty line")
            bar.setText("cd s")
            try expect(bar.handle(KeyCombo(KeyCode.escape)) && bar.commandText.isEmpty, "Esc clears the input")
            try expect(bar.handle(KeyCombo(KeyCode.escape)), "Esc on an empty line returns to the panel")
            commander.commandLine.execute("cd ..")

            var keys = KeyBindings.standard
            keys.remove(KeyCombo(KeyCode.returnKey), from: .executeCommand)
            keys.add(KeyCombo(15, .control), to: .executeCommand)   // ⌃R: refresh in the panels, run in the input
            keys.remove(KeyCombo(35, .control), from: .commandHistoryPrevious)
            var s = commander.settings
            s.keys = keys
            commander.settings = s
            try expect(keys.action(for: KeyCombo(15, .control)) == .refresh, "⌃R still refreshes the panels")
            bar.setText("cd sub")
            try expect(!bar.handle(KeyCombo(KeyCode.returnKey)), "removed ↩ no longer runs")
            try expect(bar.control(field, textView: editor, doCommandBy: #selector(NSResponder.insertNewline(_:))),
                       "unbound ↩ is swallowed (it would end editing)")
            try expect(!bar.control(field, textView: editor, doCommandBy: #selector(NSResponder.moveLeft(_:))), "← edits text")
            try expect(field.onSpecialKey?(key(15, .control, "r")) == true, "⌃R runs it now")
            try expect(commander.model.active.directory.lastPathComponent == "sub", "rebound key ran the command")
            try expect(field.onSpecialKey?(key(35, .control, "p")) == false, "removed ⌃P does nothing in the input")
            try expect(!field.performKeyEquivalent(with: key(35, .control, "p")), "not editing: key equivalents pass")
            try expect(bar.handle(KeyCombo(KeyCode.tab)), "⇥ is the completion key")
            bar.setText("x")
            try expect(bar.handle(KeyCombo(KeyCode.returnKey, .control)), "⌃↩ inserts the name under the cursor")
            commander.commandLine.historyPrevious()
            commander.commandLine.historyNext()
            commander.commandLine.leaveCommandLine()
        }

        testRunner("Shortcut places: command line keys may repeat panel keys, never each other") {
            let std = KeyBindings.standard
            for action in CommandAction.allCases {
                for combo in std.keys(for: action) {
                    try expect(std.owners(of: combo, clashingWith: action).isEmpty,
                               "\(combo.displayName) is on \(action) and \(std.owners(of: combo, clashingWith: action))")
                }
            }
            try expect(std.action(for: KeyCombo(KeyCode.up)) == .cursorUp, "↑ moves the panel cursor")
            try expect(std.action(for: KeyCombo(35, .control), in: .commandLine) == .commandHistoryPrevious, "⌃P is history in the input")
            try expect(std.action(for: KeyCombo(45, .control), in: .commandLine) == .commandHistoryNext, "⌃N is history in the input")
            try expect(std.action(for: KeyCombo(KeyCode.up), in: .commandLine) == .commandHistoryPrevious
                       && std.action(for: KeyCombo(KeyCode.down), in: .commandLine) == .commandHistoryNext, "↑ / ↓ too")
            try expect(std.action(for: KeyCombo(45, .control)) == nil, "⌃N does nothing in the panels")
            try expect(std.action(for: KeyCombo(KeyCode.c, .control), in: .commandLine) == .clearCommandLine, "⌃C clears the input")
            try expect(CommandAction.focusCommandLine.scope == .everywhere && CommandAction.copy.scope == .panel, "scopes")

            var keys = std
            try expect(keys.add(KeyCombo(35, .control), to: .commandHistoryNext) == .commandHistoryPrevious, "moved within the input")
            try expect(keys.keys(for: .commandHistoryPrevious) == [KeyCombo(KeyCode.up)], "⌃P left history previous")
            try expect(keys.add(KeyCombo(KeyCode.down), to: .insertSelectedFiles) == .cursorDown, "a both-places key takes from both")
            try expect(keys.keys(for: .commandHistoryNext) == [KeyCombo(45, .control), KeyCombo(35, .control)], "↓ left history next too")

            // Saved before the command line existed: a panel action already on ⌃J keeps it.
            let old = try JSONEncoder().encode(["cursorDown": [KeyCombo(KeyCode.j, .control)]])
            let decoded = try JSONDecoder().decode(KeyBindings.self, from: old)
            try expect(decoded.keys(for: .focusCommandLine).isEmpty, "the default ⌃J steps aside")
            try expect(decoded.keys(for: .executeCommand) == std.keys(for: .executeCommand), "other defaults arrive")

            // Options → Shortcuts shows where each key works, and says so when a command line key repeats a panel key.
            let page = ShortcutsPage()
            page.frame = NSRect(x: 0, y: 0, width: 640, height: 400)
            try expect(ShortcutsPage.placeName(.panel) == "Panels" && ShortcutsPage.placeName(.everywhere) == "Both", "names")
            try expect(page.searchText(for: .executeCommand).contains("Command line"), "the place is searchable")
            let tableView = page.subviews.first!.subviews.compactMap { ($0 as? NSScrollView)?.documentView as? NSTableView }.first!
            let row = page.actions.firstIndex(of: .commandHistoryPrevious)!
            let cell = page.tableView(tableView, viewFor: tableView.tableColumns[2], row: row)
            try expect(cell != nil, "Where cell")
            page.select(.commandHistoryNext)
            page.addPressed()
            page.record(KeyCombo(2))   // d is a panel-only key (page down)
            try expect(page.note.stringValue.contains("in the panels it stays"), "note: \(page.note.stringValue)")
            page.addPressed()
            page.record(KeyCombo(KeyCode.f3, .control))
            try expect(page.note.stringValue.contains("added to"), "plain add note")
        }

        testRunner("Command history and completion lists use the bound keys") {
            let history = CommandHistoryPopover()
            var keys = KeyBindings.standard
            keys.add(KeyCombo(14, .control), to: .commandHistoryPrevious)   // ⌃E
            history.keyBindings = keys
            try expect(history.handle(KeyCombo(14, .control)), "⌃E moves up")
            try expect(history.handle(KeyCombo(KeyCode.down)), "↓ moves down")
            try expect(!history.handle(KeyCombo(KeyCode.returnKey)), "nothing to run in an empty list")
            try expect(!history.handle(KeyCombo(KeyCode.tab)), "nothing to edit in an empty list")
            try expect(history.handle(KeyCombo(KeyCode.escape)), "Esc closes")
            try expect(!history.handle(KeyCombo(0)), "letters are not list keys")
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            let anchor = NSView(frame: NSRect(x: 10, y: 10, width: 200, height: 24))
            window.contentView!.addSubview(anchor)
            var ran: (String, Bool)?
            var edited: String?
            history.onExecute = { ran = ($0, $1) }
            history.onSelectForEdit = { edited = $0 }
            history.show(entries: ["ls", "pwd"], relativeTo: anchor)
            try expect(history.handle(KeyCombo(KeyCode.returnKey, .shift)) && ran?.0 == "ls" && ran?.1 == true, "⇥↩ runs in the terminal")
            history.show(entries: ["ls", "pwd"], relativeTo: anchor)
            try expect(history.handle(KeyCombo(KeyCode.tab)) && edited == "ls", "⇥ puts it in the input to edit")
            CommandLineTextField.cellClass = CommandLineTextFieldCell.self
            try expect(CommandLineTextField.cellClass == CommandLineTextFieldCell.self, "the command line's cell")

            // The list: square, lined up with the field, closed by a click elsewhere (losing the keyboard).
            let list = ListPopup(tableView: NSTableView(), columnIdentifier: "L")
            var listClosed = 0
            list.onClose = { listClosed += 1 }
            list.show(rows: 3, relativeTo: anchor)
            let fieldOnScreen = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
            try expect(list.isShown && list.panel.frame.minX == fieldOnScreen.minX && list.panel.frame.width == fieldOnScreen.width, "lined up: \(list.panel.frame)")
            try expect(list.panel.canBecomeKey, "takes the list's keys")
            list.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
            list.close()
            try expect(!list.isShown && listClosed == 1, "closed once")
            list.show(rows: 0, relativeTo: NSView())   // not in a window: nothing to show
            let row = ListPopupRowView()
            row.isEmphasized = false
            try expect(row.isEmphasized, "always the accent colour")

            let completion = AutocompletePopup()
            completion.keyBindings = keys
            try expect(completion.handle(KeyCombo(14, .control)) && completion.handle(KeyCombo(KeyCode.down)), "moves")
            try expect(completion.handle(KeyCombo(KeyCode.tab)), "⇥ accepts")
            try expect(completion.handle(KeyCombo(KeyCode.escape)), "Esc closes")
            try expect(!completion.handle(KeyCombo(0)), "letters pass")
        }

        testRunner("Appearance: Lines and borders draws the frames; preview has the command line and buttons") {
            let suite = "cc-lines-\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            var old = Theme.classicBlue
            old.lines = RGBColor(hex: Theme.formerLines)!
            defaults.set(try JSONEncoder().encode(old), forKey: "colorTheme")
            try expect(SettingsStore(defaults: defaults).settings.theme.lines == Theme.classicBlue.lines, "old cyan becomes grey")
            var custom = Theme.classicBlue
            custom.lines = RGBColor(hex: Theme.formerLines)!
            defaults.set(try JSONEncoder().encode(custom), forKey: "colorTheme")
            try expect(SettingsStore(defaults: defaults).settings.theme.lines == RGBColor(hex: Theme.formerLines)!, "migrates once")

            // A panel's frame is drawn in the lines colour (bitmaps are in the display's colour space: roughly).
            func near(_ a: RGBColor, _ b: RGBColor) -> Bool {
                abs(Int(a.red) - Int(b.red)) + abs(Int(a.green) - Int(b.green)) + abs(Int(a.blue) - Int(b.blue)) < 80
            }
            var theme = Theme.classicBlue
            theme.lines = RGBColor(red: 255, green: 0, blue: 0)
            let panel = PanelView(model: PanelModel(directory: URL(fileURLWithPath: "/"), lister: FileSystemLister(showHidden: false)))
            panel.frame = NSRect(x: 0, y: 0, width: 300, height: 200)
            panel.theme = theme
            let rep = panel.bitmapImageRepForCachingDisplay(in: panel.bounds)!
            panel.cacheDisplay(in: panel.bounds, to: rep)
            let frameY = Int(panel.layoutInfo.listFrame.maxY) - 1
            let pixel = rep.colorAt(x: 150 * Int(rep.pixelsWide) / 300, y: frameY * Int(rep.pixelsHigh) / 200)!
            try expect(near(RGBColor(pixel), theme.lines), "frame pixel is the lines colour: \(RGBColor(pixel).hex)")

            let options = OptionsWindowController(store: SettingsStore(defaults: defaults))
            func find(_ view: NSView) -> PreviewPair? {
                (view as? PreviewPair) ?? view.subviews.lazy.compactMap(find).first
            }
            let preview = find(options.window!.contentView!)!
            preview.frame = NSRect(x: 0, y: 0, width: 600, height: PreviewPair.preferredHeight)
            preview.layoutSubtreeIfNeeded()
            try expect(preview.commandLine.frame.minY == PreviewPair.panelHeight, "command line under the panels")
            try expect(preview.functionBar.frame.maxY == PreviewPair.preferredHeight, "buttons at the bottom")
            preview.apply(theme, keys: .standard)
            try expect(preview.commandLine.theme == theme && preview.functionBar.theme == theme, "preview follows the theme")
            _ = preview.bitmapImageRepForCachingDisplay(in: preview.bounds).map { preview.cacheDisplay(in: preview.bounds, to: $0) }
            let barRep = preview.commandLine.bitmapImageRepForCachingDisplay(in: preview.commandLine.bounds)!
            preview.commandLine.cacheDisplay(in: preview.commandLine.bounds, to: barRep)
            try expect(near(RGBColor(barRep.colorAt(x: 5, y: 0)!), theme.lines), "separator above the command line")
        }
        runQuotingAndModes(testRunner)
    }

    /// The shell quoting walk as tokenizing, completion and `cd`'s operator check read it; macro codes;
    /// how commands resolve (rules, global mode, interpreters) and where `cd` goes.
    static func runQuotingAndModes(_ testRunner: (String, () throws -> Void) -> Void) {
        testRunner("Shell quoting: tokens, escapes, quotes of the other kind, empty words") {
            let cases: [(String, [String])] = [
                ("a\\ b  c ", ["a b", "c"]),
                ("\"it's\" 'say \"hi\"'", ["it's", "say \"hi\""]),
                ("'' x \"\"", ["", "x", ""]),
                ("\"a\\\"b\"", ["a\"b"]),          // a backslash escapes inside double quotes
                ("'a\\b'", ["a\\b"]),               // ...but not inside single quotes
                ("x\\", ["x"]),                      // a trailing backslash escapes nothing
                ("\"open quote", ["open quote"]),
                ("a\tb\n", ["a", "b"]),
                ("   ", []),
            ]
            for (input, expected) in cases {
                let tokens = ShellEscaping.tokenize(input)
                try expect(tokens == expected, "tokenize(\(input)): \(tokens)")
            }
        }

        testRunner("Shell quoting: cd runs inside the app unless shell operators are bare") {
            let dir = FileManager.default.temporaryDirectory
            var opts = CommandLineOptions.standard
            opts.synchronizeCdWithActivePanel = true
            for inApp in ["cd 'a;b'", "cd a\\;b", "cd \"x|y\"", "cd 'a&b'"] {
                let mode = ExecutionModeResolver.resolve(inApp, activeDirectory: dir, options: opts)
                try expect(mode == .changeDirectory(argument: String(inApp.dropFirst(3))), "\(inApp): \(mode)")
            }
            for shell in ["cd a;ls", "cd a > f", "cd a < f", "cd a &", "cd a|cat"] {
                let mode = ExecutionModeResolver.resolve(shell, activeDirectory: dir, options: opts)
                try expect(mode == .nativeProcess(command: shell), "\(shell): \(mode)")
            }
            opts.synchronizeCdWithActivePanel = false
            try expect(ExecutionModeResolver.resolve("cd x", activeDirectory: dir, options: opts) == .nativeProcess(command: "cd x"),
                       "cd goes to the shell when not synchronized")
        }

        testRunner("Completion: the word under the caret, quoted, escaped, after a folder, hidden names") {
            let fm = FileManager.default
            let dir = fm.temporaryDirectory.appendingPathComponent("cc-word-\(UUID().uuidString)")
            try fm.createDirectory(at: dir.appendingPathComponent("subA"), withIntermediateDirectories: true)
            try fm.createDirectory(at: dir.appendingPathComponent("sub dir"), withIntermediateDirectories: true)
            for name in ["my file.txt", ".hidden", "sfile", "subA/inner.txt"] {
                try Data("x".utf8).write(to: dir.appendingPathComponent(name))
            }
            defer { try? fm.removeItem(at: dir) }
            func done(_ input: String, at cursor: Int? = nil) -> String? {
                CommandAutocomplete.complete(input: input, cursorUTF16Offset: cursor ?? (input as NSString).length,
                                             activeDirectory: dir, environment: [:])?.updatedText
            }
            try expect(done("cat my\\ f") == "cat 'my file.txt'", "escaped space: \(done("cat my\\ f") ?? "nil")")
            try expect(done("cat 'my f") == "cat 'my file.txt", "single-quoted: \(done("cat 'my f") ?? "nil")")
            try expect(done("cat \"my f") == "cat \"my file.txt", "double-quoted")
            try expect(done("cat my\\ f | wc", at: 9) == "cat 'my file.txt' | wc", "the rest of the line stays")
            try expect(done("cat .h") == "cat .hidden", "hidden once a dot is typed")
            try expect(done("cat subA/") == "cat subA/inner.txt", "inside a folder")
            try expect(done("cat subA/in") == "cat subA/inner.txt", "a name inside a folder")
            try expect(done("cat ./my") == "cat './my file.txt'", "after ./")
            try expect(done("cat nope/x") == nil, "no such folder")
            try expect(done("'cd' s") == "'cd' sub", "quoted cd still lists folders only (sub dir/, subA/)")
            let all = CommandAutocomplete.complete(input: "cat ", cursorUTF16Offset: 4, activeDirectory: dir, environment: [:])
            try expect(all?.updatedText == "cat " && Set(all?.candidates.map(\.display) ?? []) == ["my file.txt", "sfile", "sub dir/", "subA/"],
                       "after a space: every visible entry: \(all?.candidates.map(\.display) ?? [])")
        }

        testRunner("Completion: commands, user commands once, PATH executables only") {
            let fm = FileManager.default
            let bin = fm.temporaryDirectory.appendingPathComponent("cc-bin-\(UUID().uuidString)")
            try fm.createDirectory(at: bin, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: bin) }
            try Data("#!/bin/sh\n".utf8).write(to: bin.appendingPathComponent("zzcc-tool"))
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.appendingPathComponent("zzcc-tool").path)
            try Data("text".utf8).write(to: bin.appendingPathComponent("zzcc-text"))
            let users = [UserDefinedCommand(name: "em_twice", command: "a"), UserDefinedCommand(name: "twice", command: "b")]
            let bare = CommandAutocomplete.complete(input: "", cursorUTF16Offset: 0, activeDirectory: bin, userCommands: users, environment: [:])
            let names = bare?.candidates.map(\.display) ?? []
            try expect(names.filter { $0 == "em_twice" }.count == 1 && names.count == InternalCommandDispatcher.allInternalCommands.count + 1,
                       "bare Tab: the commands, each once (\(names.count))")
            let env = ["PATH": "/nonexistent-cc:\(bin.path)"]
            let tool = CommandAutocomplete.complete(input: "zzcc", cursorUTF16Offset: 4, activeDirectory: bin, environment: env)
            try expect(tool?.updatedText == "zzcc-tool" && tool?.candidates.count == 1, "only the executable: \(tool?.candidates ?? [])")
            try expect(CommandAutocomplete.complete(input: "zzcc-nothing", cursorUTF16Offset: 12, activeDirectory: bin, environment: [:]) == nil,
                       "the standard PATH has no such program")
        }

        testRunner("Macro codes: %% %M %O %E %C %F %N %R, unknown codes, quoted words and spacing") {
            let a = URL(fileURLWithPath: "/tmp/cc-a"), b = URL(fileURLWithPath: "/tmp/cc-b")
            let file = FileEntry(name: "report.tar.gz", url: a.appendingPathComponent("report.tar.gz"), kind: .file, size: 1, modified: Date(), permissions: 0o644)
            let other = FileEntry(name: "other.txt", url: b.appendingPathComponent("other.txt"), kind: .file, size: 1, modified: Date(), permissions: 0o644)
            let ctx = CommandContext(activeDirectory: a, inactiveDirectory: b, activeFile: file, inactiveFile: other)
            let exp = try MacroExpander.expand(template: "100%% %M %O %E %C %F %N %X x% %R", context: ctx)
            try expect(exp.arguments == ["100%", "other.txt", "report.tar", "gz", "report.tar.gz", "report.tar.gz", "report.tar.gz",
                                         "%X", "x%", other.url.path], "codes: \(exp.arguments)")
            try expect(exp.temporaryFiles.isEmpty, "no list file without %L")
            let inWord = try MacroExpander.expand(template: "--to=%R --all=%S", context: ctx)
            try expect(inWord.arguments == ["--to=" + other.url.path, "--all=" + file.url.path], "%R, %S inside a word: \(inWord.arguments)")
            let quoted = try MacroExpander.expand(template: "echo  \"%P x\"\t'it\"s %N'", context: ctx)
            try expect(quoted.arguments == ["echo", a.path + "/ x", "it\"s report.tar.gz"], "quoted words: \(quoted.arguments)")
            try expect(quoted.commandString.hasPrefix("echo  '") && quoted.commandString.contains("'\t'"), "spacing kept: \(quoted.commandString)")
            let none = CommandContext(activeDirectory: a, inactiveDirectory: b)
            let empty = try MacroExpander.expand(template: "%N%M%L", context: none)
            defer { empty.cleanupTemporaryFiles() }
            try expect(empty.temporaryFiles.count == 1 && (try String(contentsOf: empty.temporaryFiles[0], encoding: .utf8)) == "",
                       "no files: empty names and an empty list")
        }

        testRunner("Execution modes: rules by name or path, Automatic rules, global modes, interpreters") {
            let dir = FileManager.default.temporaryDirectory
            var opts = CommandLineOptions.standard
            opts.executionMode = .automatic
            opts.executionRules = [CommandExecutionRule(command: " Git ", mode: .terminal),
                                   CommandExecutionRule(command: "vim", mode: .automatic),
                                   CommandExecutionRule(command: "make", mode: .normal)]
            func mode(_ cmd: String) -> ExecutionModeResolver.ResolvedMode {
                ExecutionModeResolver.resolve(cmd, activeDirectory: dir, options: opts)
            }
            try expect(mode("   ") == .empty, "blank")
            try expect(mode("cm_Foo  bar") == .internalCommand(name: "cm_Foo", arguments: "bar"), "cm_ arguments")
            try expect(mode("/usr/bin/git log") == .terminalApp(command: "/usr/bin/git log"), "rule by the path's name")
            try expect(mode("make") == .nativeProcess(command: "make"), "normal rule")
            try expect(mode("vim x") == .terminalApp(command: "vim x"), "Automatic rule: vim is interactive")
            opts.executionMode = .normal
            try expect(mode("vim x") == .nativeProcess(command: "vim x"), "Automatic rule: the global mode decides")
            opts.executionMode = .terminal
            try expect(mode("ls") == .terminalApp(command: "ls"), "global terminal")
            try expect(mode("make") == .nativeProcess(command: "make"), "a rule beats the global mode")

            let interactive: [([String], String, Bool)] = [
                ([], "", false),
                (["vim"], "vim | cat", false),
                (["vim"], "vim > f", false),
                (["python3", "-i", "x.py"], "", true),
                (["node", "--interactive"], "", true),
                (["python3", "-q"], "", true),       // only flags that run nothing
                (["python3", "-c", "print(1)"], "", false),
                (["python3", "-V"], "", false),
                (["/usr/bin/python3", "script.py"], "", false),
                (["ls"], "", false),
            ]
            for (tokens, raw, expected) in interactive {
                let result = ExecutionModeResolver.requiresInteractiveTerminal(tokens: tokens, rawCommand: raw.isEmpty ? tokens.joined(separator: " ") : raw)
                try expect(result == expected, "\(tokens) \(raw): \(result)")
            }
        }

        testRunner("cd targets: home, previous folder, relative, quoted, missing, not a folder") {
            let fm = FileManager.default
            let dir = fm.temporaryDirectory.appendingPathComponent("cc-cd-\(UUID().uuidString)").resolvingSymlinksInPath()
            try fm.createDirectory(at: dir.appendingPathComponent("sub dir"), withIntermediateDirectories: true)
            try Data("x".utf8).write(to: dir.appendingPathComponent("file"))
            defer { try? fm.removeItem(at: dir) }
            func cd(_ arg: String, previous: URL? = nil) -> InternalCommandDispatcher.DispatchOutcome {
                InternalCommandDispatcher.resolveChangeDirectory(argument: arg, activeDirectory: dir, previousDirectory: previous)
            }
            let home = FileManager.default.homeDirectoryForCurrentUser
            try expect(cd("") == .navigateActivePanel(home) && cd(" ~ ") == .navigateActivePanel(home), "home")
            try expect(cd("-") == .error("cd: no previous directory for active panel"), "no previous folder")
            try expect(cd("-", previous: dir.appendingPathComponent("sub dir")) == .navigateActivePanel(dir.appendingPathComponent("sub dir")), "previous")
            try expect(cd("'sub dir'") == .navigateActivePanel(dir.appendingPathComponent("sub dir").standardizedFileURL), "quoted relative")
            try expect(cd("nope") == .error("cd: no such file or directory: \(dir.appendingPathComponent("nope").path)"), "missing")
            try expect(cd("file") == .error("cd: not a directory: \(dir.appendingPathComponent("file").path)"), "not a folder")
        }
    }
}
