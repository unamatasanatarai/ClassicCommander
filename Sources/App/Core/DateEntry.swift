import Foundation

/// The text of a date field while it is typed: three parts (day, month, year in the order chosen in
/// Options → Formats) with the separator fixed between them. Typing goes into the part under the
/// caret, only digits; a full part moves the caret on to the next. Deleting never removes a
/// separator. A part the caret reaches by itself (entering the field, or filling the part before) is
/// "fresh": the first digit typed replaces what was there, as in a spreadsheet cell. A whole date
/// pasted replaces all three parts.
public struct DateEntry: Equatable {
    public let parts: [DatePart]
    public let separator: String
    /// The digits of each part.
    public private(set) var segments: [String]

    public init(parts: [DatePart], separator: String, segments: [String] = ["", "", ""]) {
        self.parts = DisplayFormats.isValid(parts) ? parts : DisplayFormats.standardParts
        self.separator = separator.isEmpty ? "." : separator
        self.segments = segments.count == 3 ? segments.map { String($0.filter(\.isASCIIDigit)) } : ["", "", ""]
    }

    /// `date` written in the parts, padded as each part says ("03.02.25", "3.2.2025").
    public init(date: Date, parts: [DatePart], separator: String, calendar: Calendar = .current) {
        self.init(parts: parts, separator: separator)
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        segments = self.parts.map { part in
            switch part {
            case .yyyy: return String(format: "%04d", c.year ?? 0)
            case .yy: return String(format: "%02d", (c.year ?? 0) % 100)
            case .mm: return String(format: "%02d", c.month ?? 0)
            case .m: return String(c.month ?? 0)
            case .dd: return String(format: "%02d", c.day ?? 0)
            case .d: return String(c.day ?? 0)
            }
        }
    }

    /// The text as the field shows it; three parts even if it was edited by hand.
    public init(text: String, parts: [DatePart], separator: String) {
        let sep = separator.isEmpty ? "." : separator
        let pieces = text.components(separatedBy: sep)
        self.init(parts: parts, separator: sep, segments: pieces.count == 3 ? pieces : ["", "", ""])
    }

    public var text: String { segments.joined(separator: separator) }

    /// Where each part starts in `text` (UTF-16 offsets, as in the field editor).
    public func start(of segment: Int) -> Int {
        segments.prefix(segment).reduce(0) { $0 + ($1 as NSString).length + (separator as NSString).length }
    }

    /// The part a caret at `location` is in, and how far into it. A caret on a separator belongs to
    /// the part before it.
    public func position(of location: Int) -> (segment: Int, offset: Int) {
        for i in 0..<3 {
            let s = start(of: i), length = (segments[i] as NSString).length
            if location <= s + length || i == 2 { return (i, max(0, min(location - s, length))) }
        }
        return (2, (segments[2] as NSString).length)
    }

    /// The most digits a part takes.
    public static func maxLength(_ part: DatePart) -> Int { part == .yyyy ? 4 : 2 }

    /// The part is complete: full, or a day or month whose first digit leaves no two-digit value
    /// ("5" can only be May, "4" only the 4th).
    static func isComplete(_ digits: String, _ part: DatePart) -> Bool {
        if digits.count >= maxLength(part) { return true }
        guard digits.count == 1, let first = Int(digits) else { return false }
        switch part.kind {
        case .month: return first >= 2
        case .day: return first >= 4
        case .year: return false
        }
    }

