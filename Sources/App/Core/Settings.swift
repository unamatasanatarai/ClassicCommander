import Foundation

/// How sizes are written in the Copy / Move dialogs and the queue.
public enum SizeFormat: String, Codable, CaseIterable {
    /// "2.042.908 bytes"
    case bytes
    /// "1,9 MB" (1 KB = 1024 bytes)
    case readable

    public var label: String { self == .bytes ? "Bytes (2.042.908 bytes)" : "Readable (1,9 MB)" }
}

/// Where the app shows up: the Dock, the menu bar, or both (never neither: the app would be unreachable).
public enum AppPresence: CaseIterable {
    case both, dock, menuBar

    public var label: String {
        switch self {
        case .both: return "Dock and menu bar"
        case .dock: return "Dock only"
        case .menuBar: return "Menu bar only"
        }
    }
}

/// Options from the Display page.
public struct DisplayOptions: Equatable, Codable {
    /// Show folders as "[name]", Total Commander's "Show square brackets around directory names".
    public var showFolderBrackets: Bool
    /// The "5 Copy  6 Move  7 NewFolder  8 Delete" button bar under the panels.
    public var showFunctionKeyBar: Bool
    /// The floppy icon in the menu bar.
    public var showStatusBarIcon: Bool
    /// The app's icon in the Dock (off: it runs from the menu bar only).
    public var showDockIcon: Bool = true
    /// View → Hidden files: list dotfiles (".git", ".zshrc").
    public var showHiddenFiles: Bool = false
    /// Sizes in the Copy / Move dialogs, "target file exists" and the queue.
    public var sizeFormat: SizeFormat = .readable
    /// The tab bar above each panel: with two or more tabs, or always.
    public var tabBar: TabBarMode = .whenSeveral
    /// Date and number formats of the panels (Options → Formats).
    public var formats: DisplayFormats = .standard
    /// The language of menus and dialogs.
    public var language: AppLanguage = .english

    public init(showFolderBrackets: Bool = true, showFunctionKeyBar: Bool = true, showStatusBarIcon: Bool = true,
                showHiddenFiles: Bool = false, sizeFormat: SizeFormat = .readable) {
        self.sizeFormat = sizeFormat
        self.showHiddenFiles = showHiddenFiles
        self.showFolderBrackets = showFolderBrackets
        self.showFunctionKeyBar = showFunctionKeyBar
        self.showStatusBarIcon = showStatusBarIcon
    }

    /// The Dock / menu bar choice as one setting. At least one of the two always stays on.
    public var presence: AppPresence {
        get { showDockIcon ? (showStatusBarIcon ? .both : .dock) : .menuBar }
        set {
            showDockIcon = newValue != .menuBar
            showStatusBarIcon = newValue != .dock
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        showFolderBrackets = try Self.decodeBool(c, .showFolderBrackets, default: true)
        showFunctionKeyBar = try Self.decodeBool(c, .showFunctionKeyBar, default: true)
        showStatusBarIcon = try Self.decodeBool(c, .showStatusBarIcon, default: true)
        showHiddenFiles = try Self.decodeBool(c, .showHiddenFiles, default: false)
        showDockIcon = try Self.decodeBool(c, .showDockIcon, default: true)
        if !showDockIcon && !showStatusBarIcon { showDockIcon = true }
        sizeFormat = (try? c.decodeIfPresent(SizeFormat.self, forKey: .sizeFormat)) ?? .readable
        tabBar = (try? c.decodeIfPresent(TabBarMode.self, forKey: .tabBar)) ?? .whenSeveral
        formats = (try? c.decodeIfPresent(DisplayFormats.self, forKey: .formats)) ?? .standard
        language = (try? c.decodeIfPresent(AppLanguage.self, forKey: .language)) ?? .english
    }

    private static func decodeBool<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K, default fallback: Bool) throws -> Bool {
        try c.decodeIfPresent(Bool.self, forKey: key) ?? fallback
    }

    public static let standard = DisplayOptions()
}

/// The panel that Finder's "Open With → ClassicCommander" shows things in.
public enum FinderPanel: String, Codable, CaseIterable {
    case left, right

    public var label: String { self == .left ? "Left panel" : "Right panel" }
}

