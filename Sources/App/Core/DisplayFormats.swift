import Foundation

/// One part of a date as it is written: the year in four or two digits, the month and the day with
/// or without a leading zero.
public enum DatePart: String, Codable, CaseIterable {
    case yyyy, yy, mm, m, dd, d

    public enum Kind { case year, month, day }

    public var kind: Kind {
        switch self {
        case .yyyy, .yy: return .year
        case .mm, .m: return .month
        case .dd, .d: return .day
        }
    }

    /// "YYYY (2025)", "MM (02)", "M (2)", …: the name and how 3 February 2025 reads with it.
    public var label: String {
        switch self {
        case .yyyy: return "YYYY (2025)"
        case .yy: return "YY (25)"
        case .mm: return "MM (02)"
        case .m: return "M (2)"
        case .dd: return "DD (03)"
        case .d: return "D (3)"
        }
    }

    /// The DateFormatter field.
    var pattern: String {
        switch self {
        case .yyyy: return "yyyy"
        case .yy: return "yy"
        case .mm: return "MM"
        case .m: return "M"
        case .dd: return "dd"
        case .d: return "d"
        }
    }
}

/// The panels' Date and Size columns (Total Commander's Options → Columns / Data formats): which
/// date part goes in each of the three places, the clock, and the separators. A nil separator is
/// the default one: the date "." and time ":" of Total Commander, the thousands and decimal
/// separators of macOS.
public struct DisplayFormats: Equatable, Codable {
    /// The three places of the date, left to right: a year, a month and a day, each once.
    public private(set) var dateParts: [DatePart] = Self.standardParts
    /// "07:48 PM" instead of "19:48".
    public var twelveHourClock = false
    public var dateSeparator: String?
    public var timeSeparator: String?
    /// "" = no grouping ("15965").
    public var thousandsSeparator: String?
    public var decimalSeparator: String?

    public static let standardParts: [DatePart] = [.dd, .mm, .yyyy]

    public init(dateParts: [DatePart] = Self.standardParts, twelveHourClock: Bool = false,
                dateSeparator: String? = nil, timeSeparator: String? = nil,
                thousandsSeparator: String? = nil, decimalSeparator: String? = nil) {
        self.dateParts = Self.isValid(dateParts) ? dateParts : Self.standardParts
        self.twelveHourClock = twelveHourClock
        self.dateSeparator = dateSeparator
        self.timeSeparator = timeSeparator
        self.thousandsSeparator = thousandsSeparator
        self.decimalSeparator = decimalSeparator
    }

    /// Three parts, one year, one month and one day.
    public static func isValid(_ parts: [DatePart]) -> Bool {
        parts.count == 3 && Set(parts.map(\.kind)).count == 3
    }

    /// Puts `part` in place `index`. The place that held a part of the same kind takes the part that
    /// was here, so the date always keeps one year, one month and one day ("DD MM YY", YYYY first →
    /// "YYYY MM DD").
    public mutating func setPart(_ part: DatePart, at index: Int) {
        guard dateParts.indices.contains(index) else { return }
        var parts = dateParts
        if let other = parts.firstIndex(where: { $0.kind == part.kind }), other != index {
            parts[other] = parts[index]
        }
        parts[index] = part
        dateParts = parts
    }

    private enum CodingKeys: String, CodingKey {
        case dateParts, twelveHourClock, dateSeparator, timeSeparator, thousandsSeparator, decimalSeparator
        // Before the three places: a century switch and three fixed orders.
        case showCentury, dateOrder
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dateParts = Self.decodedParts(c)
        twelveHourClock = (try? c.decodeIfPresent(Bool.self, forKey: .twelveHourClock)) ?? false
        dateSeparator = Self.separator(try? c.decodeIfPresent(String.self, forKey: .dateSeparator), Self.dateSeparators)
        timeSeparator = Self.separator(try? c.decodeIfPresent(String.self, forKey: .timeSeparator), Self.timeSeparators)
        thousandsSeparator = Self.separator(try? c.decodeIfPresent(String.self, forKey: .thousandsSeparator), Self.thousandsSeparators)
        decimalSeparator = Self.separator(try? c.decodeIfPresent(String.self, forKey: .decimalSeparator), Self.decimalSeparators)
    }

    /// The saved places; settings from before the three places read as their century switch and order.
    private static func decodedParts(_ c: KeyedDecodingContainer<CodingKeys>) -> [DatePart] {
        if let parts = try? c.decodeIfPresent([DatePart].self, forKey: .dateParts), isValid(parts) { return parts }
        if !c.contains(.showCentury) && !c.contains(.dateOrder) {
            return standardParts   // missing or broken, and no settings from before the three places
        }
        return oldParts(c)
    }

    /// The places of settings from before them: a century switch and three fixed orders.
    private static func oldParts(_ c: KeyedDecodingContainer<CodingKeys>) -> [DatePart] {
        let year: DatePart = ((try? c.decodeIfPresent(Bool.self, forKey: .showCentury)) ?? nil) == true ? .yyyy : .yy
        switch (try? c.decodeIfPresent(String.self, forKey: .dateOrder)) ?? nil {
        case "monthDayYear"?: return [.mm, .dd, year]
        case "yearMonthDay"?: return [year, .mm, .dd]
        default: return [.dd, .mm, year]
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(dateParts, forKey: .dateParts)
        try c.encode(twelveHourClock, forKey: .twelveHourClock)
        try c.encodeIfPresent(dateSeparator, forKey: .dateSeparator)
        try c.encodeIfPresent(timeSeparator, forKey: .timeSeparator)
        try c.encodeIfPresent(thousandsSeparator, forKey: .thousandsSeparator)
        try c.encodeIfPresent(decimalSeparator, forKey: .decimalSeparator)
    }

    /// A saved separator that is one of the choices; anything else (a hand-edited file) is the default.
    private static func separator(_ value: String??, _ allowed: [String]) -> String? {
        guard let value = value ?? nil, allowed.contains(value) else { return nil }
        return value
    }

    public static let standard = DisplayFormats()

    /// The separators offered in Options.
    public static let dateSeparators = [".", "-", "/", " "]
    public static let timeSeparators = [":", "."]
    public static let thousandsSeparators = [".", ",", " ", "'", ""]
    public static let decimalSeparators = [",", "."]

    /// The separators used when none is chosen.
    public static let defaultDateSeparator = "."
    public static let defaultTimeSeparator = ":"
    /// The decimal separator when none is chosen: a period ("88.4 k", "1.5 KB"), whatever the locale says,
    /// unless the thousands separator is a period itself ("1.234.567"): then a comma, so a number reads one way.
    public static func defaultDecimalSeparator(thousands: String?) -> String {
        thousands == "." ? "," : "."
    }

    /// How a separator reads in a menu: "." → "." , " " → "Space", "" → "None".
    public static func separatorLabel(_ s: String) -> String {
        switch s {
        case "": return "None"
        case _ where s.allSatisfy(\.isWhitespace): return "Space"
        default: return s
        }
    }

    /// The DateFormatter pattern for the Date column, with or without the time.
    public func datePattern(includeTime: Bool) -> String {
        // Every separator offered is punctuation or a space, a literal in a date pattern as it is.
        let d = dateSeparator ?? Self.defaultDateSeparator
        let date = dateParts.map(\.pattern).joined(separator: d)
        guard includeTime else { return date }
        let t = timeSeparator ?? Self.defaultTimeSeparator
        return date + (twelveHourClock ? " hh\(t)mm a" : " HH\(t)mm")
    }
}
