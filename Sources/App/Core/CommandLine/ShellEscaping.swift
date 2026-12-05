import Foundation

/// POSIX / zsh / bash shell quoting, path resolution, and Total Commander parameter macro expansion.
public enum ShellEscaping {
    /// Characters that are safe unquoted in POSIX / zsh / bash shells.
    private static let safeCharacters = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_.,:/@+=-"
    )

    /// Escapes a string for safe inclusion as a single shell argument.
    /// Uses single quotes when needed (e.g. `'My Project (Final).txt'`).
    public static func quote(_ value: String) -> String {
        if value.isEmpty { return "''" }
        if value.unicodeScalars.allSatisfy({ safeCharacters.contains($0) }) {
            return value
        }
        // Inside single quotes, only `'` itself needs closing, escaping, and reopening: '\''
        return "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Expands `~` and resolves relative paths against `baseDirectory`.
    public static func resolvePath(_ raw: String, relativeTo baseDirectory: URL) -> URL {
        let expanded = (raw as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") {
            return URL(fileURLWithPath: expanded).standardizedFileURL
        }
        return baseDirectory.appendingPathComponent(expanded).standardizedFileURL
    }

    /// Splits a command string into shell-like tokens, respecting single quotes, double quotes, and backslashes.
    public static func tokenize(_ input: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inSingle = false
        var inDouble = false
        var escaped = false
        var hasToken = false

        for ch in input {
            if escaped {
                current.append(ch)
                escaped = false
                hasToken = true
                continue
            }
            if ch == "\\" && !inSingle {
                escaped = true
                hasToken = true
                continue
            }
            if ch == "'" && !inDouble {
                inSingle.toggle()
                hasToken = true
                continue
            }
            if ch == "\"" && !inSingle {
                inDouble.toggle()
                hasToken = true
                continue
            }
            if ch.isWhitespace && !inSingle && !inDouble {
                if hasToken {
                    tokens.append(current)
                    current = ""
                    hasToken = false
                }
                continue
            }
            current.append(ch)
            hasToken = true
        }
        if hasToken { tokens.append(current) }
        return tokens
    }
}

/// Expands Total Commander-compatible parameter macros (`%P`, `%T`, `%N`, `%M`, `%S`, `%R`, `%L`, `%F`, `%O`, `%E`, `%C`, `%%`).
public enum MacroExpander {
    public struct ExpansionResult {
        public let commandString: String
        public let arguments: [String]
        public let temporaryFiles: [URL]

