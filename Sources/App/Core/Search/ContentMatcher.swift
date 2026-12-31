import Foundation

/// "Find text" for Find Files. Files are read in chunks (never whole); each chunk is searched
/// together with the tail of the previous one, so matches across chunk borders are found.
///   - Text mode detects each file's encoding from its first chunk, as Lister's Auto does: UTF-16
///     (byte-order mark or NUL pattern), else UTF-8 when valid, else the Windows code page of the
///     user's language. Invalid bytes become U+FFFD instead of failing. Any other file with a NUL
///     byte near the start is binary and skipped. Office documents (docx, xlsx, pptx, odt, ods,
///     odp) are unpacked and their text searched when "Search inside Office documents" is ticked.
///   - Hex mode searches raw bytes ("4D 5A 90" or "4d5a90") in any file.
public struct ContentMatcher {
    public enum Outcome: Equatable {
        case contains, lacks
        /// Not searched (binary file in text mode).
        case skipped
    }

    private enum Mode {
        case text(NSRegularExpression, office: Bool)
        case bytes(Data)
    }

    private let mode: Mode
    let chunkSize: Int
    /// Bytes carried over from the previous chunk; bounds the longest match that can span a border.
    let overlap: Int

    static let officeExtensions: Set<String> = ["docx", "xlsx", "pptx", "docm", "xlsm", "odt", "ods", "odp"]

    public init(_ config: ContentSearchConfiguration, chunkSize: Int = 1 << 20) throws {
        guard !config.expression.isEmpty else {
            throw SearchValidationError(message: "Enter the text to find, or untick “Find text”.")
        }
        if config.hexadecimal {
            guard let bytes = Self.parseHex(config.expression) else {
                throw SearchValidationError(message: "Hex text must be pairs of hex digits, e.g. 4D 5A 90.")
            }
            mode = .bytes(bytes)
            overlap = bytes.count - 1
        } else {
            let built = try Self.buildTextMode(config)
            mode = built.mode
            overlap = built.overlap
        }
        var size = max(chunkSize, overlap + 16)
        size += size % 2
        self.chunkSize = size
    }

    private static func buildTextMode(_ config: ContentSearchConfiguration) throws -> (mode: Mode, overlap: Int) {
        let regex = try compileSearchRegex(buildSearchPattern(for: config), caseSensitive: config.caseSensitive)
        let carry = computeCarry(for: config)
        return (.text(regex, office: config.officeDocuments), carry)
    }

    private static func buildSearchPattern(for config: ContentSearchConfiguration) -> String {
        let pattern = config.useRegex ? config.expression : NSRegularExpression.escapedPattern(for: config.expression)
        return config.wholeWordsOnly ? "(?<![\\p{L}\\p{N}_])(?:\(pattern))(?![\\p{L}\\p{N}_])" : pattern
    }

    private static func computeCarry(for config: ContentSearchConfiguration) -> Int {
        // The longest the text can be in bytes: UTF-8, or UTF-16 (two bytes a unit); a code page needs fewer.
        let longest = max(config.expression.utf8.count, config.expression.utf16.count * 2)
        // Literal text needs only its own length; a regex gets a generous 64 KB window. Kept even for UTF-16.
        var carry = config.useRegex ? 64 * 1024 : max(longest * 2, 16)
        carry += carry % 2
        return carry
    }

    private static func compileSearchRegex(_ pattern: String, caseSensitive: Bool) throws -> NSRegularExpression {
        do {
            return try NSRegularExpression(pattern: pattern, options: caseSensitive ? [] : [.caseInsensitive])
        } catch {
            throw SearchValidationError(message: "“Find text” is not a valid regular expression (untick RegEx (2) to search for it literally).")
        }
    }

