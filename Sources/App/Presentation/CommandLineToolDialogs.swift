import AppKit

/// App menu → Install / Uninstall Command Line Tool…: the confirmation, the work and the result.
enum CommandLineToolDialogs {
    /// The menu item's title for the tool's state.
    static func menuTitle(for tool: CommandLineTool) -> String {
        tool.isInstalled ? "Uninstall Command Line Tool…" : "Install Command Line Tool…"
    }

    /// Installs, or removes when installed, after asking.
    static func run(_ tool: CommandLineTool) {
        if tool.isInstalled {
            guard Modal.run(uninstallAlert(tool)) == .alertFirstButtonReturn else { return }
            report(tool.uninstall(), installing: false)
        } else {
            if let problem = tool.installProblem() {
                Modal.run(problemAlert(problem, tool: tool))
                return
            }
            guard Modal.run(installAlert(tool)) == .alertFirstButtonReturn else { return }
            report(tool.install(), installing: true)
        }
    }

    private static func report(_ outcome: CommandLineTool.Outcome, installing: Bool) {
        switch outcome {
        case .done: Modal.run(doneAlert(installing: installing))
        case .cancelled: break
        case let .failed(message): Modal.run(failureAlert(message, installing: installing))
        }
    }

    private static func details(_ tool: CommandLineTool) -> String {
        "Commands: \(CommandLineTool.names.joined(separator: ", "))\nFolder: \(tool.binDirectory.path)"
    }

    private static func passwordNote(_ tool: CommandLineTool) -> String {
        tool.needsAdministrator ? "\nmacOS asks for an administrator password to change \(tool.binDirectory.path)." : ""
    }

    static func installAlert(_ tool: CommandLineTool) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Install the ccmd command?"
        alert.informativeText = "Type ccmd in Terminal to open the current folder here, or ccmd ~/dev for another one.\n"
            + details(tool) + "\nPoints to: \(tool.script.path)" + passwordNote(tool)
        alert.addButton(withTitle: "Install")
        alert.addButton(withTitle: "Cancel")
        return alert
    }

    static func uninstallAlert(_ tool: CommandLineTool) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Remove the ccmd command?"
        alert.informativeText = "The links in the folder are removed; the app stays as it is.\n" + details(tool) + passwordNote(tool)
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        return alert
    }

    static func problemAlert(_ problem: CommandLineTool.Problem, tool: CommandLineTool) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        switch problem {
        case .temporaryLocation:
            alert.messageText = "Move ClassicCommander to Applications first"
            alert.informativeText = "It is running from a disk image or a temporary copy, so the command would stop working."
        case .scriptMissing:
            alert.messageText = "This copy has no ccmd command"
            alert.informativeText = "Install a newer ClassicCommander, or build it again with make build."
        case let .inTheWay(paths):
            alert.messageText = "Other files are in the way"
            alert.informativeText = "They are not ClassicCommander's, so they are left as they are. Remove or rename them, then try again.\n"
                + paths.map { "• \($0.lastPathComponent): \($0.path)" }.joined(separator: "\n")
        }
        alert.addButton(withTitle: "OK")
        return alert
    }

    static func doneAlert(installing: Bool) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = installing ? "The ccmd command is installed" : "The ccmd command is removed"
        alert.informativeText = installing
            ? "Type ccmd in a new Terminal window to open the current folder here."
            : "Install it again from the ClassicCommander menu whenever you like."
        alert.addButton(withTitle: "OK")
        return alert
    }

    static func failureAlert(_ message: String, installing: Bool) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = installing ? "The ccmd command could not be installed" : "The ccmd command could not be removed"
        alert.informativeText = "Check the folder's permissions, then try again.\nProblem: \(message)"
        alert.addButton(withTitle: "OK")
        return alert
    }
}
