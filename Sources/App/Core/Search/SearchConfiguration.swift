import Foundation

// Find Files (⌥7): the dialog's settings, independent of the UI. Every filter keeps its values
// while switched off (`enabled == false`), so toggling a checkbox or switching tabs loses nothing.

public struct FileSearchConfiguration: Codable, Equatable {
    public var general = GeneralSearchConfiguration()
    public var advanced = AdvancedSearchConfiguration()
    public init() {}
}

public enum SubdirectoryDepth: Codable, Equatable {
    /// Recursive, no limit.
    case all
    /// Only the items directly inside each starting folder.
    case currentOnly
    /// The starting folder plus this many levels of subfolders.
    case limited(Int)
}

public struct GeneralSearchConfiguration: Codable, Equatable {
    /// Wildcard masks ("*.txt;*.doc | temp*") or, with `useRegex`, a regular expression.
    public var filenamePattern = "*"
    /// Starting folders as typed, separated by ";" in the field.
    public var searchPaths: [String] = []
    public var useRegex = false
    public var depth: SubdirectoryDepth = .all
    public var selectedItemsOnly = false
    public var content = ContentSearchConfiguration()
    public init() {}
}

public struct ContentSearchConfiguration: Codable, Equatable {
    public var enabled = false
    public var expression = ""
    public var caseSensitive = false
    public var wholeWordsOnly = false
    public var useRegex = false
    /// The expression is hex bytes ("4D 5A 90"); binary files are searched only in this mode.
    public var hexadecimal = false
    /// Find files that do NOT contain the expression.
    public var invertMatch = false
    /// Also search the text inside Office documents (docx, xlsx, pptx, odt, ods, odp).
    /// Plain files need no setting: each one's encoding is detected (see `ContentMatcher`).
    public var officeDocuments = false
    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func opt<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        enabled = opt(.enabled, false)
        expression = opt(.expression, "")
        caseSensitive = opt(.caseSensitive, false)
        wholeWordsOnly = opt(.wholeWordsOnly, false)
        useRegex = opt(.useRegex, false)
        hexadecimal = opt(.hexadecimal, false)
        invertMatch = opt(.invertMatch, false)
        officeDocuments = opt(.officeDocuments, false)
    }
}

public enum AgeUnit: String, Codable, CaseIterable {
    case days, weeks, months, years
    public var label: String { "\(rawValue.dropLast())(s)" }
    var component: Calendar.Component {
        switch self {
        case .days: return .day
        case .weeks: return .weekOfYear
        case .months: return .month
        case .years: return .year
        }
    }
}

public struct AgeFilter: Codable, Equatable {
    public var enabled = false
    public var value = 1
    public var unit: AgeUnit = .days
    public init(enabled: Bool = false, value: Int = 1, unit: AgeUnit = .days) {
        self.enabled = enabled
        self.value = value
        self.unit = unit
    }
}

public enum ComparisonOperator: String, Codable, CaseIterable {
    case equal = "=", notEqual = "<>", less = "<", greater = ">", lessOrEqual = "<=", greaterOrEqual = ">="

    private static let comparators: [ComparisonOperator: (Int64, Int64) -> Bool] = [
        .equal: (==),
        .notEqual: (!=),
        .less: (<),
        .greater: (>),
        .lessOrEqual: (<=),
        .greaterOrEqual: (>=),
    ]

    func compare(_ a: Int64, _ b: Int64) -> Bool {
        Self.comparators[self]?(a, b) ?? false
    }
}

public enum SizeUnit: String, Codable, CaseIterable {
    case bytes, kilobytes, megabytes, gigabytes
    public var label: String {
        switch self {
        case .bytes: return "bytes"
        case .kilobytes: return "kbytes"
        case .megabytes: return "Mbytes"
        case .gigabytes: return "Gbytes"
        }
    }
    public var multiplier: Double {
        switch self {
        case .bytes: return 1
        case .kilobytes: return 1024
        case .megabytes: return 1024 * 1024
        case .gigabytes: return 1024 * 1024 * 1024
        }
    }
}

public struct SizeFilter: Codable, Equatable {
    public var enabled = false
    public var comparison: ComparisonOperator = .greater
    /// As typed; may have decimals ("1.5" MB).
    public var value: Double = 1
    public var unit: SizeUnit = .kilobytes
    public init(enabled: Bool = false, comparison: ComparisonOperator = .greater, value: Double = 1, unit: SizeUnit = .kilobytes) {
        self.enabled = enabled
        self.comparison = comparison
        self.value = value
        self.unit = unit
    }
    /// The threshold in bytes; all comparisons are made in bytes.
    public var bytes: Int64 { Int64((value * unit.multiplier).rounded()) }
}

/// File attributes as Total Commander names them, mapped onto what macOS has.
public enum FileAttribute: String, Codable, CaseIterable {
    case archive, hidden, system, readOnly, directory, compressed, encrypted

    private static let labels: [FileAttribute: String] = [
        .archive: "Archive",
        .hidden: "Hidden",
        .system: "System",
        .readOnly: "Read only",
        .directory: "Directory",
        .compressed: "Compressed",
        .encrypted: "Encrypted",
    ]

    private static let meanings: [FileAttribute: String] = [
        .archive: "The \"archived\" file flag (SF_ARCHIVED).",
        .hidden: "Name starts with a dot, or the hidden flag is set (chflags hidden).",
        .system: "Owned by root, or protected by the system (restricted/immutable flags).",
        .readOnly: "The owner may not write it, or it is locked (chflags uchg).",
        .directory: "A folder.",
        .compressed: "Stored compressed by the file system (UF_COMPRESSED).",
        .encrypted: "Not available on macOS: encryption is per volume (FileVault), not per file.",
    ]

    public var label: String { Self.labels[self] ?? "" }

    /// What the attribute means on macOS (shown as a tooltip).
    public var macMeaning: String { Self.meanings[self] ?? "" }

    /// Encrypted has no per-file meaning on macOS and cannot be used.
    public var isAvailable: Bool { self != .encrypted }
}

/// Three-state attribute choice: ignore it, require it, or exclude it.
public enum TriState: String, Codable, Equatable {
    case ignored, required, excluded
}

public struct DuplicateSearchConfiguration: Codable, Equatable {
    public var enabled = false
    public var sameName = true
    public var sameSize = true
    public var sameContents = false
    public init(enabled: Bool = false, sameName: Bool = true, sameSize: Bool = true, sameContents: Bool = false) {
        self.enabled = enabled
        self.sameName = sameName
        self.sameSize = sameSize
        self.sameContents = sameContents
    }
}

public struct AdvancedSearchConfiguration: Codable, Equatable {
    public var dateBetweenEnabled = false
    public var dateFrom: Date?
    public var dateTo: Date?
    public var notOlderThan = AgeFilter()
    public var olderThan = AgeFilter()
    public var fileSize = SizeFilter()
    public var attributesEnabled = false
    public var attributes: [FileAttribute: TriState] = [:]
    public var duplicates = DuplicateSearchConfiguration()
    public init() {}

    public func state(of attribute: FileAttribute) -> TriState {
        attributes[attribute] ?? .ignored
    }
}

public struct SearchValidationError: Error, Equatable, CustomStringConvertible {
    public let message: String
    public var description: String { message }
}

extension FileSearchConfiguration {
    /// Splits the "Search in" text into folders: ";"-separated, "~" expanded, empty parts dropped.
    public static func parsePaths(_ text: String) -> [String] {
        text.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