    /// Searches one file. Throws when it cannot be read.
    public func search(_ url: URL, isCancelled: () -> Bool = { false }) throws -> Outcome {
        if case let .text(regex, office) = mode, Self.officeExtensions.contains(url.pathExtension.lowercased()) {
            return try searchOffice(url, regex: regex, office: office)
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try searchStream(handle: handle, isCancelled: isCancelled)
    }

    private func searchStream(handle: FileHandle, isCancelled: () -> Bool) throws -> Outcome {
        var decode: ((Data) -> String)?
        var carry = Data()
        while !isCancelled() {
            let chunk = try handle.read(upToCount: chunkSize) ?? Data()
            if chunk.isEmpty { return .lacks }
            let window = carry + chunk
            switch matches(window, firstChunk: chunk, decode: &decode) {
            case true?: return .contains
            case nil: return .skipped
            case false?: carry = nextCarry(from: window)
            }
        }
        return .lacks
    }

    /// Whether `window` holds the match; nil for a binary file in text mode (not searched).
    /// The file's decoder is picked once, from its first chunk.
    private func matches(_ window: Data, firstChunk: Data, decode: inout ((Data) -> String)?) -> Bool? {
        switch mode {
        case .bytes(let needle):
            return window.range(of: needle) != nil
        case let .text(regex, _):
            if decode == nil { decode = Self.fileDecoder(for: firstChunk, cut: firstChunk.count >= chunkSize) }
            guard let decode = decode else { return nil }
            let text = decode(window)
            return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
        }
    }

    /// One file's decoder, from its first bytes: UTF-16 (byte-order mark or NUL pattern), else UTF-8
    /// when valid, else the Windows code page of the user's language. Other NUL bytes mean binary: nil.
    /// `cut` says the sample stops mid-file, so a character broken at its end is not "invalid UTF-8".
    static func fileDecoder(for sample: Data, cut: Bool) -> ((Data) -> String)? {
        if let utf16 = ListerContent.detectUTF16(sample) { return decoder(for: utf16) }
        if sample.prefix(8192).contains(0) { return nil }
        return ListerContent.detectEncoding(sample, cut: cut) == .utf8 ? utf8Decode : ansiDecode
    }

    private static let utf8Decode = decoder(for: .utf8)
    private static let ansiDecode = decoder(for: ListerEncoding.ansi.stringEncoding ?? .windowsCP1252)

    private func searchOffice(_ url: URL, regex: NSRegularExpression, office: Bool) throws -> Outcome {
        // Office files are zip archives: search their text when asked, otherwise they are binary.
        guard office else { return .skipped }
        let text = try Self.officeText(url)
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil ? .contains : .lacks
    }

    private func nextCarry(from window: Data) -> Data {
        let keep = min(overlap, window.count)
        var start = window.count - keep
        if start % 2 != 0 { start -= 1 }   // keep UTF-16 code units aligned
        return window.subdata(in: window.startIndex.advanced(by: max(0, start))..<window.endIndex)
    }

    /// The visible text of an Office/OpenDocument file: its XML parts unpacked with unzip, tags removed.
    static func officeText(_ url: URL) throws -> String {
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-p", url.path, "*.xml"]
        let pipe = Pipe()
        unzip.standardOutput = pipe
        unzip.standardError = FileHandle.nullDevice
        try unzip.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        unzip.waitUntilExit()
        let xml = String(decoding: data, as: UTF8.self)
        var text = xml.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        for (entity, char) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&apos;", "'"), ("&amp;", "&")] {
            text = text.replacingOccurrences(of: entity, with: char)
        }
        return text
    }

    static func parseHex(_ text: String) -> Data? {
        let digits = text.filter { !$0.isWhitespace }
        guard !digits.isEmpty, digits.count % 2 == 0 else { return nil }
        var data = Data()
        var index = digits.startIndex
        while index < digits.endIndex {
            let next = digits.index(index, offsetBy: 2)
            guard let byte = UInt8(digits[index..<next], radix: 16) else { return nil }
            data.append(byte)
            index = next
        }
        return data
    }

    /// Decoders that never fail: bad sequences turn into U+FFFD.
    static func decoder(for encoding: String.Encoding) -> (Data) -> String {
        switch encoding {
        case .utf8:
            return { String(decoding: $0, as: UTF8.self) }
        case .utf16LittleEndian, .utf16BigEndian:
            let little = encoding == .utf16LittleEndian
            return { decodeUTF16($0, little: little) }
        default:
            // Single-byte charsets: a 256-entry table, so undefined bytes cannot make decoding fail.
            let table: [Character] = (0...255).map { b in
                String(data: Data([UInt8(b)]), encoding: encoding).flatMap(\.first) ?? "\u{FFFD}"
            }
            return { data in String(data.map { table[Int($0)] }) }
        }
    }

    private static func decodeUTF16(_ data: Data, little: Bool) -> String {
        var units: [UInt16] = []
        units.reserveCapacity(data.count / 2)
        var i = data.startIndex
        while i + 1 < data.endIndex {
            let a = UInt16(data[i]), b = UInt16(data[i + 1])
            units.append(little ? (a | b << 8) : (a << 8 | b))
            i += 2
        }
        return String(decoding: units, as: UTF16.self)
    }
}