/// Options from the Operation page: what Space does besides toggling the selection.
public struct OperationOptions: Equatable, Codable {
    /// Space on a folder works out the total size of its contents and shows it in the Size column
    /// (until then a folder shows "<DIR>").
    public var spaceCalculatesFolderSize: Bool
    /// After Space toggles the selection, the cursor moves to the next row.
    public var spaceMovesCursorDown: Bool
    /// FTP/SFTP: files transferring at the same time, in total…
    public var maxTransfers: Int
    /// …of which uploads and downloads (0 = no separate limit: the total applies).
    public var maxUploads: Int
    public var maxDownloads: Int
    /// Local-to-local disk transfers at the same time (default: 1, strictly sequential).
    public var maxLocals: Int = 1
    /// "Open terminal here": the terminal app, and its arguments with {dir} (empty: open the folder with it).
    public var terminalApp: String
    public var terminalArguments: String
    /// The text editor for 4 (Edit) and ⇧4 (Edit new file): path of an app; empty until chosen in Options.
    public var editorApp: String = ""
    /// Select group, same extension and Compare directories: also hide every entry they didn't mark.
    public var selectionHidesOthers: Bool
    /// Holding the right mouse button this long (seconds) opens the context menu.
    public var contextMenuHold: Double
    /// The hold bar stays hidden this many milliseconds (0: it shows at once), so a normal
    /// right-click never flashes it.
    public var contextMenuBarDelay: Int = 100

    /// Finder's "Open With → ClassicCommander" opens here.
    public var finderOpensIn: FinderPanel = .left
    /// + / − (select / unselect by mask) also mark folders, not only files.
    public var maskSelectsFolders = true
    /// ⇧6 Rename preselects the extension too (otherwise only the name before it).
    public var renameSelectsExtension = false
    /// Panels re-read their folder when files in it change (folders on this Mac).
    public var autoRefresh: AutoRefresh = .structure
    /// Which questions are asked before deleting, overwriting and drag and drop.
    public var confirmations: ConfirmationOptions = .standard

    public static let contextMenuHoldRange: ClosedRange<Double> = 0.2...10

    public init(spaceCalculatesFolderSize: Bool = true, spaceMovesCursorDown: Bool = true,
                maxTransfers: Int = 3, maxUploads: Int = 0, maxDownloads: Int = 0, maxLocals: Int = 1,
                terminalApp: String = TerminalLauncher.defaultApp, terminalArguments: String = "",
                selectionHidesOthers: Bool = false, contextMenuHold: Double = 1) {
        self.selectionHidesOthers = selectionHidesOthers
        self.contextMenuHold = contextMenuHold
        self.terminalApp = terminalApp
        self.terminalArguments = terminalArguments
        self.spaceCalculatesFolderSize = spaceCalculatesFolderSize
        self.spaceMovesCursorDown = spaceMovesCursorDown
        self.maxTransfers = maxTransfers
        self.maxUploads = maxUploads
        self.maxDownloads = maxDownloads
        self.maxLocals = maxLocals
    }

    public var transferLimits: TransferLimits {
        TransferLimits(total: maxTransfers, uploads: maxUploads, downloads: maxDownloads, locals: maxLocals)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func opt<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        spaceCalculatesFolderSize = opt(.spaceCalculatesFolderSize, true)
        spaceMovesCursorDown = opt(.spaceMovesCursorDown, true)
        maxTransfers = min(32, max(1, opt(.maxTransfers, 3)))
        maxUploads = min(32, max(0, opt(.maxUploads, 0)))
        maxDownloads = min(32, max(0, opt(.maxDownloads, 0)))
        maxLocals = min(32, max(1, opt(.maxLocals, 1)))
        terminalApp = opt(.terminalApp, TerminalLauncher.defaultApp)
        terminalArguments = opt(.terminalArguments, "")
        editorApp = opt(.editorApp, "")
        selectionHidesOthers = opt(.selectionHidesOthers, false)
        let hold = opt(.contextMenuHold, 1.0)
        contextMenuHold = min(Self.contextMenuHoldRange.upperBound, max(Self.contextMenuHoldRange.lowerBound, hold))
        contextMenuBarDelay = max(0, opt(.contextMenuBarDelay, 100))
        finderOpensIn = opt(.finderOpensIn, .left)
        maskSelectsFolders = opt(.maskSelectsFolders, true)
        renameSelectsExtension = opt(.renameSelectsExtension, false)
        autoRefresh = opt(.autoRefresh, .structure)
        confirmations = opt(.confirmations, .standard)
    }

    public static let standard = OperationOptions()
}

/// Options → Quick Search: which keys start Quick Search when typed with a letter, and whether it filters.
public struct QuickSearchOptions: Equatable, Codable {
    public enum Activation: String, Codable, CaseIterable {
        case controlOption, option, lettersOnly, off

