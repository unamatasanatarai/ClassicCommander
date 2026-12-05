import Foundation

/// Options → Confirmations: which questions are asked before a file operation (Total Commander's
/// "Confirm before"). Every question is on by default.
public struct ConfirmationOptions: Equatable, Codable {
    /// 8: "Move … to the Trash?"
    public var moveToTrash = true
    /// ⇧8, and deleting on a server (both can't be undone).
    public var deletePermanently = true
    /// Deleting a folder that still has files in it.
    public var deleteNonEmptyFolders = true
    /// "Target file exists" during a copy or move.
    public var overwriteFiles = true
    /// Overwriting or deleting a file that is read-only.
    public var readOnlyFiles = true
    /// Overwriting or deleting a hidden file (a dot file, or hidden in Finder).
    public var hiddenFiles = true
    /// Copying or moving by drag and drop shows the Copy / Move dialog first.
    public var dragAndDrop = true
    /// ⌘Q quits only when pressed twice in a row ("Press ⌘Q again to quit"); off, at once.
    public var quitWithCommandQ = true

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func flag(_ key: CodingKeys) -> Bool { (try? c.decodeIfPresent(Bool.self, forKey: key)) ?? true }
        moveToTrash = flag(.moveToTrash)
        deletePermanently = flag(.deletePermanently)
        deleteNonEmptyFolders = flag(.deleteNonEmptyFolders)
        overwriteFiles = flag(.overwriteFiles)
        readOnlyFiles = flag(.readOnlyFiles)
        hiddenFiles = flag(.hiddenFiles)
        dragAndDrop = flag(.dragAndDrop)
        quitWithCommandQ = flag(.quitWithCommandQ)
    }

    public static let standard = ConfirmationOptions()
}

/// Decides, from `ConfirmationOptions`, whether a delete or an overwrite is asked about, and what
/// the question points out. Pure, so the rules are tested without dialogs.
public enum ConfirmationPolicy {
    /// What matters about one item for the questions.
    public struct Facts: Equatable {
        public var name: String
        public var isNonEmptyFolder = false
        public var isReadOnly = false
        public var isHidden = false

        public init(name: String, isNonEmptyFolder: Bool = false, isReadOnly: Bool = false, isHidden: Bool = false) {
            self.name = name
            self.isNonEmptyFolder = isNonEmptyFolder
            self.isReadOnly = isReadOnly
            self.isHidden = isHidden
        }
    }

    /// The facts of an entry. On this Mac they are read from the disk; on a server a folder counts
    /// as not empty (finding out would mean listing it) and only dot files count as hidden.
    public static func facts(for entry: FileEntry) -> Facts {
        guard entry.url.isFileURL else {
            return Facts(name: entry.name, isNonEmptyFolder: entry.kind == .directory, isHidden: entry.name.hasPrefix("."))
        }
        var facts = facts(atLocal: entry.url)
        facts.name = entry.name
        return facts
    }

    /// The facts of a file or folder on this Mac (a missing one has none).
    public static func facts(atLocal url: URL) -> Facts {
        let values = try? url.resourceValues(forKeys: [.isHiddenKey, .isDirectoryKey, .isSymbolicLinkKey])
        var facts = Facts(name: url.lastPathComponent)
        facts.isHidden = url.lastPathComponent.hasPrefix(".") || values?.isHidden == true
        let path = url.path
        facts.isReadOnly = FileManager.default.fileExists(atPath: path) && !FileManager.default.isWritableFile(atPath: path)
        if values?.isDirectory == true, values?.isSymbolicLink != true {
            let first = try? FileManager.default.contentsOfDirectory(atPath: path).first
            facts.isNonEmptyFolder = first != nil
        }
        return facts
    }

    /// The delete question's extra lines ("Not empty: folder “media”"), [] when there is nothing
    /// special to point out, or nil when no question is asked at all.
    public static func deleteNotes(_ items: [Facts], permanently: Bool, options: ConfirmationOptions) -> [String]? {
        let notes = [
            options.deleteNonEmptyFolders ? note("Not empty", items.filter(\.isNonEmptyFolder)) : nil,
            options.readOnlyFiles ? note("Read-only", items.filter(\.isReadOnly)) : nil,
            options.hiddenFiles ? note("Hidden", items.filter(\.isHidden)) : nil,
        ].compactMap { $0 }
        let always = permanently ? options.deletePermanently : options.moveToTrash
        return always || !notes.isEmpty ? notes : nil
    }

    /// Whether "target file exists" is asked about for this target (nil facts: not known, e.g. on a
    /// server); otherwise the file is replaced.
    public static func asksBeforeOverwrite(_ target: Facts?, options: ConfirmationOptions) -> Bool {
        if options.overwriteFiles { return true }
        guard let target = target else { return false }
        return (options.readOnlyFiles && target.isReadOnly) || (options.hiddenFiles && target.isHidden)
    }

    /// "Hidden: “.env”, “.git” and 3 more"; nil when no item has the fact.
    static func note(_ key: String, _ items: [Facts]) -> String? {
        guard !items.isEmpty else { return nil }
        let shown = items.prefix(3).map { "“\($0.name)”" }.joined(separator: ", ")
        return "\(key): " + shown + (items.count > 3 ? " and \(items.count - 3) more" : "")
    }
}
