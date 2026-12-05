import Foundation

/// Runs a non-interactive shell command asynchronously via Foundation `Process`, streaming stdout and stderr.
public final class CommandProcessRunner {
    public struct OutputChunk {
        public let data: Data
        public let isError: Bool
    }

    public struct Completion {
        public let exitCode: Int32
        public let wasCancelled: Bool
        public let errorMessage: String?
    }

    private static let activeLock = NSLock()
    private static var activeRunners: [ObjectIdentifier: CommandProcessRunner] = [:]

    /// Terminates all currently running command-line processes (called on app quit).
    public static func terminateAll() {
        activeLock.lock()
        let snapshot = Array(activeRunners.values)
        activeLock.unlock()
        for runner in snapshot {
            runner.cancel(forceImmediate: true)
        }
    }

    private let process = Process()
    private let stdoutPipe = Pipe()
    private let stderrPipe = Pipe()
    private let stateLock = NSLock()
    private var cancelled = false
    private var finished = false
    private var temporaryFiles: [URL] = []

    public init() {}

    /// Builds the process environment: inherits the current process environment, ensures standard
    /// Homebrew / local tool paths are present in `PATH`, and merges user-configured overrides.
    public static func buildEnvironment(options: CommandLineOptions, base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var env = base
        let extraPaths = ["/opt/homebrew/bin", "/opt/homebrew/sbin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        let currentPath = env["PATH"] ?? ""
        var components = currentPath.split(separator: ":").map(String.init)
        for p in extraPaths where !components.contains(p) {
            components.append(p)
        }
        env["PATH"] = components.joined(separator: ":")
        env["SHELL"] = options.resolvedShellPath
        for (key, value) in options.environmentVariables where !key.isEmpty {
            env[key] = value
        }
        return env
    }

    public func start(
        command: String,
        workingDirectory: URL,
        options: CommandLineOptions,
        temporaryFiles: [URL] = [],
        onOutput: @escaping (OutputChunk) -> Void,
        onCompletion: @escaping (Completion) -> Void
    ) {
        self.temporaryFiles = temporaryFiles

        let shellPath = options.resolvedShellPath
        guard FileManager.default.isExecutableFile(atPath: shellPath) else {
            return failBeforeStart(127, "Configured shell is not executable: \(shellPath)", onCompletion)
        }

        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: workingDirectory.path, isDirectory: &isDir), isDir.boolValue else {
            return failBeforeStart(1, "Working directory is unavailable: \(workingDirectory.path)", onCompletion)
        }

        process.executableURL = URL(fileURLWithPath: shellPath)
        process.arguments = ["-c", command]
        process.currentDirectoryURL = workingDirectory
        process.environment = Self.buildEnvironment(options: options)
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        process.standardInput = FileHandle.nullDevice

        let id = ObjectIdentifier(self)
        Self.activeLock.lock()
        Self.activeRunners[id] = self
        Self.activeLock.unlock()

        let ioQueue = DispatchQueue(label: "ClassicCommander.CommandProcessIO.\(id)")
        let outHandle = stdoutPipe.fileHandleForReading
        let errHandle = stderrPipe.fileHandleForReading

        // Coalesce rapid chunks (e.g., `cat /dev/random` or `yes`) so we never flood the main thread.
        var pendingOut = Data()
        var pendingErr = Data()
        var flushScheduled = false
        let maxBatchBytes = 64 * 1024

        func flushPending() {
            flushScheduled = false
            let outChunk = pendingOut
            let errChunk = pendingErr
            pendingOut.removeAll(keepingCapacity: true)
            pendingErr.removeAll(keepingCapacity: true)
            if outChunk.isEmpty && errChunk.isEmpty { return }
            DispatchQueue.main.async {
                if !outChunk.isEmpty { onOutput(OutputChunk(data: outChunk, isError: false)) }
                if !errChunk.isEmpty { onOutput(OutputChunk(data: errChunk, isError: true)) }
            }
        }

        func enqueue(_ data: Data, isError: Bool) {
            ioQueue.async {
                if isError {
                    pendingErr.append(data)
                    if pendingErr.count > maxBatchBytes {
                        pendingErr = Data(pendingErr.suffix(maxBatchBytes))
                    }
                } else {
                    pendingOut.append(data)
                    if pendingOut.count > maxBatchBytes {
                        pendingOut = Data(pendingOut.suffix(maxBatchBytes))
                    }
                }
                if !flushScheduled {
                    flushScheduled = true
                    ioQueue.asyncAfter(deadline: .now() + 0.05) {
                        flushPending()
                    }
                }
            }
        }

        outHandle.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
            } else {
                enqueue(data, isError: false)
            }
        }

        errHandle.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
            } else {
                enqueue(data, isError: true)
            }
        }

        process.terminationHandler = { [weak self] proc in
            guard let self = self else { return }
            outHandle.readabilityHandler = nil
            errHandle.readabilityHandler = nil

            let remainingOut = outHandle.readDataToEndOfFile()
            let remainingErr = errHandle.readDataToEndOfFile()

            Self.activeLock.lock()
            Self.activeRunners.removeValue(forKey: id)
            Self.activeLock.unlock()

            self.stateLock.lock()
            self.finished = true
            let wasCancelled = self.cancelled
            self.stateLock.unlock()

            self.cleanupTempFiles()

            ioQueue.async {
                if !remainingOut.isEmpty { pendingOut.append(remainingOut) }
                if !remainingErr.isEmpty { pendingErr.append(remainingErr) }
                flushPending()
                DispatchQueue.main.async {
                    onCompletion(Completion(exitCode: proc.terminationStatus, wasCancelled: wasCancelled, errorMessage: nil))
                }
            }
        }

        do {
            try process.run()
        } catch {
            outHandle.readabilityHandler = nil
            errHandle.readabilityHandler = nil
            Self.activeLock.lock()
            Self.activeRunners.removeValue(forKey: id)
            Self.activeLock.unlock()
            failBeforeStart(1, error.localizedDescription, onCompletion)
        }
    }

    /// The command never ran: its temporary files go, and the caller hears why (on the main thread).
    private func failBeforeStart(_ code: Int32, _ message: String, _ onCompletion: @escaping (Completion) -> Void) {
        cleanupTempFiles()
        DispatchQueue.main.async {
            onCompletion(Completion(exitCode: code, wasCancelled: false, errorMessage: message))
        }
    }

    public func cancel(forceImmediate: Bool = false) {
        stateLock.lock()
        guard !finished else {
            stateLock.unlock()
            return
        }
        cancelled = true
        stateLock.unlock()

        guard process.isRunning else { return }
        let pid = process.processIdentifier
        if forceImmediate {
            kill(pid, SIGKILL)
            return
        }
        process.interrupt()
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self = self, self.process.isRunning else { return }
            self.process.terminate()
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.4) { [weak self] in
                guard let self = self, self.process.isRunning else { return }
                kill(pid, SIGKILL)
            }
        }
    }

    private func cleanupTempFiles() {
        for url in temporaryFiles {
            try? FileManager.default.removeItem(at: url)
        }
        temporaryFiles.removeAll()
    }
}
