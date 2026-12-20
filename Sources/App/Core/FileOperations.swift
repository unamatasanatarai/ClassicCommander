import CoreServices
import Foundation

/// Outcome of a delete or another operation done in one go.
public struct OperationReport: Equatable {
    public var done = 0
    public var skipped = 0
    public var errors: [String] = []
    public var cancelled = false
}

/// Where Copy (5) and Move/Rename (6) put things, Total Commander style:
/// - the target is a folder (items go inside it) or, for a single item, a new path (rename/copy-as);
/// - several items into a folder that does not exist yet create it.
/// The copying itself runs in the queue (TransferManager).
public enum TransferTarget {
    /// Pairs each source with its destination for the text typed in the dialog.
    /// A relative `target` is taken relative to `base` (the source panel's folder); "~" is home.
    public static func plan(sources: [URL], target: String, base: URL) -> (pairs: [(URL, URL)], createFolder: URL?) {
        var text = target.trimmingCharacters(in: .whitespaces)
        if text.hasSuffix("*.*") { text.removeLast(3) }
        let dest = resolvedDestination(text: text, base: base)
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: dest.path, isDirectory: &isDir)
        if targetsDirectory(exists: exists, isDir: isDir.boolValue, text: text, sourceCount: sources.count) {
            return (sources.map { ($0, dest.appendingPathComponent($0.lastPathComponent)) }, exists ? nil : dest)
        }
        return (sources.map { ($0, dest) }, nil)
    }

    private static func targetsDirectory(exists: Bool, isDir: Bool, text: String, sourceCount: Int) -> Bool {
        (exists && isDir) || text.hasSuffix("/") || sourceCount > 1
    }

    private static func resolvedDestination(text: String, base: URL) -> URL {
        let expanded = (text as NSString).expandingTildeInPath
        let url = expanded.hasPrefix("/") ? URL(fileURLWithPath: expanded) : base.appendingPathComponent(expanded)
        return url.standardizedFileURL
    }

    /// Why a pair can't be done (copying onto itself or into itself), or nil.
    public static func problem(_ source: URL, _ destination: URL, move: Bool) -> String? {
        let s = source.standardizedFileURL.path, d = destination.standardizedFileURL.path
        if s == d { return "\(source.lastPathComponent): source and target are the same" }
        if d.hasPrefix(s + "/") { return "\(source.lastPathComponent): cannot \(move ? "move" : "copy") a folder into itself" }
        return nil
    }
}

/// What the Copy / Move dialog asks.
public struct TransferQuestion {
    public let verb: String
    public let message: String
    public let defaultTarget: String
    /// Counts what would be copied with a "files of type" mask (nil: all), in the background.
    public let count: (FileMask?, CancelFlag) -> TransferStats
}

/// What the Copy / Move dialog answered.
public struct TransferAnswer: Equatable {
    public var target: String
    /// "Only files of type" (empty: all files).
    public var mask: String = ""
    public var verify = false
    /// ⌃2 Queue: wait for the queued jobs before it instead of starting now.
    public var queue = false

    public init(target: String, mask: String = "", verify: Bool = false, queue: Bool = false) {
        self.target = target
        self.mask = mask
        self.verify = verify
        self.queue = queue
    }

    public var fileMask: FileMask? { mask.trimmingCharacters(in: .whitespaces).isEmpty ? nil : FileMask(mask) }
}

/// Files, folders and bytes a copy would take (shown in the Copy / Move dialog).
public struct TransferStats: Equatable {
    public var files = 0
    public var folders = 0
    public var bytes: Int64 = 0
    /// false when folders on a server weren't looked into (their contents aren't counted).
    public var complete = true

    /// Counts entries of a panel: local folders are walked; server folders only counted.
    public static func count(_ entries: [FileEntry], mask: FileMask?, cancel: CancelFlag) -> TransferStats {
        var stats = TransferStats()
        for entry in entries where !cancel.isCancelled {
            if entry.kind == .file || entry.isSymlink {
                addFile(entry.name, size: entry.isSymlink ? 0 : entry.size ?? 0, mask: mask, into: &stats)
            } else {
                countFolder(entry.url, mask: mask, cancel: cancel, into: &stats)
            }
        }
        return stats
    }

    private static func addFile(_ name: String, size: Int64, mask: FileMask?, into stats: inout TransferStats) {
        if let mask = mask, !mask.matches(FileEntry(name: name, url: URL(fileURLWithPath: "/" + name), kind: .file)) {
            return
        }
        stats.files += 1
        stats.bytes = stats.bytes.addingSaturated(size)
    }

