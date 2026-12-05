import Foundation

/// An sRGB colour stored as "#RRGGBB", so themes are readable in defaults and diff-able.
public struct RGBColor: Equatable, Codable {
    public var red: UInt8
    public var green: UInt8
    public var blue: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// Accepts "#RRGGBB" or "RRGGBB".
    public init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(red: UInt8(v >> 16 & 0xFF), green: UInt8(v >> 8 & 0xFF), blue: UInt8(v & 0xFF))
    }

    public var hex: String { String(format: "#%02X%02X%02X", red, green, blue) }

    /// WCAG relative luminance, 0 (black) … 1 (white).
    public var luminance: Double {
        func channel(_ v: UInt8) -> Double {
            let c = Double(v) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(red) + 0.7152 * channel(green) + 0.0722 * channel(blue)
    }

    /// This colour, darkened (on light backgrounds) or lightened (on dark ones) just enough to reach
    /// `minimum` contrast against `background`, keeping its hue.
    public func readable(on background: RGBColor, minimum: Double = 3) -> RGBColor {
        let target: Double = background.luminance > 0.5 ? 0 : 255
        var step = 0.0
        var color = self
        while color.contrast(with: background) < minimum && step < 1 {
            step += 0.05
            func mix(_ v: UInt8) -> UInt8 { UInt8((Double(v) * (1 - step) + target * step).rounded()) }
            color = RGBColor(red: mix(red), green: mix(green), blue: mix(blue))
        }
        return color
    }

    /// WCAG contrast ratio between two colours, 1 … 21.
    public func contrast(with other: RGBColor) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    public init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        guard let c = RGBColor(hex: s) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "bad colour \(s)"))
        }
        self = c
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(hex)
    }
}

/// Every colour the panels use. Each one is editable on the Options → Color page.
public enum ThemeSlot: String, CaseIterable {
    case text, directoryText, background, background2
    case cursorBackground, cursorText
    case activePathBackground, activePathText, inactivePathBackground, inactivePathText
    case activeTabBackground, activeTabText
    case headerBackground, headerText
    case chrome, chromeText, lines
    case markText, markOnCursorText
    case accent
    case tabCloseHover

    private static let labels: [ThemeSlot: String] = [
        .text: "Text",
        .directoryText: "Folder text",
        .background: "Background",
        .background2: "Background 2 (alternate rows)",
        .cursorBackground: "Cursor",
        .cursorText: "Cursor text",
        .activePathBackground: "Active path bar",
        .activePathText: "Active path text",
        .inactivePathBackground: "Inactive path bar",
        .inactivePathText: "Inactive path text",
        .activeTabBackground: "Active tab",
        .activeTabText: "Active tab text",
        .headerBackground: "Column headers",
        .headerText: "Column header text",
        .chrome: "Window / status bars",
        .chromeText: "Status bar text",
        .lines: "Lines and borders",
        .markText: "Marked (selected) text",
        .markOnCursorText: "Marked text on cursor",
        .accent: "Accent (buttons, inputs)",
        .tabCloseHover: "Tab close (×) under the mouse",
    ]

    public var label: String { Self.labels[self] ?? rawValue }
}

public struct Theme: Equatable {
    public var text: RGBColor
    public var directoryText: RGBColor
    public var background: RGBColor
    public var background2: RGBColor
    public var cursorBackground: RGBColor
    public var cursorText: RGBColor
    public var activePathBackground: RGBColor
    public var activePathText: RGBColor
    public var inactivePathBackground: RGBColor
    public var inactivePathText: RGBColor
    public var activeTabBackground: RGBColor
    public var activeTabText: RGBColor
    public var headerBackground: RGBColor
    public var headerText: RGBColor
    public var chrome: RGBColor
    public var chromeText: RGBColor
    public var lines: RGBColor
    public var markText: RGBColor
    public var markOnCursorText: RGBColor
    public var accent: RGBColor
    /// The × that closes a tab, while the mouse is over it.
    public var tabCloseHover: RGBColor

