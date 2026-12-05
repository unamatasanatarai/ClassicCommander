import Foundation

/// Determines how a user-entered command should be executed on macOS.
public enum ExecutionModeResolver {
    public enum ResolvedMode: Equatable {
        case empty
        case changeDirectory(argument: String)
        case internalCommand(name: String, arguments: String)
        case userCommand(name: String, arguments: String)
        case appBundle(url: URL, arguments: [String])
        case nativeProcess(command: String)
        case terminalApp(command: String)
    }

    /// Commands that require an interactive TTY / Terminal.app when run in Automatic mode.
    public static let knownInteractiveCommands: Set<String> = [
        "vim", "vi", "nvim", "nano", "pico", "emacs",
        "less", "more", "most",
        "top", "htop", "btop",
        "ssh", "sftp", "telnet", "ftp",
        "zsh", "bash", "sh", "fish", "csh", "tcsh", "ksh",
        "irb", "pry", "sqlite3", "psql", "mysql", "redis-cli",
        "man", "tmux", "screen", "mc", "ranger",
    ]

    /// Interpreters that are interactive only when invoked without a script or inline-code flag.
    private static let interpreterFlagsWithNonInteractiveExecution: [String: Set<String>] = [
        "python": ["-c", "-m", "-h", "--help", "-V", "--version"],
        "python3": ["-c", "-m", "-h", "--help", "-V", "--version"],
        "python2": ["-c", "-m", "-h", "--help", "-V", "--version"],
        "node": ["-e", "--eval", "-p", "--print", "-c", "--check", "-h", "--help", "-v", "--version"],
    ]

    public static func resolve(
        _ rawInput: String,
        activeDirectory: URL,
        options: CommandLineOptions,
        shiftPressed: Bool = false
    ) -> ResolvedMode {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }

        let tokens = ShellEscaping.tokenize(trimmed)
        guard let first = tokens.first else { return .empty }
        let lowerFirst = first.lowercased()

        // 1. Internal `cd` (only standalone `cd` without shell operators like `&&`, `;`, `|`)
        if lowerFirst == "cd" && options.synchronizeCdWithActivePanel && !containsShellOperators(trimmed) {
            let arg = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            return .changeDirectory(argument: arg)
        }

        // 2. Internal `cm_` commands
        if lowerFirst.hasPrefix("cm_") {
            let arg = String(trimmed.dropFirst(first.count)).trimmingCharacters(in: .whitespaces)
            return .internalCommand(name: first, arguments: arg)
        }

        // 3. User-defined `em_` commands
        if lowerFirst.hasPrefix("em_") {
            let arg = String(trimmed.dropFirst(first.count)).trimmingCharacters(in: .whitespaces)
            return .userCommand(name: first, arguments: arg)
        }

        // 4. Direct .app bundle launch (e.g. `/Applications/Calculator.app`)
        if !shiftPressed, let appURL = resolveAppBundle(first, relativeTo: activeDirectory) {
            return .appBundle(url: appURL, arguments: Array(tokens.dropFirst()))
        }

        // 5. Shift+Enter always runs in Terminal.app
        if shiftPressed {
            return .terminalApp(command: trimmed)
        }

        // 6. User-defined execution rules
        let basename = URL(fileURLWithPath: first).lastPathComponent.lowercased()
        if let rule = options.executionRules.first(where: {
            let ruleCmd = $0.command.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return ruleCmd == lowerFirst || ruleCmd == basename
        }) {
            switch rule.mode {
            case .normal: return .nativeProcess(command: trimmed)
            case .terminal: return .terminalApp(command: trimmed)
            case .automatic: break
            }
        }

        // 7. Global execution mode preference
        switch options.executionMode {
        case .normal:
            return .nativeProcess(command: trimmed)
        case .terminal:
            return .terminalApp(command: trimmed)
        case .automatic:
            if requiresInteractiveTerminal(tokens: tokens, rawCommand: trimmed) {
                return .terminalApp(command: trimmed)
            }
            return .nativeProcess(command: trimmed)
        }
    }

    /// Checks whether `first` points to an existing macOS `.app` bundle directory.
    public static func resolveAppBundle(_ token: String, relativeTo activeDirectory: URL) -> URL? {
        guard token.lowercased().hasSuffix(".app") else { return nil }
        let url = ShellEscaping.resolvePath(token, relativeTo: activeDirectory)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
            return nil
        }
        return url
    }

    /// Determines whether an external command requires an interactive terminal session.
    public static func requiresInteractiveTerminal(tokens: [String], rawCommand: String) -> Bool {
        guard let first = tokens.first else { return false }
        // Pipelines or output redirections are non-interactive batch expressions unless explicitly overridden.
        if rawCommand.contains("|") || rawCommand.contains(">") {
            return false
        }
        let cmd = URL(fileURLWithPath: first).lastPathComponent.lowercased()
        if knownInteractiveCommands.contains(cmd) {
            return true
        }
        if let flags = interpreterFlagsWithNonInteractiveExecution[cmd] {
            let args = Array(tokens.dropFirst())
            if args.contains("-i") || args.contains("--interactive") {
                return true
            }
            if args.isEmpty {
                return true
            }
            // If any flag is a non-interactive flag or there is a non-option script argument, run normally.
            let hasNonInteractiveArg = args.contains { arg in
                flags.contains(arg) || !arg.hasPrefix("-")
            }
            return !hasNonInteractiveArg
        }
        return false
    }

    private static func containsShellOperators(_ command: String) -> Bool {
        var inSingle = false
        var inDouble = false
        var escaped = false
        for ch in command {
            if escaped { escaped = false; continue }
            if ch == "\\" && !inSingle { escaped = true; continue }
            if ch == "'" && !inDouble { inSingle.toggle(); continue }
            if ch == "\"" && !inSingle { inDouble.toggle(); continue }
            if !inSingle && !inDouble && (ch == "|" || ch == ";" || ch == "&" || ch == ">" || ch == "<") {
                return true
            }
        }
        return false
    }
}
