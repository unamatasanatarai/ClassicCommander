import Foundation

/// Native, non-executing command-line autocomplete for executables, internal/user commands,
/// filenames, and directories.
public enum CommandAutocomplete {
    public struct Candidate: Equatable {
        public let display: String
        public let insertion: String
        public let isDirectory: Bool
    }

    public struct Result: Equatable {
        public let updatedText: String
        public let updatedCursorUTF16Offset: Int
        public let candidates: [Candidate]
    }

    public static func complete(
        input: String,
        cursorUTF16Offset: Int,
        activeDirectory: URL,
        userCommands: [UserDefinedCommand] = [],
        environment: [String: String] = CommandProcessRunner.buildEnvironment(options: .standard)
    ) -> Result? {
        let clampedOffset = max(0, min(cursorUTF16Offset, (input as NSString).length))
        let prefixNSString = (input as NSString).substring(to: clampedOffset)
        let suffix = (input as NSString).substring(from: clampedOffset)

        let tokenInfo = extractToken(from: prefixNSString)
        let rawToken = tokenInfo.rawToken
        let isFirstToken = tokenInfo.isFirstToken
        let directoriesOnly = tokenInfo.commandName?.lowercased() == "cd"

        let candidates: [Candidate]
        if isFirstToken && !looksLikePath(rawToken) {
            candidates = completeExecutables(prefix: rawToken, userCommands: userCommands, environment: environment)
        } else {
            candidates = completePaths(
                prefix: rawToken,
                activeDirectory: activeDirectory,
                directoriesOnly: directoriesOnly
            )
        }

        guard !candidates.isEmpty else { return nil }

        let chosenInsertion: String
        if candidates.count == 1 {
            chosenInsertion = candidates[0].insertion
        } else {
            let common = longestCommonPrefix(candidates.map(\.insertion))
            guard common.count > tokenInfo.unescapedToken.count else {
                // No further common prefix: return unchanged text with candidates for popup display.
                return Result(updatedText: input, updatedCursorUTF16Offset: clampedOffset, candidates: candidates)
            }
            chosenInsertion = common
        }

        let formatted = formatInsertion(chosenInsertion, originalPrefix: rawToken, isDirectory: candidates.count == 1 && candidates[0].isDirectory)
        let beforeToken = (prefixNSString as NSString).substring(to: tokenInfo.tokenStartUTF16)
        let newPrefix = beforeToken + formatted
        let newText = newPrefix + suffix
        return Result(
            updatedText: newText,
            updatedCursorUTF16Offset: (newPrefix as NSString).length,
            candidates: candidates
        )
    }

    private struct TokenInfo {
        let tokenStartUTF16: Int
        let rawToken: String
        let unescapedToken: String
        let isFirstToken: Bool
        let commandName: String?
    }

    /// The word the caret is in (from its start up to the caret, quotes and escapes as typed) and the first word
    /// of the line, which picks commands vs paths and `cd`'s folders-only completion.
    private static func extractToken(from prefix: String) -> TokenInfo {
        let chars = Array(prefix)
        var words: [String] = []   // the finished words before the caret's
        var start: Int?            // where the word being typed starts; nil between words
        for (offset, c) in ShellEscaping.scanQuoting(prefix).enumerated() {
            if !(c.bare && c.ch.isWhitespace) {
                start = start ?? offset
                continue
            }
            if let wordStart = start { words.append(String(chars[wordStart..<offset])) }
            start = nil
        }
        let tokenStart = start ?? chars.count
        let rawToken = String(chars[tokenStart...])
        return TokenInfo(
            tokenStartUTF16: String(chars[..<tokenStart]).utf16.count,
            rawToken: rawToken,
            unescapedToken: unquote(rawToken),
            isFirstToken: words.isEmpty,
            commandName: words.first.map(unquote)
        )
    }

    private static func unquote(_ s: String) -> String {
        var out = ""
        var escaped = false
        for ch in s {
            if escaped { out.append(ch); escaped = false; continue }
            if ch == "\\" { escaped = true; continue }
            if ch == "'" || ch == "\"" { continue }
            out.append(ch)
        }
        return out
    }

    private static func looksLikePath(_ token: String) -> Bool {
        let u = unquote(token)
        return u.hasPrefix("/") || u.hasPrefix("./") || u.hasPrefix("../") || u.hasPrefix("~")
    }

