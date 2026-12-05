import Foundation

/// Where FTP Connect shows a new connection.
public enum NewConnectionPlace: String, Codable, CaseIterable {
    case activePanel, newTab

    public var label: String { self == .activePanel ? "In the active panel" : "In a new tab of the active panel" }
}

/// Options → FTP: the settings every FTP / FTPS connection shares (each connection keeps its own
/// host, security, passive mode and transfer mode; the defaults here apply to new connections).
public struct FTPOptions: Equatable, Codable {
    /// Tries again this many times when the server is busy or the connection drops (0: never).
    public var retries = 2
    /// Seconds between those tries.
    public var retryDelay = 5
    /// The transfer mode of a new connection.
    public var defaultTransferMode: FTPTransferMode = .binary
    public var openConnectionsIn: NewConnectionPlace = .activePanel
    /// Every FTP command is written to `logPath` (passwords never are).
    public var writeLog = false
    public var logPath = "~/Library/Logs/ClassicCommander FTP.log"
    /// Passive mode for new connections.
    public var passiveByDefault = true
    /// Active (PORT) mode: listen only on ports in this range (for a firewall that opens only these).
    public var limitPorts = false
    public var portRangeStart = 10000
    public var portRangeEnd = 11000
    /// Active (PORT) mode: tell the server this address instead of this Mac's (behind NAT).
    public var useExternalAddress = false
    public var externalAddress = ""
    /// A transfer that receives no data for `stallSeconds` is broken off and resumed where it stopped.
    public var resumeStalled = true
    public var stallSeconds = 90

    public static let retryRange = 0...20
    public static let delayRange = 1...120
    public static let portRange = 1024...65535
    public static let stallRange = 5...600

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func opt<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback }
        func clamp(_ v: Int, _ r: ClosedRange<Int>) -> Int { min(r.upperBound, max(r.lowerBound, v)) }
        retries = clamp(opt(.retries, 2), Self.retryRange)
        retryDelay = clamp(opt(.retryDelay, 5), Self.delayRange)
        defaultTransferMode = opt(.defaultTransferMode, .binary)
        openConnectionsIn = opt(.openConnectionsIn, .activePanel)
        writeLog = opt(.writeLog, false)
        logPath = opt(.logPath, Self().logPath)
        passiveByDefault = opt(.passiveByDefault, true)
        limitPorts = opt(.limitPorts, false)
        portRangeStart = clamp(opt(.portRangeStart, 10000), Self.portRange)
        portRangeEnd = clamp(opt(.portRangeEnd, 11000), Self.portRange)
        useExternalAddress = opt(.useExternalAddress, false)
        externalAddress = opt(.externalAddress, "")
        resumeStalled = opt(.resumeStalled, true)
        stallSeconds = clamp(opt(.stallSeconds, 90), Self.stallRange)
    }

    public static let standard = FTPOptions()

    /// The options the FTP clients and the queue use now; the app sets it from the saved settings.
    public static var current = FTPOptions()

    /// A host name or IP address that is safe to hand to curl (letters, digits, ". - : [ ]"); nil otherwise.
    public static func validAddress(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespaces)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-:[]"))
        guard !t.isEmpty, t.count <= 253, t.unicodeScalars.allSatisfy({ allowed.contains($0) && $0.isASCII }) else { return nil }
        return t
    }

    /// curl's --ftp-port value for active mode: "-" (this Mac's address), an external address, a
    /// port range (":10000-11000"), or both.
    public var activePortArgument: String {
        let address = useExternalAddress ? Self.validAddress(externalAddress) : nil
        let low = min(portRangeStart, portRangeEnd), high = max(portRangeStart, portRangeEnd)
        let ports = limitPorts ? ":\(low)-\(high)" : ""
        if let address = address { return address + ports }
        return ports.isEmpty ? "-" : ports
    }

    /// Retries and the stall limit, for every curl call.
    public var curlArguments: [String] {
        var args = ["--speed-limit", "1", "--speed-time", String(stallSeconds)]
        if retries > 0 { args += ["--retry", String(retries), "--retry-delay", String(retryDelay)] }
        return args
    }

    /// The log file, with "~" expanded.
    public var logURL: URL { URL(fileURLWithPath: (logPath as NSString).expandingTildeInPath) }

    /// Appends one line to the log when logging is on: time, server, what was done, how it ended.
    public func log(host: String, command: String, outcome: String, now: Date = Date()) {
        guard writeLog else { return }
        let stamp = ISO8601DateFormatter.string(from: now, timeZone: .current, formatOptions: [.withFullDate, .withFullTime, .withSpaceBetweenDateAndTime])
        let line = "\(stamp)  \(host)  \(command)  →  \(outcome)\n"
        let url = logURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        defer { try? handle.close() }
        handle.seekToEndOfFile()
        handle.write(Data(line.utf8))
    }
}
