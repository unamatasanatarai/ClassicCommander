import Foundation

/// Which system shell the integrated command line uses for shell syntax and one-shot commands.
public enum CommandLineShell: String, Codable, CaseIterable {
    case zsh
    case bash

    public var label: String {
        switch self {
        case .zsh: return "Zsh"
        case .bash: return "Bash"
        }
    }

    public var defaultPath: String {
        switch self {
        case .zsh: return "/bin/zsh"
        case .bash: return "/bin/bash"
        }
    }
}

/// Initial working directory mode for executed commands.
public enum CommandLineWorkingDirectoryMode: String, Codable, CaseIterable {
    case activePanel
    case custom

    public var label: String {
        switch self {
        case .activePanel: return "Active panel"
        case .custom: return "Custom folder"
        }
    }
}

/// How ClassicCommander chooses between the native process runner and Terminal.app.
public enum CommandLineExecutionMode: String, Codable, CaseIterable {
    case automatic
    case normal
    case terminal

    public var label: String {
        switch self {
        case .automatic: return "Automatic"
        case .normal: return "Normal (native process)"
        case .terminal: return "Terminal"
        }
    }
}

/// A user-defined rule mapping a command name or prefix to an explicit execution mode.
public struct CommandExecutionRule: Equatable, Codable {
    public var command: String
    public var mode: CommandLineExecutionMode

    public init(command: String, mode: CommandLineExecutionMode) {
        self.command = command
        self.mode = mode
    }
}

/// A user-defined command (`em_<name>`) configurable in the Command Browser.
public struct UserDefinedCommand: Equatable, Codable {
    public var name: String
    public var command: String
    public var parameters: String
    public var workingDirectory: String
    public var executionMode: CommandLineExecutionMode

    public init(name: String, command: String, parameters: String = "",
                workingDirectory: String = "", executionMode: CommandLineExecutionMode = .automatic) {
        self.name = name
        self.command = command
        self.parameters = parameters
        self.workingDirectory = workingDirectory
        self.executionMode = executionMode
    }

    /// Canonical name with `em_` prefix.
    public var canonicalName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.lowercased().hasPrefix("em_") ? trimmed : "em_" + trimmed
    }
}

/// Options for the integrated command line (Options -> Command Line).
public struct CommandLineOptions: Equatable, Codable {
    public var showCommandLine: Bool = true
    public var shell: CommandLineShell = .bash
    public var shellPath: String = "/bin/bash"
    public var workingDirectoryMode: CommandLineWorkingDirectoryMode = .activePanel
    public var customWorkingDirectory: String = ""
    public var historyEnabled: Bool = true
    public var historyLimit: Int = 1000
    public var autocompleteEnabled: Bool = true
    public var executionMode: CommandLineExecutionMode = .automatic
    public var keepOutputWindowOpen: Bool = false
    public var synchronizeCdWithActivePanel: Bool = true
    public var terminalUseNewWindow: Bool = true
    public var environmentVariables: [String: String] = [:]
    public var executionRules: [CommandExecutionRule] = []
    public var userCommands: [UserDefinedCommand] = []

    public static let historyLimitRange: ClosedRange<Int> = 10...10_000

    public init(
        showCommandLine: Bool = true,
        shell: CommandLineShell = .bash,
        shellPath: String = "/bin/bash",
        workingDirectoryMode: CommandLineWorkingDirectoryMode = .activePanel,
        customWorkingDirectory: String = "",
        historyEnabled: Bool = true,
        historyLimit: Int = 1000,
        autocompleteEnabled: Bool = true,
        executionMode: CommandLineExecutionMode = .automatic,
        keepOutputWindowOpen: Bool = false,
        synchronizeCdWithActivePanel: Bool = true,
        terminalUseNewWindow: Bool = true,
        environmentVariables: [String: String] = [:],
        executionRules: [CommandExecutionRule] = [],
        userCommands: [UserDefinedCommand] = []
    ) {
        self.showCommandLine = showCommandLine
        self.shell = shell
        self.shellPath = shellPath
        self.workingDirectoryMode = workingDirectoryMode
        self.customWorkingDirectory = customWorkingDirectory
        self.historyEnabled = historyEnabled
        self.historyLimit = min(Self.historyLimitRange.upperBound, max(Self.historyLimitRange.lowerBound, historyLimit))
        self.autocompleteEnabled = autocompleteEnabled
        self.executionMode = executionMode
        self.keepOutputWindowOpen = keepOutputWindowOpen
        self.synchronizeCdWithActivePanel = synchronizeCdWithActivePanel
        self.terminalUseNewWindow = terminalUseNewWindow
        self.environmentVariables = environmentVariables
        self.executionRules = executionRules
        self.userCommands = userCommands
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func opt<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        showCommandLine = opt(.showCommandLine, true)
        shell = opt(.shell, .bash)
        let decodedPath = opt(.shellPath, shell.defaultPath)
        shellPath = decodedPath.isEmpty ? shell.defaultPath : decodedPath
        workingDirectoryMode = opt(.workingDirectoryMode, .activePanel)
        customWorkingDirectory = opt(.customWorkingDirectory, "")
        historyEnabled = opt(.historyEnabled, true)
        historyLimit = min(Self.historyLimitRange.upperBound, max(Self.historyLimitRange.lowerBound, opt(.historyLimit, 1000)))
        autocompleteEnabled = opt(.autocompleteEnabled, true)
        executionMode = opt(.executionMode, .automatic)
        keepOutputWindowOpen = opt(.keepOutputWindowOpen, false)
        synchronizeCdWithActivePanel = opt(.synchronizeCdWithActivePanel, true)
        terminalUseNewWindow = opt(.terminalUseNewWindow, true)
        environmentVariables = opt(.environmentVariables, [:])
        executionRules = opt(.executionRules, [])
        userCommands = opt(.userCommands, [])
    }

    public var resolvedShellPath: String {
        let trimmed = shellPath.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? shell.defaultPath : (trimmed as NSString).expandingTildeInPath
    }

    public static let standard = CommandLineOptions()
}
