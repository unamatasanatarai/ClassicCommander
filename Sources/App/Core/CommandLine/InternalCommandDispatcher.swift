import Foundation

/// Dispatches `cd`, `cm_` internal ClassicCommander commands, and `em_` user-defined commands.
public enum InternalCommandDispatcher {
    public enum DispatchOutcome: Equatable {
        case navigateActivePanel(URL)
        case performAction(CommandAction)
        case executeUserCommand(UserDefinedCommand, expandedCommand: String, arguments: [String], workingDirectory: URL, mode: CommandLineExecutionMode, tempFiles: [URL])
        case error(String)
    }

    /// Explicit Total Commander `cm_` aliases mapped to ClassicCommander's `CommandAction`.
    public static let cmAliases: [String: CommandAction] = [
        "cm_copy": .copy,
        "cm_move": .move,
        "cm_renmov": .move,
        "cm_renameonly": .renameInPlace,
        "cm_delete": .delete,
        "cm_mkdir": .newFolder,
        "cm_makedir": .newFolder,
        "cm_refresh": .refresh,
        "cm_rereadsource": .refresh,
        "cm_switchtonexttab": .nextTab,
        "cm_switchtoprevioustab": .previousTab,
        "cm_srcactivatetab1": .goToTab1,
        "cm_srcactivatetab2": .goToTab2,
        "cm_srcactivatetab3": .goToTab3,
        "cm_srcactivatetab4": .goToTab4,
        "cm_srcactivatetab5": .goToTab5,
        "cm_srcactivatetab6": .goToTab6,
        "cm_srcactivatetab7": .goToTab7,
        "cm_srcactivatetab8": .goToTab8,
        "cm_showcmdlinehistory": .showCommandHistory,
        "cm_clearcmdline": .clearCommandLine,
        "cm_addfilenametocmdline": .insertFileName,
        "cm_addpathandfilenametocmdline": .insertFullFilePath,
        "cm_focuscmdline": .focusCommandLine,
        "cm_openterminal": .openTerminal,
        "cm_openinfinder": .openInFinder,
        "cm_selectall": .selectAll,
        "cm_clearall": .deselectAll,
        "cm_deselectall": .deselectAll,
        "cm_swappanels": .swapPanels,
        "cm_exchange": .swapPanels,
        "cm_searchfor": .findFiles,
        "cm_findfiles": .findFiles,
        "cm_filesync": .synchronizeDirs,
        "cm_synchronizedirs": .synchronizeDirs,
        "cm_multirename": .multiRename,
        "cm_packfiles": .packFiles,
        "cm_unpackfiles": .unpackFiles,
        "cm_setattrib": .changeAttributes,
        "cm_changeattributes": .changeAttributes,
    ]

    /// Canonical `cm_` command names for autocomplete and the Command Browser.
    public static let allInternalCommands: [(name: String, action: CommandAction)] = {
        var result: [(String, CommandAction)] = [
            ("cm_Copy", .copy),
            ("cm_Move", .move),
            ("cm_RenameOnly", .renameInPlace),
            ("cm_Delete", .delete),
            ("cm_MakeDir", .newFolder),
            ("cm_Refresh", .refresh),
            ("cm_SwitchToNextTab", .nextTab),
            ("cm_SwitchToPreviousTab", .previousTab),
            ("cm_SrcActivateTab1", .goToTab1),
            ("cm_SrcActivateTab2", .goToTab2),
            ("cm_SrcActivateTab3", .goToTab3),
            ("cm_SrcActivateTab4", .goToTab4),
            ("cm_SrcActivateTab5", .goToTab5),
            ("cm_SrcActivateTab6", .goToTab6),
            ("cm_SrcActivateTab7", .goToTab7),
            ("cm_SrcActivateTab8", .goToTab8),
            ("cm_ShowCmdLineHistory", .showCommandHistory),
            ("cm_ClearCmdLine", .clearCommandLine),
            ("cm_AddFileNameToCmdline", .insertFileName),
            ("cm_AddPathAndFileNameToCmdline", .insertFullFilePath),
            ("cm_FocusCmdLine", .focusCommandLine),
            ("cm_OpenTerminal", .openTerminal),
            ("cm_OpenInFinder", .openInFinder),
            ("cm_SelectAll", .selectAll),
            ("cm_DeselectAll", .deselectAll),
            ("cm_SwapPanels", .swapPanels),
            ("cm_FindFiles", .findFiles),
            ("cm_SynchronizeDirs", .synchronizeDirs),
            ("cm_MultiRename", .multiRename),
            ("cm_PackFiles", .packFiles),
            ("cm_UnpackFiles", .unpackFiles),
            ("cm_ChangeAttributes", .changeAttributes),
        ]
        let existing = Set(result.map { $0.0.lowercased() })
        for action in CommandAction.allCases {
            let name = "cm_" + action.rawValue.prefix(1).uppercased() + String(action.rawValue.dropFirst())
            if !existing.contains(name.lowercased()) {
                result.append((name, action))
            }
        }
        return result.sorted { $0.0.localizedCaseInsensitiveCompare($1.0) == .orderedAscending }
    }()