    private static let slotKeyPaths: [ThemeSlot: WritableKeyPath<Theme, RGBColor>] = [
        .text: \.text,
        .directoryText: \.directoryText,
        .background: \.background,
        .background2: \.background2,
        .cursorBackground: \.cursorBackground,
        .cursorText: \.cursorText,
        .activePathBackground: \.activePathBackground,
        .activePathText: \.activePathText,
        .inactivePathBackground: \.inactivePathBackground,
        .inactivePathText: \.inactivePathText,
        .activeTabBackground: \.activeTabBackground,
        .activeTabText: \.activeTabText,
        .headerBackground: \.headerBackground,
        .headerText: \.headerText,
        .chrome: \.chrome,
        .chromeText: \.chromeText,
        .lines: \.lines,
        .markText: \.markText,
        .markOnCursorText: \.markOnCursorText,
        .accent: \.accent,
        .tabCloseHover: \.tabCloseHover,
    ]

    public subscript(slot: ThemeSlot) -> RGBColor {
        get { self[keyPath: Self.slotKeyPaths[slot]!] }
        set { self[keyPath: Self.slotKeyPaths[slot]!] = newValue }
    }

    /// Builds a theme from "#RRGGBB" strings; used for the built-in presets.
    static func make(_ colors: [ThemeSlot: String]) -> Theme {
        func c(_ slot: ThemeSlot) -> RGBColor { RGBColor(hex: colors[slot]!)! }
        return Theme(text: c(.text), directoryText: c(.directoryText), background: c(.background),
                     background2: c(.background2), cursorBackground: c(.cursorBackground),
                     cursorText: c(.cursorText), activePathBackground: c(.activePathBackground),
                     activePathText: c(.activePathText), inactivePathBackground: c(.inactivePathBackground),
                     inactivePathText: c(.inactivePathText),
                     activeTabBackground: c(.activeTabBackground), activeTabText: c(.activeTabText),
                     headerBackground: c(.headerBackground),
                     headerText: c(.headerText), chrome: c(.chrome), chromeText: c(.chromeText),
                     lines: c(.lines), markText: c(.markText),
                     markOnCursorText: colors[.markOnCursorText].flatMap(RGBColor.init(hex:)) ?? c(.markText).readable(on: c(.cursorBackground)),
                     accent: colors[.accent].flatMap(RGBColor.init(hex:)) ?? RGBColor(hex: "#0A63E0")!,
                     tabCloseHover: colors[.tabCloseHover].flatMap(RGBColor.init(hex:)) ?? RGBColor(hex: "#E0301E")!)
    }

    /// The bright surface every dialog uses (AppWindows.Palette.surface); the presets frame the
    /// panels with it too, so the main window and the dialogs look alike.
    public static let dialogSurface = "#F4F4F4"

    /// Window colours the presets used before `dialogSurface`; saved themes still on one are moved to it.
    public static let formerChromes = ["#D4D0C8", "#E4E4EA"]

    /// Classic Blue's line colour from when it only framed drop targets; saved themes on it move to the
    /// grey the borders were drawn in, so the panels don't get cyan frames now that borders use it.
    public static let formerLines = "#55FFFF"

    /// Total Commander's default look: white panels, grey chrome, light cursor bar with navy text.
    public static let totalCommander = make([
        .text: "#000000", .directoryText: "#000000",
        .background: "#FFFFFF", .background2: "#FFFFFF",
        .cursorBackground: "#D6D7DC", .cursorText: "#071C95",
        .activePathBackground: "#C8C8C8", .activePathText: "#000000",
        .inactivePathBackground: "#FFFFFF", .inactivePathText: "#A8A8A8",
        .activeTabBackground: "#FFFFFF", .activeTabText: "#000000",
        .headerBackground: "#EEF0F3", .headerText: "#000000",
        .chrome: Theme.dialogSurface, .chromeText: "#000000", .lines: "#AAABBC",
        .markText: "#FF0000", .markOnCursorText: "#FF0000",
    ])