        public func cleanupTemporaryFiles() {
            for url in temporaryFiles {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    /// Expands `template` against `context`.
    /// - Returns: Both a shell-quoted command string and tokenized arguments (with `%S`/`%R` kept as separate arguments),
    ///   plus any temporary `%L` list files that the caller should clean up after execution.
    public static func expand(template: String, context: CommandContext) throws -> ExpansionResult {
        var tempFiles: [URL] = []
        let rawTokens = splitTemplatePreservingWhitespace(template)
        var expandedTokens: [String] = []
        var shellStringParts: [String] = []

        for part in rawTokens {
            if part.isWhitespace {
                shellStringParts.append(part.text)
                continue
            }
            let expanded = try expandToken(part.text, context: context, tempFiles: &tempFiles)
            expandedTokens.append(contentsOf: expanded)
            shellStringParts.append(expanded.map(ShellEscaping.quote).joined(separator: " "))
        }

        return ExpansionResult(
            commandString: shellStringParts.joined(),
            arguments: expandedTokens,
            temporaryFiles: tempFiles
        )
    }

    private struct TemplatePart {
        let text: String
        let isWhitespace: Bool
    }

    private static func splitTemplatePreservingWhitespace(_ template: String) -> [TemplatePart] {
        var parts: [TemplatePart] = []
        var current = ""
        var currentIsSpace: Bool?
        var inQuotes = false
        var quoteChar: Character = "\""

        for ch in template {
            if (ch == "\"" || ch == "'") {
                if !inQuotes {
                    inQuotes = true
                    quoteChar = ch
                } else if quoteChar == ch {
                    inQuotes = false
                }
            }
            let isSpace = ch.isWhitespace && !inQuotes
            if let prev = currentIsSpace, prev != isSpace {
                parts.append(TemplatePart(text: current, isWhitespace: prev))
                current = ""
            }
            current.append(ch)
            currentIsSpace = isSpace
        }
        if !current.isEmpty, let isSpace = currentIsSpace {
            parts.append(TemplatePart(text: current, isWhitespace: isSpace))
        }
        return parts
    }

    private static func expandToken(_ token: String, context: CommandContext, tempFiles: inout [URL]) throws -> [String] {
        let unquoted = stripOuterQuotes(token)
        // Standalone multi-file macros expand to one argument per selected file.
        if unquoted == "%S" {
            let files = selectionURLs(entries: context.selectedFiles, fallback: context.activeFile, directory: context.activeDirectory)
            return files.map(\.path)
        }
        if unquoted == "%R" {
            let files = selectionURLs(entries: context.inactiveSelectedFiles, fallback: context.inactiveFile, directory: context.inactiveDirectory)
            return files.map(\.path)
        }

        var result = ""
        var idx = unquoted.startIndex
        while idx < unquoted.endIndex {
            let ch = unquoted[idx]
            if ch == "%" {
                let next = unquoted.index(after: idx)
                if next < unquoted.endIndex {
                    let code = unquoted[next]
                    if let replacement = try singleMacroValue(code: code, context: context, tempFiles: &tempFiles) {
                        result += replacement
                        idx = unquoted.index(after: next)
                        continue
                    }
                }
            }
            result.append(ch)
            idx = unquoted.index(after: idx)
        }
        return [result]
    }

    private static func stripOuterQuotes(_ s: String) -> String {
        guard s.count >= 2 else { return s }
        if (s.hasPrefix("\"") && s.hasSuffix("\"")) || (s.hasPrefix("'") && s.hasSuffix("'")) {
            return String(s.dropFirst().dropLast())
        }
        return s
    }

    private static func selectionURLs(entries: [FileEntry], fallback: FileEntry?, directory: URL) -> [URL] {
        let list = entries.isEmpty ? (fallback.map { [$0] } ?? []) : entries
        return list.map { $0.url.isFileURL ? $0.url : directory.appendingPathComponent($0.name) }
    }

    private static func singleMacroValue(code: Character, context: CommandContext, tempFiles: inout [URL]) throws -> String? {
        let activeName = context.activeFile?.name ?? ""
        let inactiveName = context.inactiveFile?.name ?? ""
        switch code {
        case "%": return "%"
        case "P": return CommandContext.directoryPathWithSlash(context.activeDirectory)
        case "T": return CommandContext.directoryPathWithSlash(context.inactiveDirectory)
        case "N", "F", "C": return activeName
        case "M": return inactiveName
        case "O": return (activeName as NSString).deletingPathExtension
        case "E": return (activeName as NSString).pathExtension
        case "S":
            let urls = selectionURLs(entries: context.selectedFiles, fallback: context.activeFile, directory: context.activeDirectory)
            return urls.map(\.path).joined(separator: " ")
        case "R":
            let urls = selectionURLs(entries: context.inactiveSelectedFiles, fallback: context.inactiveFile, directory: context.inactiveDirectory)
            return urls.map(\.path).joined(separator: " ")
        case "L":
            let urls = selectionURLs(entries: context.selectedFiles, fallback: context.activeFile, directory: context.activeDirectory)
            let content = urls.map(\.path).joined(separator: "\n") + (urls.isEmpty ? "" : "\n")
            let tempURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("cc-list-\(UUID().uuidString).txt")
            try content.write(to: tempURL, atomically: true, encoding: .utf8)
            tempFiles.append(tempURL)
            return tempURL.path
        default:
            return nil
        }
    }
}
