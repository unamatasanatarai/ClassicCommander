import Foundation

/// ClassicCommander-managed command history, independent of `.zsh_history` and `.bash_history`.
/// Entries are stored newest-first (`entries[0]` is the most recently executed command).
public final class CommandHistoryStore {
    public private(set) var entries: [String] = []
    public var limit: Int {
        didSet {
            limit = max(1, limit)
            trimToLimit()
        }
    }
    private let storageURL: URL

    /// Tests point this at a temporary folder so they never touch the user's real history.
    public static var storageDirectoryOverride: URL?

    public static func defaultStorageURL() -> URL {
        if let dir = storageDirectoryOverride { return dir.appendingPathComponent("command_history.json") }
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("ClassicCommander", isDirectory: true)
            .appendingPathComponent("command_history.json")
    }

    public init(storageURL: URL = CommandHistoryStore.defaultStorageURL(), limit: Int = 1000) {
        self.storageURL = storageURL
        self.limit = max(1, limit)
        load()
    }

    /// Records an executed command if non-empty and not identical to the immediately preceding entry.
    public func record(_ command: String) {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if entries.first == trimmed { return }
        entries.insert(trimmed, at: 0)
        trimToLimit()
        save()
    }

    public func clear() {
        entries.removeAll()
        save()
    }

    private func trimToLimit() {
        if entries.count > limit {
            entries = Array(entries.prefix(limit))
        }
    }

    public func load() {
        guard let data = try? Data(contentsOf: storageURL),
              let decoded = try? JSONDecoder().decode([String].self, from: data) else {
            return
        }
        entries = Array(decoded.prefix(limit))
    }

    public func save() {
        let dir = storageURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }
}

/// Tracks Up/Down (`Ctrl+P`/`Ctrl+N`) cursor position through `CommandHistoryStore` while preserving
/// any unsaved draft typed before browsing.
public final class CommandHistoryNavigator {
    private var index: Int?
    private var draft: String = ""

    public init() {}

    public func reset() {
        index = nil
        draft = ""
    }

    /// Moves backward in history (older command). Returns the string to display, or nil if at the oldest entry.
    public func previous(currentText: String, history: [String]) -> String? {
        guard !history.isEmpty else { return nil }
        if let current = index {
            let nextIndex = current + 1
            guard nextIndex < history.count else { return nil }
            index = nextIndex
            return history[nextIndex]
        } else {
            draft = currentText
            index = 0
            return history[0]
        }
    }

    /// Moves forward in history (newer command, eventually returning to the saved draft).
    public func next(history: [String]) -> String? {
        guard let current = index else { return nil }
        if current == 0 {
            index = nil
            return draft
        }
        let nextIndex = current - 1
        index = nextIndex
        return history[nextIndex]
    }
}