    /// An edit of the field: `range` of the text replaced by `typed`. Returns the caret after it and
    /// the part left fresh (the one the caret moved on to), if any. `fresh` is the part that was fresh
    /// before, honoured when the caret is at its start.
    public mutating func replace(_ range: NSRange, with typed: String, fresh: Int? = nil) -> (caret: Int, fresh: Int?) {
        // A whole date pasted or typed ("15.12.3002", "2026-03-05"): the three parts, as they come.
        let groups = typed.split(whereSeparator: { !$0.isASCIIDigit }).map(String.init)
        if groups.count == 3 {
            segments = zip(groups, parts).map { String($0.prefix(Self.maxLength($1))) }
            return ((text as NSString).length, nil)
        }
        var (segment, offset) = position(of: range.location)
        var freshPart = fresh
        if range.length > 0 {
            for i in 0..<3 {
                let s = start(of: i), digits = Array(segments[i])
                let from = max(0, range.location - s), to = min(digits.count, range.location + range.length - s)
                if from < to { segments[i] = String(digits[..<from] + digits[to...]) }
            }
            (segment, offset) = position(of: range.location)
            freshPart = nil
        }
        for ch in typed {
            if ch.isASCIIDigit {
                if freshPart == segment {
                    segments[segment] = ""
                    offset = 0
                }
                freshPart = nil
                var digits = Array(segments[segment])
                if digits.count >= Self.maxLength(parts[segment]) {
                    if offset < digits.count {
                        digits[offset] = ch                       // full: types over
                    } else if segment < 2 {
                        segment += 1                              // full and at its end: the next part, afresh
                        digits = [ch]
                        offset = 0
                    } else {
                        continue                                  // the year is full
                    }
                } else {
                    digits.insert(ch, at: offset)
                }
                segments[segment] = String(digits)
                offset += 1
                if segment < 2, offset == segments[segment].count, Self.isComplete(segments[segment], parts[segment]) {
                    segment += 1
                    offset = 0
                    freshPart = segment
                }
            } else if freshPart == segment, offset == 0, segment > 0 {
                continue                                          // "15." : the caret moved on by itself; this is that "."
            } else if !ch.isLetter, !segments[segment].isEmpty, segment < 2 {
                segment += 1                                      // a separator typed: the next part
                offset = 0
                freshPart = segment
            }
        }
        return (start(of: segment) + offset, freshPart)
    }

    /// The part `segment` raised or lowered by one (↑/↓), wrapping within its range; an empty part
    /// starts from `today`'s value.
    public mutating func step(_ segment: Int, by delta: Int, today: Date = Date(), calendar: Calendar = .current) {
        guard (0..<3).contains(segment) else { return }
        let part = parts[segment]
        let now = calendar.dateComponents([.year, .month, .day], from: today)
        let value: Int, low: Int, high: Int
        switch part.kind {
        case .year: (value, low, high) = (fullYear(Int(segments[segment]) ?? (now.year ?? 2000), today: today, calendar: calendar), 1, 9999)
        case .month: (value, low, high) = (Int(segments[segment]) ?? (now.month ?? 1), 1, 12)
        case .day: (value, low, high) = (Int(segments[segment]) ?? (now.day ?? 1), 1, 31)
        }
        var next = value + delta
        if next > high { next = low } else if next < low { next = high }
        switch part {
        case .yyyy: segments[segment] = String(format: "%04d", next)
        case .yy: segments[segment] = String(format: "%02d", next % 100)
        case .mm, .dd: segments[segment] = String(format: "%02d", next)
        case .m, .d: segments[segment] = String(next)
        }
    }

    /// The date typed, or nil while it is incomplete or no such day exists (31.02). A year of one or
    /// two digits is the nearest one with a century (`fullYear`).
    public func date(today: Date = Date(), calendar: Calendar = .current) -> Date? {
        var year: Int?, month: Int?, day: Int?
        for (part, digits) in zip(parts, segments) {
            guard let n = Int(digits) else { return nil }
            switch part.kind {
            case .year:
                guard digits.count != 3 else { return nil }        // "202": still being typed
                year = digits.count <= 2 ? fullYear(n, today: today, calendar: calendar) : n
            case .month: month = n
            case .day: day = n
            }
        }
        guard let y = year, let m = month, let d = day, (1...9999).contains(y),
              let date = calendar.date(from: DateComponents(year: y, month: m, day: d)) else { return nil }
        let back = calendar.dateComponents([.year, .month, .day], from: date)
        return back.year == y && back.month == m && back.day == d ? date : nil
    }

    /// A year below 100 read as the nearest one with a century: within the next 20 years, else the
    /// past (42 → 2042, 98 → 1998, in 2026). Other years are returned as they are.
    public func fullYear(_ year: Int, today: Date = Date(), calendar: Calendar = .current) -> Int {
        Self.fullYear(year, thisYear: calendar.component(.year, from: today))
    }

    public static func fullYear(_ year: Int, thisYear: Int) -> Int {
        guard (0..<100).contains(year) else { return year }
        var full = thisYear / 100 * 100 + year
        if full > thisYear + 20 { full -= 100 } else if full <= thisYear - 80 { full += 100 }
        return full
    }
}

extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}
