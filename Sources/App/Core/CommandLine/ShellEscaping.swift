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
    /// A quoted empty word (`''`) is still a token.
    public static func tokenize(_ input: String) -> [String] {
        var tokens: [String] = []
        var inWord = false
        for (ch, syntax, bare) in scanQuoting(input) {
            let inside = !(bare && ch.isWhitespace)
            if inside && !inWord { tokens.append("") }
            if inside && !syntax { tokens[tokens.count - 1].append(ch) }
            inWord = inside
        }
        return tokens
    }

    /// Reads `input` the way the shell reads quotes, one entry per character: `syntax` is an unescaped quote that
    /// opens or closes, or an escaping backslash (none of them part of the word); `bare` is outside quotes, not
    /// escaped and not syntax — where whitespace splits words and `|`, `;`, `&` are operators.
    /// Tokenizing, completion and operator detection all read quotes through this one walk, so they agree.
    static func scanQuoting(_ input: String) -> [(ch: Character, syntax: Bool, bare: Bool)] {
        var scanned: [(ch: Character, syntax: Bool, bare: Bool)] = []
        var quote: Character?   // the open quote, if any
        var escaped = false
        for ch in input {
            if escaped {
                scanned.append((ch, false, false))
                escaped = false
                continue
            }
            let syntax = isQuotingSyntax(ch, inside: quote)
            scanned.append((ch, syntax, !syntax && quote == nil))
            if ch == "\\" { escaped = syntax } else if syntax { quote = quote == nil ? ch : nil }
        }
        return scanned
    }

    /// A backslash escapes except inside single quotes; a quote opens when none is open and closes its own kind.
    private static func isQuotingSyntax(_ ch: Character, inside quote: Character?) -> Bool {
        ch == "\\" ? quote != "'" : (ch == "'" || ch == "\"") && (quote == nil || quote == ch)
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
        var text: String
        let isWhitespace: Bool
    }

    /// Splits the template into words and the whitespace runs between them, kept as written. Unlike the shell
    /// there are no backslash escapes here: a quote only closes on its own kind, and whitespace inside counts as text.
    private static func splitTemplatePreservingWhitespace(_ template: String) -> [TemplatePart] {
        var parts: [TemplatePart] = []
        var quote: Character?   // the open quote, if any
        for ch in template {
            if quote == ch { quote = nil } else if quote == nil, "\"'".contains(ch) { quote = ch }
            let isSpace = ch.isWhitespace && quote == nil
            if parts.last?.isWhitespace == isSpace {
                parts[parts.count - 1].text.append(ch)
            } else {
                parts.append(TemplatePart(text: String(ch), isWhitespace: isSpace))
            }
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

    /// One `%x` macro's value; nil for a code that is no macro (the text stays as typed).
    private static func singleMacroValue(code: Character, context: CommandContext, tempFiles: inout [URL]) throws -> String? {
        switch code {
        case "S":
            let urls = selectionURLs(entries: context.selectedFiles, fallback: context.activeFile, directory: context.activeDirectory)
            return urls.map(\.path).joined(separator: " ")
        case "R":
            let urls = selectionURLs(entries: context.inactiveSelectedFiles, fallback: context.inactiveFile, directory: context.inactiveDirectory)
            return urls.map(\.path).joined(separator: " ")
        case "L":
            return try writeListFile(context: context, tempFiles: &tempFiles)
        default:
            return nameMacroValue(code: code, context: context)
        }
    }

    /// The macros that are just a panel path or a part of a file name.
    private static func nameMacroValue(code: Character, context: CommandContext) -> String? {
        let activeName = context.activeFile?.name ?? ""
        let values: [Character: String] = [
            "%": "%",
            "P": CommandContext.directoryPathWithSlash(context.activeDirectory),
            "T": CommandContext.directoryPathWithSlash(context.inactiveDirectory),
            "N": activeName, "F": activeName, "C": activeName,
            "M": context.inactiveFile?.name ?? "",
            "O": (activeName as NSString).deletingPathExtension,
            "E": (activeName as NSString).pathExtension,
        ]
        return values[code]
    }

    /// `%L`: the selected paths, one per line, in a temporary file the caller removes after the run.
    private static func writeListFile(context: CommandContext, tempFiles: inout [URL]) throws -> String {
        let urls = selectionURLs(entries: context.selectedFiles, fallback: context.activeFile, directory: context.activeDirectory)
        let content = urls.map(\.path).joined(separator: "\n") + (urls.isEmpty ? "" : "\n")
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("cc-list-\(UUID().uuidString).txt")
        try content.write(to: tempURL, atomically: true, encoding: .utf8)
        tempFiles.append(tempURL)
        return tempURL.path
    }
}
