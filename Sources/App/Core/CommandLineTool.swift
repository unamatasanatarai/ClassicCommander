import Foundation

/// The `ccmd` / `classic-commander` terminal commands: links in a bin folder (normally /usr/local/bin) to
/// the script inside the app, `Contents/Resources/bin/ccmd`. Installed from the app menu or `make install-cli`.
public struct CommandLineTool {
    public static let names = ["ccmd", "classic-commander"]
    public static let defaultBinDirectory = URL(fileURLWithPath: "/usr/local/bin")
    /// Where the script sits inside any ClassicCommander.app: a link ending so is one of ours.
    static let scriptSuffix = "/Contents/Resources/bin/ccmd"

    public let appBundle: URL
    public let binDirectory: URL

    public init(appBundle: URL, binDirectory: URL = defaultBinDirectory) {
        self.appBundle = appBundle.standardizedFileURL
        self.binDirectory = binDirectory.standardizedFileURL
    }

    /// The script the links point to.
    public var script: URL { URL(fileURLWithPath: appBundle.path + Self.scriptSuffix) }
    /// The links, one per name.
    public var links: [URL] { Self.names.map { binDirectory.appendingPathComponent($0) } }

    /// What is at one link's place.
    public enum LinkState: Equatable {
        case missing
        /// A link to this app's script.
        case installed
        /// A link to another copy of ClassicCommander (moved, or a build): replaced on install, removed on uninstall.
        case otherCopy
        /// Something else (a file, a folder, a link elsewhere): never touched.
        case foreign
    }

    public func state(of link: URL) -> LinkState {
        let fm = FileManager.default
        guard let destination = try? fm.destinationOfSymbolicLink(atPath: link.path) else {
            return fm.fileExists(atPath: link.path) ? .foreign : .missing
        }
        if destination == script.path { return .installed }
        return destination.hasSuffix(Self.scriptSuffix) ? .otherCopy : .foreign
    }

    /// Both commands point to this app (the menu then offers to remove them).
    public var isInstalled: Bool { links.allSatisfy { state(of: $0) == .installed } }

    /// Why installing would not work.
    public enum Problem: Equatable {
        /// This copy of the app has no script (an old build).
        case scriptMissing
        /// Running from a disk image or a copy macOS made to run it from (App Translocation): the links would break.
        case temporaryLocation
        /// Files that are not our links sit where a command would go.
        case inTheWay([URL])
    }

    public func installProblem() -> Problem? {
        if isTemporaryLocation { return .temporaryLocation }
        guard FileManager.default.isExecutableFile(atPath: script.path) else { return .scriptMissing }
        let foreign = links.filter { state(of: $0) == .foreign }
        return foreign.isEmpty ? nil : .inTheWay(foreign)
    }

    var isTemporaryLocation: Bool {
        if appBundle.path.contains("/AppTranslocation/") { return true }
        return (try? appBundle.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true
    }

    /// The bin folder (or, while it does not exist, the folder it would be made in) is not writable by the
    /// user: the commands run after macOS's administrator password prompt.
    public var needsAdministrator: Bool {
        var folder = binDirectory
        while !FileManager.default.fileExists(atPath: folder.path), folder.path != "/" {
            folder = folder.deletingLastPathComponent()
        }
        return !FileManager.default.isWritableFile(atPath: folder.path)
    }

    /// Makes the bin folder when missing and links each name to the script (replacing our old links).
    var installScript: String {
        let q = ShellEscaping.quote
        return (["mkdir -p \(q(binDirectory.path))"] + links.map { "ln -sfn \(q(script.path)) \(q($0.path))" })
            .joined(separator: " && ")
    }

    /// Removes our links (this app's or another copy's), nothing else.
    var uninstallScript: String {
        links.filter { [.installed, .otherCopy].contains(state(of: $0)) }
            .map { "rm -f \(ShellEscaping.quote($0.path))" }
            .joined(separator: " && ")
    }

    public enum Outcome: Equatable {
        case done
        /// The administrator password prompt was cancelled.
        case cancelled
        case failed(String)
    }

    public func install() -> Outcome { run(installScript) }
    public func uninstall() -> Outcome { run(uninstallScript) }

    /// Runs AppleScript source: nil on success, else the error number and message. Tests replace
    /// `TerminalAppRunner.executeAppleScript`, so no test ever shows the password prompt.
    static var executeAppleScript: (String) -> (number: Int, message: String)? = { TerminalAppRunner.executeAppleScript($0) }

    func run(_ script: String) -> Outcome {
        guard !script.isEmpty else { return .done }
        guard needsAdministrator else { return Self.runShell(script) }
        guard let (number, message) = Self.executeAppleScript(Self.administratorSource(for: script)) else { return .done }
        return number == -128 ? .cancelled : .failed(message)   // -128: the user pressed Cancel
    }

    /// `do shell script` with macOS's administrator password prompt.
    static func administratorSource(for script: String) -> String {
        let escaped = script.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return "do shell script \"\(escaped)\" with administrator privileges"
    }

    /// Runs the commands as the user; a failure reports what the shell printed.
    static func runShell(_ script: String) -> Outcome {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script]
        let errors = Pipe()
        process.standardError = errors
        process.standardOutput = FileHandle.nullDevice
        do { try process.run() } catch { return .failed(error.localizedDescription) }
        process.waitUntilExit()
        let output = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if process.terminationStatus == 0 { return .done }
        return .failed(output.isEmpty ? "The command ended with status \(process.terminationStatus)." : output)
    }
}
