import Foundation

/// Snapshot of both file panels used for command execution, insertion, and macro substitution.
public struct CommandContext: Equatable {
    public let activePanel: CommanderModel.Side
    public let inactivePanel: CommanderModel.Side
    public let activeDirectory: URL
    public let inactiveDirectory: URL
    public let activeFile: FileEntry?
    public let inactiveFile: FileEntry?
    /// What an operation acts on: the marked files, else the file under the cursor (from the panels).
    public let selectedFiles: [FileEntry]
    public let inactiveSelectedFiles: [FileEntry]
    public let isActiveRemote: Bool
    public let isInactiveRemote: Bool

    public init(
        activePanel: CommanderModel.Side = .left,
        activeDirectory: URL,
        inactiveDirectory: URL,
        activeFile: FileEntry? = nil,
        inactiveFile: FileEntry? = nil,
        selectedFiles: [FileEntry] = [],
        inactiveSelectedFiles: [FileEntry] = [],
        isActiveRemote: Bool = false,
        isInactiveRemote: Bool = false
    ) {
        self.activePanel = activePanel
        self.inactivePanel = activePanel.other
        self.activeDirectory = activeDirectory
        self.inactiveDirectory = inactiveDirectory
        self.activeFile = activeFile
        self.inactiveFile = inactiveFile
        self.selectedFiles = selectedFiles
        self.inactiveSelectedFiles = inactiveSelectedFiles
        self.isActiveRemote = isActiveRemote
        self.isInactiveRemote = isInactiveRemote
    }

    public init(model: CommanderModel) {
        let active = model.active
        let inactive = model.inactive
        let activeEntry = active.currentEntry.flatMap { $0.kind == .parent ? nil : $0 }
        let inactiveEntry = inactive.currentEntry.flatMap { $0.kind == .parent ? nil : $0 }
        self.init(
            activePanel: model.activeSide,
            activeDirectory: active.directory,
            inactiveDirectory: inactive.directory,
            activeFile: activeEntry,
            inactiveFile: inactiveEntry,
            selectedFiles: active.operationTargets.filter { $0.kind != .parent },
            inactiveSelectedFiles: inactive.operationTargets.filter { $0.kind != .parent },
            isActiveRemote: active.isRemote,
            isInactiveRemote: inactive.isRemote
        )
    }

    /// Trailing-slash directory path for `%P` / `%T` and path insertion.
    public static func directoryPathWithSlash(_ url: URL) -> String {
        let path = url.path
        return path.hasSuffix("/") ? path : path + "/"
    }
}