        public var label: String {
            switch self {
            case .controlOption: return "⌃⌥ + letters"
            case .option: return "⌥ + letters"
            case .lettersOnly: return "Letters alone (plain-letter shortcuts such as h j k l are off)"
            case .off: return "Off (only ⌃S)"
            }
        }
    }

    public var activation: Activation
    /// When true, quick search filters the list (hiding non-matching entries) instead of only jumping the cursor.
    public var filterByDefault: Bool

    public init(activation: Activation = .controlOption, filterByDefault: Bool = true) {
        self.activation = activation
        self.filterByDefault = filterByDefault
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        activation = (try? c.decodeIfPresent(Activation.self, forKey: .activation)).flatMap { $0 } ?? .controlOption
        filterByDefault = (try? c.decodeIfPresent(Bool.self, forKey: .filterByDefault)) ?? true
    }

    public static let standard = QuickSearchOptions()
}

/// A folder saved in the directory hotlist (the ▼ on the path bar, ⌃D), as in Total Commander.
public struct QuickLocation: Equatable, Codable {
    public var name: String
    public var path: String

    public init(name: String, path: String) {
        self.name = name
        self.path = path
    }
}

/// Everything on the Options dialog.
public struct Settings: Equatable {
    public var theme: Theme
    public var display: DisplayOptions
    public var operation: OperationOptions
    public var keys: KeyBindings
    public var quickSearch: QuickSearchOptions
    /// The directory hotlist, in the order shown.
    public var quickLocations: [QuickLocation]
    /// Integrated command line options.
    public var commandLine: CommandLineOptions
    /// Colour schemes saved under the user's own names (`SchemeLibrary`).
    public var savedSchemes: [SavedScheme]
    /// Options → FTP.
    public var ftp: FTPOptions = .standard

    public init(theme: Theme = .standard, display: DisplayOptions = .standard,
                operation: OperationOptions = .standard, keys: KeyBindings = .standard,
                quickSearch: QuickSearchOptions = .standard, quickLocations: [QuickLocation] = [],
                commandLine: CommandLineOptions = .standard, savedSchemes: [SavedScheme] = []) {
        self.quickLocations = quickLocations
        self.savedSchemes = savedSchemes
        self.theme = theme
        self.display = display
        self.operation = operation
        self.keys = keys
        self.quickSearch = quickSearch
        self.commandLine = commandLine
    }

    public static let standard = Settings()
}

/// Exported settings: one readable JSON file with every section of the Options dialog.
///   { "format": "ClassicCommander settings", "version": 1, "theme": {…}, "display": {…},
///     "operation": {…}, "keys": {…} }
/// On import, sections missing from the file keep the current values, and unknown keys are ignored,
/// so files from older or newer versions still load.
public enum SettingsFile {
    public static let format = "ClassicCommander settings"
    public static let version = 1

    private struct File: Codable {
        var format: String
        var version: Int
        var theme: Theme?
        var display: DisplayOptions?
        var operation: OperationOptions?
        var keys: KeyBindings?
        var quickSearch: QuickSearchOptions?
        var quickLocations: [QuickLocation]?
        var commandLine: CommandLineOptions?
        var savedSchemes: [SavedScheme]?
        var ftp: FTPOptions?
    }

    public static func export(_ settings: Settings) throws -> Data {
        let file = File(format: format, version: version, theme: settings.theme, display: settings.display,
                        operation: settings.operation, keys: settings.keys, quickSearch: settings.quickSearch,
                        quickLocations: settings.quickLocations, commandLine: settings.commandLine,
                        savedSchemes: settings.savedSchemes, ftp: settings.ftp)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(file)
    }

    /// Reads an exported file over `current`. Throws a readable message for anything else.
    public static func importing(_ data: Data, onto current: Settings) throws -> Settings {
        let file = try decodeFile(data)
        guard file.format == format else {
            throw SearchValidationError(message: "This is not a ClassicCommander settings file.")
        }
        return merge(file, onto: current)
    }

    private static func decodeFile(_ data: Data) throws -> File {
        do {
            return try JSONDecoder().decode(File.self, from: data)
        } catch {
            throw SearchValidationError(message: "This is not a ClassicCommander settings file (or it is damaged).")
        }
    }

    private static func merge(_ file: File, onto current: Settings) -> Settings {
        var s = current
        mergeAppearanceAndBehavior(file, onto: &s)
        mergeKeysAndLocations(file, onto: &s)
        return s
    }

    private static func mergeAppearanceAndBehavior(_ file: File, onto s: inout Settings) {
        if let t = file.theme { s.theme = t }
        if let d = file.display { s.display = d }
        if let o = file.operation { s.operation = o }
    }