    /// Blue panels with white text and a white cursor bar, a cyan path bar
    /// (a copy is kept in docs/themes/classic-blue.json, importable in Options).
    public static let classicBlue = make([
        .text: "#FFFFFF", .directoryText: "#FFFFFF",
        .background: "#0000A8", .background2: "#0000A8",
        .cursorBackground: "#FFFFFF", .cursorText: "#000000",
        .activePathBackground: "#00A8A8", .activePathText: "#000000",
        .inactivePathBackground: "#0000A8", .inactivePathText: "#FFFFFF",
        .activeTabBackground: "#FFFFFF", .activeTabText: "#000000",
        // Total Commander keeps the Windows header control: light grey, black text, whatever the panel colours.
        .headerBackground: "#F4F4F4", .headerText: "#000000",
        .chrome: Theme.dialogSurface, .chromeText: "#000000", .lines: "#9E9E9E",
        .markText: "#FFFF55",
    ])

    /// The default theme: Classic Blue with a cyan cursor bar, the active path bar in the panels' blue
    /// with white text, and light grey lines (a copy is kept in docs/themes/classic-blue-cyan.json).
    public static let classicBlueCyan: Theme = {
        var t = classicBlue
        t.cursorBackground = RGBColor(hex: "#00A8A8")!
        t.activePathBackground = RGBColor(hex: "#0000A8")!
        t.activePathText = RGBColor(hex: "#FFFFFF")!
        t.lines = RGBColor(hex: "#E5E5E5")!
        t.markOnCursorText = RGBColor(hex: "#FFFF55")!
        return t
    }()

    /// The dark dialog surface (`AppWindows.Palette.surface` in dark appearance). A window colour this
    /// dark switches every window and dialog to dark controls (`AppWindows.appearance(for:)`).
    public static let darkSurface = "#242426"

    /// Dark grey panels with light text, the accent-blue cursor bar, light blue folders and amber marks;
    /// the window, path bars and headers in the dark dialogs' greys.
    public static let darkMode = make([
        .text: "#E6E6E6", .directoryText: "#8CC4FF",
        .background: "#1C1C1E", .background2: "#222224",
        .cursorBackground: "#0A63E0", .cursorText: "#FFFFFF",
        .activePathBackground: "#3A3A3E", .activePathText: "#FFFFFF",
        .inactivePathBackground: Theme.darkSurface, .inactivePathText: "#9A9A9E",
        .activeTabBackground: "#1C1C1E", .activeTabText: "#FFFFFF",
        .headerBackground: "#2C2C2E", .headerText: "#C8C8CC",
        .chrome: Theme.darkSurface, .chromeText: "#E0E0E0", .lines: "#3C3C40",
        .markText: "#FFC94D", .markOnCursorText: "#FFF0B0",
        .accent: "#0A63E0", .tabCloseHover: "#E0301E",
    ])

    public static let standard: Theme = .classicBlueCyan
}

/// Stored as {"text": "#FFFFFF", ...}. Colours missing from saved data (e.g. slots added in a
/// later version) take the default theme's value, so an upgrade never throws away a custom theme.
extension Theme: Codable {
    struct SlotKey: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: SlotKey.self)
        var theme = Theme.standard
        for slot in ThemeSlot.allCases {
            if let color = try container.decodeIfPresent(RGBColor.self, forKey: SlotKey(stringValue: slot.rawValue)) {
                theme[slot] = color
            }
        }
        self = theme
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: SlotKey.self)
        for slot in ThemeSlot.allCases {
            try container.encode(self[slot], forKey: SlotKey(stringValue: slot.rawValue))
        }
    }
}

extension Theme {
    public static let presets: [(name: String, theme: Theme)] = [
        ("Classic Blue (cyan cursor)", .classicBlueCyan),
        ("Classic Blue", .classicBlue),
        ("Total Commander", .totalCommander),
        ("Dark Mode", .darkMode),
    ]
}

/// A colour scheme the user saved under a name of their own (the built-in presets are not among them).
public struct SavedScheme: Codable, Equatable {
    public var name: String
    public var theme: Theme

    public init(name: String, theme: Theme) {
        self.name = name
        self.theme = theme
    }
}

/// The rules for the saved schemes: names are unique (case aside) and never a built-in preset's,
/// and the built-in presets can be neither renamed nor deleted. Each change returns the new list or
/// throws a message for the user.
public enum SchemeLibrary {
    /// A scheme file: { "format": "ClassicCommander colour scheme", "version": 1, "name": …, "theme": {…} }
    public static let format = "ClassicCommander colour scheme"
    public static let version = 1

