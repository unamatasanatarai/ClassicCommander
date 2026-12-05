import AppKit
import Foundation

public struct CommandLineError: Error, LocalizedError, Equatable {
    public let message: String
    public init(message: String) { self.message = message }
    public var errorDescription: String? { message }
}

/// Launches interactive commands and `Shift+Enter` sessions in Apple Terminal.app (with independent
/// fallback when a user-configured external terminal is unavailable).
public enum TerminalAppRunner {
    public struct Request: Equatable {
        public let command: String
        public let workingDirectory: URL
        public let useNewWindow: Bool
        public let shellPath: String
        public let terminalAppPath: String
        public let terminalArgumentsTemplate: String

        public init(
            command: String,
            workingDirectory: URL,
            useNewWindow: Bool = true,
            shellPath: String = "/bin/zsh",
            terminalAppPath: String = TerminalLauncher.defaultApp,
            terminalArgumentsTemplate: String = ""
        ) {
            self.command = command
            self.workingDirectory = workingDirectory
            self.useNewWindow = useNewWindow
            self.shellPath = shellPath
            self.terminalAppPath = terminalAppPath
            self.terminalArgumentsTemplate = terminalArgumentsTemplate
        }
    }

    /// Test hook: intercepts Terminal.app launches during unit tests.
    public static var runOverride: ((Request) -> Result<Void, CommandLineError>)?

    /// Runs AppleScript source (off the main thread): nil on success, else the error number and message.
    /// Tests replace it, so no test ever drives the real Terminal.
    static var executeAppleScript: (String) -> (number: Int, message: String)? = runAppleScript

    static func runAppleScript(_ source: String) -> (number: Int, message: String)? {
        var errorDict: NSDictionary?
        guard NSAppleScript(source: source)?.executeAndReturnError(&errorDict) == nil else { return nil }
        return (errorDict?[NSAppleScript.errorNumber] as? Int ?? 0,
                errorDict?[NSAppleScript.errorMessage] as? String ?? "Unknown AppleScript error")
    }

    /// Builds the shell script line executed inside Terminal.app's session.
    public static func terminalShellCommand(for request: Request) -> String {
        let cdPart = "cd \(ShellEscaping.quote(request.workingDirectory.path))"
        let trimmed = request.command.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return cdPart
        }
        return "\(cdPart) && \(trimmed)"
    }

    /// Builds the AppleScript that opens a Terminal.app session and runs `request`.
    public static func appleScriptSource(for request: Request) -> String {
        let shellCmd = terminalShellCommand(for: request)
        let escapedForAppleScript = shellCmd
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        if request.useNewWindow {
            return """
            tell application "Terminal"
                activate
                do script "\(escapedForAppleScript)"
            end tell
            """
        } else {
            return """
            tell application "Terminal"
                activate
                if (count of windows) > 0 then
                    do script "\(escapedForAppleScript)" in front window
                else
                    do script "\(escapedForAppleScript)"
                end if
            end tell
            """
        }
    }

    /// Executes `request` in Apple Terminal.app.
    public static func run(_ request: Request, completion: @escaping (Result<Void, CommandLineError>) -> Void) {
        if let override = runOverride {
            completion(override(request))
            return
        }

        let resolvedApp = request.terminalAppPath.isEmpty
            ? TerminalLauncher.defaultApp
            : (request.terminalAppPath as NSString).expandingTildeInPath
        let isDefaultTerminal = URL(fileURLWithPath: resolvedApp).standardizedFileURL
            == URL(fileURLWithPath: TerminalLauncher.defaultApp).standardizedFileURL

        if !isDefaultTerminal && FileManager.default.fileExists(atPath: resolvedApp) {
            let launch = externalCommandLaunch(appPath: resolvedApp, template: request.terminalArgumentsTemplate, request: request)
            Modal.launch(launch) { _ in
                // Independent fallback to Apple Terminal.app if the configured terminal fails to launch.
                runInAppleTerminal(request, completion: completion)
            }
            completion(.success(()))
            return
        }

        runInAppleTerminal(request, completion: completion)
    }

    private static func externalCommandLaunch(appPath: String, template: String, request: Request) -> TerminalLauncher.Launch {
        let base = TerminalLauncher.launch(appPath: appPath, template: template, folder: request.workingDirectory)
        let trimmedCmd = request.command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedCmd.isEmpty else { return base }

        let shell = request.shellPath.isEmpty ? "/bin/zsh" : request.shellPath
        let keepOpenScript = "\(trimmedCmd); exec \(ShellEscaping.quote(shell))"
        switch base {
        case let .run(app, args):
            return .run(app: app, arguments: args + ["-e", shell, "-c", keepOpenScript])
        case let .openFolder(app, folder):
            return .run(app: app, arguments: ["--working-directory", folder.path, "-e", shell, "-c", keepOpenScript])
        }
    }

    private static func runInAppleTerminal(_ request: Request, completion: @escaping (Result<Void, CommandLineError>) -> Void) {

        guard FileManager.default.fileExists(atPath: TerminalLauncher.defaultApp) else {
            completion(.failure(CommandLineError(message: "Apple Terminal.app could not be found at \(TerminalLauncher.defaultApp).")))
            return
        }

        let source = appleScriptSource(for: request)
        let execute = executeAppleScript
        DispatchQueue.global(qos: .userInitiated).async {
            let failure = execute(source)
            DispatchQueue.main.async {
                guard let (errorNumber, errorMsg) = failure else {
                    completion(.success(()))
                    return
                }
                if errorNumber == -1743 {
                    completion(.failure(CommandLineError(
                        message: "Terminal automation permission was denied. Allow ClassicCommander to control Terminal in System Settings → Privacy & Security → Automation."
                    )))
                } else {
                    completion(.failure(CommandLineError(
                        message: "Could not run command in Terminal.app: \(errorMsg)"
                    )))
                }
            }
        }
    }

    /// Opens a terminal at `folder` using the configured terminal in `OperationOptions`,
    /// falling back independently to Apple Terminal.app if the selected terminal is unavailable.
    public static func openTerminalWithFallback(
        appPath: String,
        template: String,
        folder: URL,
        fallbackOnError: @escaping (Result<Void, CommandLineError>) -> Void
    ) {
        let resolvedApp = appPath.isEmpty ? TerminalLauncher.defaultApp : (appPath as NSString).expandingTildeInPath
        if resolvedApp != TerminalLauncher.defaultApp && !FileManager.default.fileExists(atPath: resolvedApp) {
            // Selected terminal is unavailable: fall back independently to Terminal.app without custom arguments.
            run(Request(command: "", workingDirectory: folder, useNewWindow: true), completion: fallbackOnError)
            return
        }

        let launch = TerminalLauncher.launch(appPath: resolvedApp, template: template, folder: folder)
        Modal.launch(launch) { _ in
            // If launching the configured terminal failed, fall back independently to Terminal.app.
            if resolvedApp != TerminalLauncher.defaultApp {
                run(Request(command: "", workingDirectory: folder, useNewWindow: true), completion: fallbackOnError)
            } else {
                fallbackOnError(.failure(CommandLineError(message: "Failed to launch Terminal.app.")))
            }
        }
    }
}