    private static func mergeKeysAndLocations(_ file: File, onto s: inout Settings) {
        if let k = file.keys { s.keys = k }
        if let q = file.quickSearch { s.quickSearch = q }
        if let l = file.quickLocations { s.quickLocations = l }
        if let c = file.commandLine { s.commandLine = c }
        if let schemes = file.savedSchemes { s.savedSchemes = schemes }
        if let ftp = file.ftp { s.ftp = ftp }
    }
}

/// Persists the settings in UserDefaults (one key per section, so a bad or old section only
/// resets itself) and posts `didChange` whenever a save actually changes something.
public final class SettingsStore {
    public static let didChange = Notification.Name("ClassicCommander.SettingsStoreDidChange")

    public private(set) var settings: Settings
    private let defaults: UserDefaults

    private enum Key {
        static let theme = "colorTheme"
        static let display = "displayOptions"
        static let operation = "operationOptions"
        static let keys = "keyBindings"
        static let quickSearch = "quickSearchOptions"
        static let quickLocations = "quickLocations"
        static let commandLine = "commandLineOptions"
        static let savedSchemes = "savedColourSchemes"
        static let ftp = "ftpOptions"
        static let headerMigration = "migrations.totalCommanderHeader"
        static let holdMigration = "migrations.contextMenuHold1s"
        static let chromeMigration = "migrations.brightChrome"
        static let linesMigration = "migrations.greyBorders"
        static func sortOrder(_ side: CommanderModel.Side) -> String { side == .left ? "sortOrder.left" : "sortOrder.right" }
        static func lastFolder(_ side: CommanderModel.Side) -> String { side == .left ? "lastFolder.left" : "lastFolder.right" }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let theme = Self.migrateTheme(Self.load(Theme.self, Key.theme, defaults) ?? .standard, defaults: defaults)
        let operation = Self.migrateOperation(Self.load(OperationOptions.self, Key.operation, defaults) ?? .standard, defaults: defaults)
        settings = Self.loadSettings(theme: theme, operation: operation, defaults: defaults)
    }

    private static func migrateTheme(_ initial: Theme, defaults: UserDefaults) -> Theme {
        var theme = initial
        let header = migrateHeader(&theme, defaults: defaults)
        let chrome = migrateChrome(&theme, defaults: defaults)
        let lines = migrateLines(&theme, defaults: defaults)
        if header || chrome || lines, let data = try? JSONEncoder().encode(theme) { defaults.set(data, forKey: Key.theme) }
        return theme
    }

    /// Once: the old dark-blue header becomes the classic blue preset's header. True when it changed.
    private static func migrateHeader(_ theme: inout Theme, defaults: UserDefaults) -> Bool {
        guard !defaults.bool(forKey: Key.headerMigration) else { return false }
        defaults.set(true, forKey: Key.headerMigration)
        guard theme.headerBackground == RGBColor(hex: "#0000A8") else { return false }
        theme.headerBackground = Theme.classicBlue.headerBackground
        theme.headerText = Theme.classicBlue.headerText
        return true
    }

    /// Once: the presets' old grey/beige window colour becomes the dialogs' bright surface; a colour
    /// picked by hand stays. True when it changed.
    private static func migrateChrome(_ theme: inout Theme, defaults: UserDefaults) -> Bool {
        guard !defaults.bool(forKey: Key.chromeMigration) else { return false }
        defaults.set(true, forKey: Key.chromeMigration)
        guard Theme.formerChromes.compactMap(RGBColor.init(hex:)).contains(theme.chrome) else { return false }
        theme.chrome = RGBColor(hex: Theme.dialogSurface)!
        return true
    }

    /// Once: the old cyan line colour (only drop targets used it) becomes the border grey, now that
    /// "Lines and borders" draws every frame; a colour picked by hand stays. True when it changed.
    private static func migrateLines(_ theme: inout Theme, defaults: UserDefaults) -> Bool {
        guard !defaults.bool(forKey: Key.linesMigration) else { return false }
        defaults.set(true, forKey: Key.linesMigration)
        guard theme.lines == RGBColor(hex: Theme.formerLines) else { return false }
        theme.lines = Theme.classicBlue.lines
        return true
    }

    private static func migrateOperation(_ initial: OperationOptions, defaults: UserDefaults) -> OperationOptions {
        var operation = initial
        guard !defaults.bool(forKey: Key.holdMigration) else { return operation }
        defaults.set(true, forKey: Key.holdMigration)
        if operation.contextMenuHold == 3 {
            operation.contextMenuHold = 1
            if let data = try? JSONEncoder().encode(operation) { defaults.set(data, forKey: Key.operation) }
        }
        return operation
    }

