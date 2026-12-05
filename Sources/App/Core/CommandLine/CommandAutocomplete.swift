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

    private static func extractToken(from prefix: String) -> TokenInfo {
        var inSingle = false
        var inDouble = false
        var escaped = false
        var tokenStartIndex = prefix.startIndex
        var tokenCount = 0
        var inToken = false
        var firstCommand: String?

        var idx = prefix.startIndex
        while idx < prefix.endIndex {
            let ch = prefix[idx]
            if escaped {
                escaped = false
            } else if ch == "\\" && !inSingle {
                escaped = true
                if !inToken { inToken = true; tokenStartIndex = idx }
            } else if ch == "'" && !inDouble {
                inSingle.toggle()
                if !inToken { inToken = true; tokenStartIndex = idx }
            } else if ch == "\"" && !inSingle {
                inDouble.toggle()
                if !inToken { inToken = true; tokenStartIndex = idx }
            } else if ch.isWhitespace && !inSingle && !inDouble {
                if inToken {
                    let tok = String(prefix[tokenStartIndex..<idx])
                    if tokenCount == 0 { firstCommand = unquote(tok) }
                    tokenCount += 1
                    inToken = false
                }
                tokenStartIndex = prefix.index(after: idx)
            } else {
                if !inToken {
                    inToken = true
                    tokenStartIndex = idx
                }
            }
            idx = prefix.index(after: idx)
        }

        let rawToken = inToken ? String(prefix[tokenStartIndex...]) : ""
        let startUTF16 = (String(prefix[..<tokenStartIndex]) as NSString).length
        let isFirst = (tokenCount == 0)
        return TokenInfo(
            tokenStartUTF16: startUTF16,
            rawToken: rawToken,
            unescapedToken: unquote(rawToken),
            isFirstToken: isFirst,
            commandName: isFirst ? nil : firstCommand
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
        for name in InternalCommandDispatcher.allInternalCommands.map(\.name) where name.lowercased().hasPrefix(lowerQuery) {
            if seen.insert(name).inserted {
                results.append(Candidate(display: name, insertion: name, isDirectory: false))
            }
        }
        for cmd in userCommands {
            let name = cmd.canonicalName
            if name.lowercased().hasPrefix(lowerQuery), seen.insert(name).inserted {
                results.append(Candidate(display: name, insertion: name, isDirectory: false))
            }
        }

        // 2. Executables on PATH (only when query is non-empty to avoid huge scans on bare Tab).
        if !query.isEmpty {
            let pathEnv = environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
            for dir in pathEnv.split(separator: ":").map(String.init) {
                guard let items = try? FileManager.default.contentsOfDirectory(atPath: dir) else { continue }
                for item in items where item.hasPrefix(query) {
                    let full = (dir as NSString).appendingPathComponent(item)
                    if FileManager.default.isExecutableFile(atPath: full), seen.insert(item).inserted {
                        results.append(Candidate(display: item, insertion: item, isDirectory: false))
                    }
                }
            }
        }

        return results.sorted { $0.display.localizedStandardCompare($1.display) == .orderedAscending }
    }

    private static func completePaths(
        prefix: String,
        activeDirectory: URL,
        directoriesOnly: Bool
    ) -> [Candidate] {
        let unescaped = unquote(prefix)
        let hasTildePrefix = unescaped.hasPrefix("~")
        let expanded = (unescaped as NSString).expandingTildeInPath

        let searchDir: URL
        let namePrefix: String
        let displayDirPrefix: String

        if unescaped.isEmpty {
            searchDir = activeDirectory
            namePrefix = ""
            displayDirPrefix = ""
        } else if unescaped.hasSuffix("/") {
            searchDir = ShellEscaping.resolvePath(unescaped, relativeTo: activeDirectory)
            namePrefix = ""
            displayDirPrefix = unescaped
        } else {
            let ns = unescaped as NSString
            let dirPart = ns.deletingLastPathComponent
            namePrefix = ns.lastPathComponent
            if dirPart.isEmpty {
                searchDir = activeDirectory
                displayDirPrefix = ""
            } else {
                searchDir = ShellEscaping.resolvePath(dirPart, relativeTo: activeDirectory)
                displayDirPrefix = dirPart.hasSuffix("/") ? dirPart : dirPart + "/"
            }
        }
        _ = expanded
        _ = hasTildePrefix

        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: searchDir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: []
        ) else {
            return []
        }

        let showHidden = namePrefix.hasPrefix(".")
        var candidates: [Candidate] = []
        for url in contents {
            let name = url.lastPathComponent
            if !showHidden && name.hasPrefix(".") { continue }
            if !namePrefix.isEmpty && !name.hasPrefix(namePrefix) { continue }
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if directoriesOnly && !isDir { continue }
            let display = name + (isDir ? "/" : "")
            let insertion = displayDirPrefix + name + (isDir ? "/" : "")
            candidates.append(Candidate(display: display, insertion: insertion, isDirectory: isDir))
        }

        return candidates.sorted { $0.display.localizedStandardCompare($1.display) == .orderedAscending }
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