    private static func countFolder(_ folder: URL, mask: FileMask?, cancel: CancelFlag, into stats: inout TransferStats) {
        stats.folders += 1
        guard folder.isFileURL else { stats.complete = false; return }
        let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey])
        while let url = walker?.nextObject() as? URL, !cancel.isCancelled {
            let v = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey])
            if v?.isDirectory == true { stats.folders += 1 }
            else { addFile(url.lastPathComponent, size: v?.isSymbolicLink == true ? 0 : Int64(v?.fileSize ?? 0), mask: mask, into: &stats) }
        }
    }
}

public enum FileCommandsCore {
    /// Asks Finder to delete `urls` (one Apple Event): only Finder records where a trashed item came
    /// from, so only then does "Put Back" work in the Trash. Throws when Finder refuses or is not
    /// allowed (Automation permission). Tests replace it, so no test ever drives the real Finder.
    public static var finderTrash: ([URL]) throws -> Void = sendFinderDelete
    /// The app asked to delete; tests point it at an app that does not exist, so the event fails.
    static var finderBundleID = "com.apple.finder"

    static func sendFinderDelete(_ urls: [URL]) throws {
        let finder = NSAppleEventDescriptor(bundleIdentifier: finderBundleID)
        let event = NSAppleEventDescriptor(eventClass: AEEventClass(kAECoreSuite), eventID: AEEventID(kAEDelete),
                                           targetDescriptor: finder, returnID: AEReturnID(kAutoGenerateReturnID),
                                           transactionID: AETransactionID(kAnyTransactionID))
        let items = NSAppleEventDescriptor.list()
        for (i, url) in urls.enumerated() { items.insert(NSAppleEventDescriptor(fileURL: url), at: i + 1) }
        event.setParam(items, forKeyword: keyDirectObject)
        _ = try event.sendEvent(options: [.waitForReply], timeout: 120)
    }

    /// F8: moves items to the Trash (recoverable), never deletes outright. Finder does it when it
    /// can, so the items can be put back; anything still in place afterwards is trashed directly.
    public static func trash(_ urls: [URL]) -> OperationReport {
        var report = OperationReport()
        let present = Set(urls.filter(itemExists))
        if !present.isEmpty { try? finderTrash(urls.filter(present.contains)) }
        for url in urls {
            if present.contains(url), !itemExists(url) { report.done += 1; continue }
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                report.done += 1
            } catch {
                report.errors.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        return report
    }

    /// Moves one item to the Trash the same way (Synchronize deletes item by item).
    public static func trashItem(_ url: URL) throws {
        if let error = trash([url]).errors.first {
            throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError,
                          userInfo: [NSLocalizedDescriptionKey: error])
        }
    }

    /// True while something (even a dangling symbolic link) is at `url`.
    static func itemExists(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
    }

    /// ⇧8: deletes items for good (no Trash).
    public static func remove(_ urls: [URL]) -> OperationReport {
        var report = OperationReport()
        for url in urls {
            do {
                try FileManager.default.removeItem(at: url)
                report.done += 1
            } catch {
                report.errors.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        return report
    }

    /// ⇧4: creates an empty file in `directory` and returns its URL. An existing file is kept as it is
    /// (it is simply edited); a name with a "/" is refused.
    public static func makeEmptyFile(named name: String, in directory: URL) throws -> URL {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard isPlainName(trimmed) else { throw CocoaError(.fileWriteInvalidFileName) }
        let url = directory.appendingPathComponent(trimmed)
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) {
            if isDirectory.boolValue { throw CocoaError(.fileWriteFileExists) }
            return url
        }
        guard FileManager.default.createFile(atPath: url.path, contents: Data()) else {
            throw CocoaError(.fileWriteNoPermission)
        }
        return url
    }

    /// A name one file can have: not empty, not "." or "..", no "/".
    public static func isPlainName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/")
    }

    /// F7: creates a folder (a path like "a/b/c" creates all of them). Returns the first new component's name.
    public static func makeFolder(named name: String, in directory: URL) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed != ".", trimmed != ".." else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let url = directory.appendingPathComponent(trimmed)
        if FileManager.default.fileExists(atPath: url.path) {
            throw CocoaError(.fileWriteFileExists)
        }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return trimmed.split(separator: "/").first.map(String.init) ?? trimmed
    }
}