    private static func completeExecutables(
        prefix: String,
        userCommands: [UserDefinedCommand],
        environment: [String: String]
    ) -> [Candidate] {
        let query = unquote(prefix)
        let lowerQuery = query.lowercased()
        var seen = Set<String>()
        var results: [Candidate] = []

        // 1. Internal `cm_` and user `em_` commands.
        let commandNames = InternalCommandDispatcher.allInternalCommands.map(\.name) + userCommands.map(\.canonicalName)
        for name in commandNames where name.lowercased().hasPrefix(lowerQuery) && seen.insert(name).inserted {
            results.append(Candidate(display: name, insertion: name, isDirectory: false))
        }

        // 2. Executables on PATH (only when query is non-empty to avoid huge scans on bare Tab).
        if !query.isEmpty {
            for item in executablesOnPath(matching: query, environment: environment) where seen.insert(item).inserted {
                results.append(Candidate(display: item, insertion: item, isDirectory: false))
            }
        }

        return results.sorted { $0.display.localizedStandardCompare($1.display) == .orderedAscending }
    }

    /// Names of the executables in the `PATH` folders that start with `query`, in `PATH` order.
    private static func executablesOnPath(matching query: String, environment: [String: String]) -> [String] {
        let pathEnv = environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        var found: [String] = []
        for dir in pathEnv.split(separator: ":").map(String.init) {
            guard let items = try? FileManager.default.contentsOfDirectory(atPath: dir) else { continue }
            found += items.filter {
                $0.hasPrefix(query) && FileManager.default.isExecutableFile(atPath: (dir as NSString).appendingPathComponent($0))
            }
        }
        return found
    }

    private static func completePaths(
        prefix: String,
        activeDirectory: URL,
        directoriesOnly: Bool
    ) -> [Candidate] {
        let (searchDir, namePrefix, displayDirPrefix) = searchLocation(unquote(prefix), activeDirectory: activeDirectory)
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: searchDir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: []
        ) else {
            return []
        }
        let candidates = contents.compactMap {
            pathCandidate($0, namePrefix: namePrefix, displayDirPrefix: displayDirPrefix, directoriesOnly: directoriesOnly)
        }
        return candidates.sorted { $0.display.localizedStandardCompare($1.display) == .orderedAscending }
    }

    /// Where to list and what to match for a typed path: the folder to read, the start of the name typed after
    /// its last `/`, and the folder part as typed (kept in front of each completion).
    private static func searchLocation(_ typed: String, activeDirectory: URL) -> (dir: URL, namePrefix: String, displayPrefix: String) {
        if typed.isEmpty { return (activeDirectory, "", "") }
        if typed.hasSuffix("/") { return (ShellEscaping.resolvePath(typed, relativeTo: activeDirectory), "", typed) }
        let ns = typed as NSString
        let dirPart = ns.deletingLastPathComponent
        if dirPart.isEmpty { return (activeDirectory, ns.lastPathComponent, "") }
        return (ShellEscaping.resolvePath(dirPart, relativeTo: activeDirectory), ns.lastPathComponent,
                dirPart.hasSuffix("/") ? dirPart : dirPart + "/")
    }

    /// One folder entry as a completion, or nil when it doesn't match what was typed.
    private static func pathCandidate(_ url: URL, namePrefix: String, displayDirPrefix: String, directoriesOnly: Bool) -> Candidate? {
        let name = url.lastPathComponent
        guard nameMatches(name, typed: namePrefix) else { return nil }
        let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        guard isDir || !directoriesOnly else { return nil }
        let slash = isDir ? "/" : ""
        return Candidate(display: name + slash, insertion: displayDirPrefix + name + slash, isDirectory: isDir)
    }

    /// Starts with what was typed; hidden (dot) names only once a dot is typed.
    private static func nameMatches(_ name: String, typed namePrefix: String) -> Bool {
        (namePrefix.hasPrefix(".") || !name.hasPrefix(".")) && (namePrefix.isEmpty || name.hasPrefix(namePrefix))
    }

    private static func formatInsertion(_ value: String, originalPrefix: String, isDirectory: Bool) -> String {
        _ = isDirectory
        if originalPrefix.hasPrefix("'") {
            return "'" + value.replacingOccurrences(of: "'", with: "'\\''")
        }
        if originalPrefix.hasPrefix("\"") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\\\"")
        }
        if value.contains(where: { $0.isWhitespace || $0 == "(" || $0 == ")" || $0 == "&" || $0 == ";" || $0 == "$" }) {
            // Preserve `~/` unquoted so the shell can still expand `~`.
            if value.hasPrefix("~/") {
                let rest = String(value.dropFirst(2))
                return "~/" + ShellEscaping.quote(rest)
            }
            return ShellEscaping.quote(value)
        }
        return value
    }

    private static func longestCommonPrefix(_ strings: [String]) -> String {
        guard let first = strings.first else { return "" }
        var prefix = first
        for s in strings.dropFirst() {
            while !s.hasPrefix(prefix) {
                prefix.removeLast()
                if prefix.isEmpty { return "" }
            }
        }
        return prefix
    }
}