    private static func loadSettings(theme: Theme, operation: OperationOptions, defaults: UserDefaults) -> Settings {
        var settings = Settings(
            theme: theme,
            display: load(DisplayOptions.self, Key.display, defaults) ?? .standard,
            operation: operation,
            keys: load(KeyBindings.self, Key.keys, defaults) ?? .standard,
            quickSearch: load(QuickSearchOptions.self, Key.quickSearch, defaults) ?? .standard,
            quickLocations: load([QuickLocation].self, Key.quickLocations, defaults) ?? [],
            commandLine: load(CommandLineOptions.self, Key.commandLine, defaults) ?? .standard,
            savedSchemes: load([SavedScheme].self, Key.savedSchemes, defaults) ?? []
        )
        settings.ftp = load(FTPOptions.self, Key.ftp, defaults) ?? .standard
        return settings
    }

    /// The folder a panel showed last, to open there at the next launch. A folder that is gone
    /// gives its nearest parent that still exists; nil when nothing was remembered.
    public func lastFolder(_ side: CommanderModel.Side) -> URL? {
        guard let path = defaults.string(forKey: Key.lastFolder(side)), path.hasPrefix("/") else { return nil }
        var url = URL(fileURLWithPath: path, isDirectory: true)
        var isFolder: ObjCBool = false
        while !(FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) && isFolder.boolValue) {
            guard url.path != "/" else { return nil }
            url = url.deletingLastPathComponent()
        }
        return url
    }

    /// Where the divider between the panels was left (the left panel's share; 0.5 = halves).
    public var splitRatio: CGFloat {
        get {
            let value = defaults.double(forKey: "panels.split")
            return value > 0.05 && value < 0.95 ? CGFloat(value) : 0.5
        }
        set { defaults.set(Double(newValue), forKey: "panels.split") }
    }

    /// A panel's sort column and direction as last used (name, ascending when nothing was saved).
    public func sortOrder(_ side: CommanderModel.Side) -> SortOrder {
        Self.load(SortOrder.self, Key.sortOrder(side), defaults) ?? SortOrder()
    }

    public func saveSortOrder(_ order: SortOrder, side: CommanderModel.Side) {
        store(order, Key.sortOrder(side))
    }

    /// A panel's tabs as saved (folders, and which one was active).
    public func tabs(_ side: CommanderModel.Side) -> (paths: [String], active: Int) {
        let key = side == .left ? "tabs.left" : "tabs.right"
        return (defaults.stringArray(forKey: key) ?? [], defaults.integer(forKey: key + ".active"))
    }

    public func saveTabs(_ tabs: PanelTabs, side: CommanderModel.Side) {
        let key = side == .left ? "tabs.left" : "tabs.right"
        let saved = tabs.saved
        defaults.set(saved.paths, forKey: key)
        defaults.set(saved.active, forKey: key + ".active")
    }

    /// Remembers a panel's folder (folders on this Mac only; a server connection isn't reopened).
    public func rememberFolder(_ url: URL, side: CommanderModel.Side) {
        guard url.isFileURL else { return }
        defaults.set(url.path, forKey: Key.lastFolder(side))
    }

    public var theme: Theme { settings.theme }
    public var display: DisplayOptions { settings.display }
    public var operation: OperationOptions { settings.operation }
    public var keys: KeyBindings { settings.keys }
    public var commandLine: CommandLineOptions { settings.commandLine }

    public func save(_ new: Settings) {
        guard new != settings else { return }
        storeIfChanged(new.theme, settings.theme, Key.theme)
        storeIfChanged(new.display, settings.display, Key.display)
        storeIfChanged(new.operation, settings.operation, Key.operation)
        storeIfChanged(new.keys, settings.keys, Key.keys)
        storeIfChanged(new.quickSearch, settings.quickSearch, Key.quickSearch)
        storeIfChanged(new.quickLocations, settings.quickLocations, Key.quickLocations)
        storeIfChanged(new.commandLine, settings.commandLine, Key.commandLine)
        storeIfChanged(new.savedSchemes, settings.savedSchemes, Key.savedSchemes)
        storeIfChanged(new.ftp, settings.ftp, Key.ftp)
        settings = new
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    private func storeIfChanged<T: Encodable & Equatable>(_ value: T, _ old: T, _ key: String) {
        if value != old { store(value, key) }
    }

    private static func load<T: Decodable>(_ type: T.Type, _ key: String, _ defaults: UserDefaults) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func store<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        }
    }
}