    public static var allCommandNames: [String] {
        allInternalCommands.map(\.name)
    }

    public static func resolveInternalCommand(named rawName: String) -> CommandAction? {
        let lower = rawName.lowercased()
        if let action = cmAliases[lower] { return action }
        if lower.hasPrefix("cm_") {
            let suffix = String(lower.dropFirst(3))
            if let action = CommandAction.allCases.first(where: { $0.rawValue.lowercased() == suffix }) {
                return action
            }
        }
        return nil
    }

    public static func resolveChangeDirectory(
        argument rawArg: String,
        activeDirectory: URL,
        previousDirectory: URL?
    ) -> DispatchOutcome {
        let trimmed = rawArg.trimmingCharacters(in: .whitespacesAndNewlines)
        let unquoted = ShellEscaping.tokenize(trimmed).first ?? trimmed

        let targetURL: URL
        if ["", "~"].contains(unquoted) {   // bare `cd` goes home, like `cd ~`
            targetURL = FileManager.default.homeDirectoryForCurrentUser
        } else if unquoted == "-" {
            guard let prev = previousDirectory else {
                return .error("cd: no previous directory for active panel")
            }
            targetURL = prev
        } else {
            targetURL = ShellEscaping.resolvePath(unquoted, relativeTo: activeDirectory)
        }

        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: targetURL.path, isDirectory: &isDir) else {
            return .error("cd: no such file or directory: \(targetURL.path)")
        }
        guard isDir.boolValue else {
            return .error("cd: not a directory: \(targetURL.path)")
        }
        return .navigateActivePanel(targetURL)
    }

    public static func resolveUserCommand(
        named rawName: String,
        extraArguments: String,
        context: CommandContext,
        options: CommandLineOptions
    ) -> DispatchOutcome {
        let lower = rawName.lowercased()
        guard let cmd = options.userCommands.first(where: { $0.canonicalName.lowercased() == lower }) else {
            return .error("Unknown user command: \(rawName)")
        }
        let workingDir: URL
        if cmd.workingDirectory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            workingDir = context.activeDirectory
        } else {
            workingDir = ShellEscaping.resolvePath(cmd.workingDirectory, relativeTo: context.activeDirectory)
        }

        do {
            let template = [cmd.parameters, extraArguments]
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            let expansion = try MacroExpander.expand(template: template, context: context)
            let fullCmdString: String
            if expansion.commandString.isEmpty {
                fullCmdString = cmd.command
            } else {
                fullCmdString = "\(ShellEscaping.quote(cmd.command)) \(expansion.commandString)"
            }
            return .executeUserCommand(
                cmd,
                expandedCommand: fullCmdString,
                arguments: expansion.arguments,
                workingDirectory: workingDir,
                mode: cmd.executionMode,
                tempFiles: expansion.temporaryFiles
            )
        } catch {
            return .error("Failed to expand parameters for \(cmd.canonicalName): \(error.localizedDescription)")
        }
    }
}