    private struct File: Codable {
        var format: String
        var version: Int
        var name: String?
        var theme: Theme?
    }

    public static func isBuiltIn(_ name: String) -> Bool {
        Theme.presets.contains { $0.name.caseInsensitiveCompare(name.trimmed) == .orderedSame }
    }

    /// Every scheme the menu offers: the built-in presets first, then the saved ones.
    public static func all(_ saved: [SavedScheme]) -> [SavedScheme] {
        Theme.presets.map { SavedScheme(name: $0.name, theme: $0.theme) } + saved
    }

    /// The scheme `theme` is, by colours: a built-in preset first, else a saved one.
    public static func name(of theme: Theme, in saved: [SavedScheme]) -> String? {
        all(saved).first { $0.theme == theme }?.name
    }

    /// A usable new name: not empty, not a built-in's, not another saved scheme's (`except` is the
    /// scheme being renamed, which may keep its own name in other letter case).
    public static func check(_ name: String, in saved: [SavedScheme], except: String? = nil) throws -> String {
        let name = name.trimmed
        guard !name.isEmpty else { throw SearchValidationError(message: "A scheme needs a name.") }
        guard !isBuiltIn(name) else {
            throw SearchValidationError(message: "“\(name)” is a built-in scheme. Choose another name.")
        }
        let clash = saved.contains {
            $0.name.caseInsensitiveCompare(name) == .orderedSame
                && $0.name.caseInsensitiveCompare(except ?? "") != .orderedSame
        }
        guard !clash else { throw SearchValidationError(message: "A scheme named “\(name)” already exists.") }
        return name
    }

    /// `theme` saved as a new scheme named `name`, at the end of the list.
    public static func saving(_ theme: Theme, as name: String, in saved: [SavedScheme]) throws -> [SavedScheme] {
        saved + [SavedScheme(name: try check(name, in: saved), theme: theme)]
    }

    /// The saved scheme `old` renamed `new`, in its place. Built-in schemes cannot be renamed.
    public static func renaming(_ old: String, to new: String, in saved: [SavedScheme]) throws -> [SavedScheme] {
        guard let index = saved.firstIndex(where: { $0.name == old }) else {
            throw SearchValidationError(message: isBuiltIn(old) ? "Built-in schemes cannot be renamed." : "There is no saved scheme “\(old)”.")
        }
        var list = saved
        list[index].name = try check(new, in: saved, except: old)
        return list
    }

    /// The list without the saved scheme `name`. Built-in schemes are never deleted.
    public static func deleting(_ name: String, in saved: [SavedScheme]) throws -> [SavedScheme] {
        guard !isBuiltIn(name) else { throw SearchValidationError(message: "Built-in schemes cannot be deleted.") }
        guard saved.contains(where: { $0.name == name }) else {
            throw SearchValidationError(message: "There is no saved scheme “\(name)”.")
        }
        return saved.filter { $0.name != name }
    }

    /// A scheme file for `scheme`.
    public static func export(_ scheme: SavedScheme) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(File(format: format, version: version, name: scheme.name, theme: scheme.theme))
    }

    /// Reads a scheme file, or the scheme of a settings file (`SettingsFile`). Its name is the one in
    /// the file, else `fallbackName` (the file's name); a name already taken gets " 2", " 3", …
    public static func importing(_ data: Data, fallbackName: String, into saved: [SavedScheme]) throws -> [SavedScheme] {
        guard let file = try? JSONDecoder().decode(File.self, from: data),
              file.format == format || file.format == SettingsFile.format, let theme = file.theme else {
            throw SearchValidationError(message: "This is not a ClassicCommander colour scheme (or it is damaged).")
        }
        let base = (file.name?.trimmed).flatMap { $0.isEmpty ? nil : $0 } ?? fallbackName.trimmed
        return saved + [SavedScheme(name: unique(base.isEmpty ? "Imported" : base, in: saved), theme: theme)]
    }

    /// `name`, or `name 2`, `name 3`, … : the first one free.
    static func unique(_ name: String, in saved: [SavedScheme]) -> String {
        var candidate = name, n = 1
        while (try? check(candidate, in: saved)) == nil {
            n += 1
            candidate = "\(name) \(n)"
        }
        return candidate
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
