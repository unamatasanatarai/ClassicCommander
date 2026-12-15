import Cocoa

/// The `ccmd` command installed from the app menu: link states, safety checks, the administrator path
/// (answered by a hook: no password prompt ever shows) and the dialogs. Everything happens in a scratch folder.
public enum CommandLineToolTests {
    struct Fail: Error, CustomStringConvertible { let description: String }

    static func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        if try !condition() { throw Fail(description: message) }
    }

    /// A scratch folder holding a fake ClassicCommander.app (with its script) and a bin folder.
    final class Sandbox {
        let root: URL
        let app: URL
        let bin: URL
        var tool: CommandLineTool { CommandLineTool(appBundle: app, binDirectory: bin) }

        init(withScript: Bool = true) throws {
            let fm = FileManager.default
            root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
                .appendingPathComponent("cc-cli-\(UUID().uuidString)", isDirectory: true).resolvingSymlinksInPath()
            app = root.appendingPathComponent("ClassicCommander.app")
            bin = root.appendingPathComponent("bin")
            let scriptDir = app.appendingPathComponent("Contents/Resources/bin")
            try fm.createDirectory(at: scriptDir, withIntermediateDirectories: true)
            if withScript {
                let script = scriptDir.appendingPathComponent("ccmd")
                try "#!/bin/sh\n".write(to: script, atomically: true, encoding: .utf8)
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
            }
        }

        /// Makes `folder` read-only (as /usr/local/bin is for most users).
        func lock(_ folder: URL) throws {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        }

        deinit {
            let fm = FileManager.default
            if let all = fm.enumerator(atPath: root.path) {
                for case let path as String in all {
                    try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.appendingPathComponent(path).path)
                }
            }
            try? fm.removeItem(at: root)
        }
    }

    /// Answers every alert with `answer` and records the titles asked.
    static func answering(_ answer: NSApplication.ModalResponse, _ body: () throws -> Void) rethrows -> [String] {
        var titles: [String] = []
        Modal.answerAlert = { titles.append($0.messageText); return answer }
        defer { Modal.answerAlert = { _ in .cancel } }
        try body()
        return titles
    }

    public static func run(testRunner: (String, () throws -> Void) -> Void) {
        testRunner("ccmd: link states, install and uninstall as the user") {
            let box = try Sandbox()
            let tool = box.tool
            try expect(tool.script.path.hasSuffix("ClassicCommander.app/Contents/Resources/bin/ccmd"), "script inside the app")
            try expect(tool.links.map(\.lastPathComponent) == ["ccmd", "classic-commander"], "two names")
            try expect(tool.installProblem() == nil && !tool.needsAdministrator && !tool.isInstalled, "ready to install")
            try expect(tool.uninstall() == .done, "nothing to remove: done")
            try expect(tool.install() == .done && tool.isInstalled, "installed (the bin folder is made)")
            try expect(tool.links.allSatisfy { tool.state(of: $0) == .installed }, "both link to the script")
            try expect(tool.install() == .done && tool.isInstalled, "installing again is harmless")

            // A link to another copy is ours to replace; a file is never touched.
            let fm = FileManager.default
            let ccmd = tool.links[0], long = tool.links[1]
            try fm.removeItem(at: ccmd)
            try fm.createSymbolicLink(atPath: ccmd.path, withDestinationPath: "/Elsewhere/ClassicCommander.app/Contents/Resources/bin/ccmd")
            try expect(tool.state(of: ccmd) == .otherCopy && !tool.isInstalled, "another copy's link")
            try fm.removeItem(at: long)
            try "mine".write(to: long, atomically: true, encoding: .utf8)
            try expect(tool.state(of: long) == .foreign, "a file of someone else's")
            try expect(tool.installProblem() == .inTheWay([long]), "the file is in the way")
            try expect(tool.uninstall() == .done, "removes ours")
            try expect(tool.state(of: ccmd) == .missing && tool.state(of: long) == .foreign, "the file stays")
            try fm.removeItem(at: long)
            try fm.createSymbolicLink(atPath: long.path, withDestinationPath: "/usr/bin/true")
            try expect(tool.state(of: long) == .foreign, "a link elsewhere is not ours")
        }

        testRunner("ccmd: problems before installing") {
            let bare = try Sandbox(withScript: false)
            try expect(bare.tool.installProblem() == .scriptMissing, "an old build has no script")
            let moved = CommandLineTool(appBundle: URL(fileURLWithPath: "/private/var/folders/x/AppTranslocation/1/d/ClassicCommander.app"))
            try expect(moved.installProblem() == .temporaryLocation, "a translocated copy")
            try expect(CommandLineTool(appBundle: URL(fileURLWithPath: "/Applications/X.app")).binDirectory.path == "/usr/local/bin", "default folder")
        }

        testRunner("ccmd: the shell's failures are reported") {
            try expect(CommandLineTool.runShell("echo 'no room' >&2; exit 1") == .failed("no room"), "what the shell said")
            try expect(CommandLineTool.runShell("exit 3") == .failed("The command ended with status 3."), "the status when silent")
        }

        testRunner("ccmd: a read-only folder goes through the administrator prompt") {
            let box = try Sandbox()
            try box.lock(box.root.appendingPathComponent("locked"))
            let tool = CommandLineTool(appBundle: box.app, binDirectory: box.root.appendingPathComponent("locked/bin"))
            try expect(tool.needsAdministrator, "the folder it would be made in is read-only")
            // The default runner goes to TerminalAppRunner's hook, which tests make succeed without running anything.
            try expect(tool.install() == .done, "done after the password")
            let saved = CommandLineTool.executeAppleScript
            defer { CommandLineTool.executeAppleScript = saved }
            var sources: [String] = []
            CommandLineTool.executeAppleScript = { sources.append($0); return (-128, "User canceled.") }
            try expect(tool.install() == .cancelled, "Cancel in the prompt")
            try expect(sources.first?.hasPrefix("do shell script \"mkdir -p ") == true
                && sources.first?.hasSuffix("\" with administrator privileges") == true, "an administrator shell script")
            CommandLineTool.executeAppleScript = { _ in (1, "Not allowed.") }
            try expect(tool.install() == .failed("Not allowed."), "the prompt's error")
            try expect(CommandLineTool.administratorSource(for: #"a "b" \c"#) == #"do shell script "a \"b\" \\c" with administrator privileges"#,
                       "quotes and backslashes escaped")
        }

        testRunner("ccmd: the menu's dialogs install and remove") {
            let box = try Sandbox()
            let tool = box.tool
            try expect(CommandLineToolDialogs.menuTitle(for: tool) == "Install Command Line Tool…", "offers to install")
            var asked = answering(.cancel) { CommandLineToolDialogs.run(tool) }
            try expect(asked == ["Install the ccmd command?"] && !tool.isInstalled, "Cancel installs nothing")
            asked = answering(.alertFirstButtonReturn) { CommandLineToolDialogs.run(tool) }
            try expect(asked == ["Install the ccmd command?", "The ccmd command is installed"] && tool.isInstalled, "installed")
            try expect(CommandLineToolDialogs.menuTitle(for: tool) == "Uninstall Command Line Tool…", "offers to remove")
            asked = answering(.cancel) { CommandLineToolDialogs.run(tool) }
            try expect(asked == ["Remove the ccmd command?"] && tool.isInstalled, "Cancel removes nothing")
            asked = answering(.alertFirstButtonReturn) { CommandLineToolDialogs.run(tool) }
            try expect(asked == ["Remove the ccmd command?", "The ccmd command is removed"] && !tool.isInstalled, "removed")

            try "mine".write(to: tool.links[0], atomically: true, encoding: .utf8)
            var alert: NSAlert?
            Modal.answerAlert = { alert = $0; return .alertFirstButtonReturn }
            CommandLineToolDialogs.run(tool)
            Modal.answerAlert = { _ in .cancel }
            try expect(alert?.messageText == "Other files are in the way" && alert?.informativeText.contains("• ccmd: \(tool.links[0].path)") == true,
                       "the file in the way, listed")
            let moved = CommandLineTool(appBundle: URL(fileURLWithPath: "/x/AppTranslocation/ClassicCommander.app"))
            try expect(answering(.alertFirstButtonReturn) { CommandLineToolDialogs.run(moved) } == ["Move ClassicCommander to Applications first"], "moved")
            let bare = try Sandbox(withScript: false)
            try expect(answering(.alertFirstButtonReturn) { CommandLineToolDialogs.run(bare.tool) } == ["This copy has no ccmd command"], "old build")
        }

        testRunner("ccmd: password prompt cancelled or refused") {
            let box = try Sandbox()
            try box.lock(box.root.appendingPathComponent("locked"))
            let tool = CommandLineTool(appBundle: box.app, binDirectory: box.root.appendingPathComponent("locked/bin"))
            try expect(CommandLineToolDialogs.installAlert(tool).informativeText.contains("administrator password"), "says a password is needed")
            try expect(!CommandLineToolDialogs.installAlert(try Sandbox().tool).informativeText.contains("administrator"), "no password: not mentioned")
            let saved = CommandLineTool.executeAppleScript
            defer { CommandLineTool.executeAppleScript = saved }
            CommandLineTool.executeAppleScript = { _ in (-128, "User canceled.") }
            try expect(answering(.alertFirstButtonReturn) { CommandLineToolDialogs.run(tool) } == ["Install the ccmd command?"], "no result after Cancel")
            CommandLineTool.executeAppleScript = { _ in (1, "Not allowed.") }
            var failure: NSAlert?
            Modal.answerAlert = { failure = $0; return .alertFirstButtonReturn }
            CommandLineToolDialogs.run(tool)
            Modal.answerAlert = { _ in .cancel }
            try expect(failure?.messageText == "The ccmd command could not be installed"
                && failure?.informativeText.hasSuffix("Problem: Not allowed.") == true, "the failure and why")
            try expect(CommandLineToolDialogs.failureAlert("x", installing: false).messageText == "The ccmd command could not be removed", "remove failed")
        }

        testRunner("ccmd: the app menu item follows the state and runs the dialogs") {
            let suite = "CLI-\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let app = AppDelegate(settings: SettingsStore(defaults: defaults), windowAutosaveName: "")
            app.activatesApp = false
            let box = try Sandbox()
            app.commandLineTool = box.tool
            let savedMenu = NSApp.mainMenu
            defer { NSApp.mainMenu = savedMenu; app.commanderView?.window?.close() }
            app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
            guard let appMenu = NSApp.mainMenu?.items.first?.submenu,
                  let item = appMenu.items.first(where: { $0.action == #selector(AppDelegate.installOrRemoveCommandLineTool) }) else {
                throw Fail(description: "no menu item")
            }
            try expect(app.validateMenuItem(item) && item.title == "Install Command Line Tool…", "Install… first")
            _ = answering(.alertFirstButtonReturn) { app.installOrRemoveCommandLineTool() }
            try expect(box.tool.isInstalled && app.validateMenuItem(item) && item.title == "Uninstall Command Line Tool…", "then Uninstall…")
            _ = answering(.alertFirstButtonReturn) { app.installOrRemoveCommandLineTool() }
            try expect(!box.tool.isInstalled, "removed from the menu")
            L10n.language = .polish
            defer { L10n.language = .english }
            _ = app.validateMenuItem(item)
            try expect(item.title == "Zainstaluj narzędzie wiersza poleceń…", "in Polish")
        }
    }
}
