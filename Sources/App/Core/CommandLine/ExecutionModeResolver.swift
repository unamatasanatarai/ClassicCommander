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
        // Blank input has no tokens; anything else has at least one (`''` is an empty word).
        let tokens = ShellEscaping.tokenize(trimmed)
        guard let first = tokens.first else { return .empty }

        // 1–3. `cd`, `cm_` and `em_` are handled inside the app.
        if let builtIn = builtInMode(trimmed, first: first, options: options) {
            return builtIn
        }

        // 4. Direct .app bundle launch (e.g. `/Applications/Calculator.app`)
        if !shiftPressed, let appURL = resolveAppBundle(first, relativeTo: activeDirectory) {
            return .appBundle(url: appURL, arguments: Array(tokens.dropFirst()))
        }

        // 5. Shift+Enter always runs in Terminal.app
        if shiftPressed {
            return .terminalApp(command: trimmed)
        }

        // 6–7. A user execution rule, else the global execution mode.
        return configuredMode(trimmed, tokens: tokens, options: options)
    }

    /// Native process or Terminal.app, as a user execution rule or the global execution mode says; Automatic
    /// sends interactive programs to the terminal.
    private static func configuredMode(_ trimmed: String, tokens: [String], options: CommandLineOptions) -> ResolvedMode {
        switch ruleMode(for: tokens[0], options: options) ?? options.executionMode {
        case .normal:
            return .nativeProcess(command: trimmed)
        case .terminal:
            return .terminalApp(command: trimmed)
        case .automatic:
            let interactive = requiresInteractiveTerminal(tokens: tokens, rawCommand: trimmed)
            return interactive ? .terminalApp(command: trimmed) : .nativeProcess(command: trimmed)
        }
    }

    /// Internal `cd` (only standalone `cd` without shell operators like `&&`, `;`, `|`), internal `cm_` commands and
    /// user-defined `em_` commands; nil for anything the system runs.
    private static func builtInMode(_ trimmed: String, first: String, options: CommandLineOptions) -> ResolvedMode? {
        let lowerFirst = first.lowercased()
        if lowerFirst == "cd" && options.synchronizeCdWithActivePanel && !containsShellOperators(trimmed) {
            return .changeDirectory(argument: String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces))
        }
        let arguments = String(trimmed.dropFirst(first.count)).trimmingCharacters(in: .whitespaces)
        if lowerFirst.hasPrefix("cm_") {
            return .internalCommand(name: first, arguments: arguments)
        }
        if lowerFirst.hasPrefix("em_") {
            return .userCommand(name: first, arguments: arguments)
        }
        return nil
    }

    /// The mode a user execution rule sets for this command (matched by name or by path's last part); nil when
    /// no rule matches or the rule says Automatic, so the global mode decides.
    private static func ruleMode(for first: String, options: CommandLineOptions) -> CommandLineExecutionMode? {
        let lowerFirst = first.lowercased()
        let basename = URL(fileURLWithPath: first).lastPathComponent.lowercased()
        let rule = options.executionRules.first {
            let ruleCmd = $0.command.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return ruleCmd == lowerFirst || ruleCmd == basename
        }
        return rule?.mode == .automatic ? nil : rule?.mode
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
        guard let flags = interpreterFlagsWithNonInteractiveExecution[cmd] else { return false }
        return interpreterIsInteractive(arguments: Array(tokens.dropFirst()), nonInteractiveFlags: flags)
    }

    /// An interpreter is interactive when asked (`-i`), when started bare, or when given only option flags that
    /// neither run code nor print and exit (a non-interactive flag or a script argument runs normally).
    private static func interpreterIsInteractive(arguments args: [String], nonInteractiveFlags flags: Set<String>) -> Bool {
        if args.contains("-i") || args.contains("--interactive") || args.isEmpty {
            return true
        }
        return !args.contains { flags.contains($0) || !$0.hasPrefix("-") }
    }

    private static func containsShellOperators(_ command: String) -> Bool {
        ShellEscaping.scanQuoting(command).contains { $0.bare && "|;&><".contains($0.ch) }
    }
}
