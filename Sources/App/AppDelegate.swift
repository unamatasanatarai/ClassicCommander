import Cocoa
import os

public final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation, NSMenuDelegate {
    private static let logger = Logger(subsystem: AppConfig.bundleIdentifier, category: "Application")

    private(set) var statusBarController: StatusBarController?

    // Lazy window initialization: backing store and view hierarchy are allocated only on demand,
    // saving ~16MB of resident memory during routine background/status bar operation.
    private lazy var window: NSWindow = createWindow()
    var commanderView: CommanderView?
    private let settings: SettingsStore
    /// Where the main window keeps its frame ("" = not saved; tests).
    private let windowAutosaveName: String
    /// Brings the app to the front when showing windows (tests turn it off).
    var activatesApp = true
    private var quitGate = DoublePressGate(interval: 1.5)
    private(set) lazy var optionsController = OptionsWindowController(store: settings)
    /// The `ccmd` terminal command of this copy of the app (tests point it at a scratch folder).
    lazy var commandLineTool = CommandLineTool(appBundle: Bundle.main.bundleURL)

    public init(settings: SettingsStore = SettingsStore(), windowAutosaveName: String = "MainWindow") {
        self.settings = settings
        self.windowAutosaveName = windowAutosaveName
        super.init()
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        L10n.language = settings.display.language
        FTPOptions.current = settings.settings.ftp
        applyDockPolicy()
        // No "Show Tab Bar / Show All Tabs" (macOS adds them to a menu named View).
        NSWindow.allowsAutomaticWindowTabbing = false
        ComboHover.install()
        NSApp.servicesProvider = self
        UIGallery.shared.appDelegate = self
        setupMainMenu()

        updateStatusBarIcon()
        showWindow()
        Self.logger.info("\(AppConfig.appName, privacy: .public) started successfully.")
    }

    public func showWindow() {
        window.makeKeyAndOrderFront(nil)
        if activatesApp { NSApp.activate(ignoringOtherApps: true) }
    }

    private func buildAppMenu() -> NSMenu {
        let appMenu = NSMenu()
        let aboutItem = NSMenuItem(title: "About \(AppConfig.appName)", action: #selector(showAboutPanel), keyEquivalent: "")
        aboutItem.target = self
        appMenu.addItem(aboutItem)
        appMenu.addItem(NSMenuItem.separator())
        let prefsItem = NSMenuItem(title: "Preferences…", action: #selector(showOptions), keyEquivalent: ",")
        prefsItem.target = self
        appMenu.addItem(prefsItem)
        // Its title follows the tool's state (validateMenuItem): Install… or Uninstall….
        let cliItem = NSMenuItem(title: CommandLineToolDialogs.menuTitle(for: commandLineTool),
                                 action: #selector(installOrRemoveCommandLineTool), keyEquivalent: "")
        cliItem.target = self
        appMenu.addItem(cliItem)
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(NSMenuItem(title: "Hide \(AppConfig.appName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
        let hideOthersItem = NSMenuItem(title: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthersItem.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthersItem)
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        // ⌘Q must be pressed twice so a stray keystroke never closes the commander.
        let quitItem = NSMenuItem(title: "Quit \(AppConfig.appName)", action: #selector(quitPressed), keyEquivalent: "q")
        quitItem.target = self
        appMenu.addItem(quitItem)
        return appMenu
    }

    private func buildViewMenu() -> NSMenu {
        let viewMenu = NSMenu(title: "View")
        viewMenu.delegate = self
        let sortMenu: [CommandAction] = [.sortByName, .sortByExtension, .sortByDate, .sortBySize, .sortUnsorted, .reverseOrder]
        let showMenu: [CommandAction] = [.showAllFiles, .showPrograms, .showCustomFilter]
        let toggles: [CommandAction] = [.toggleHiddenFiles, .toggleFunctionKeyBar, .toggleCommandLine, .toggleFolderBrackets]
        for (i, group) in [sortMenu, showMenu, toggles, [.quickFilter, .refresh, .swapPanels]].enumerated() {
            if i > 0 { viewMenu.addItem(.separator()) }
            for action in group {
                let item = NSMenuItem(title: Self.menuTitles[action] ?? action.label, action: #selector(netCommand(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = action.rawValue
                viewMenu.addItem(item)
            }
        }
        return viewMenu
    }

    private func buildEditMenu() -> NSMenu {
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Delete", action: #selector(NSText.delete(_:)), keyEquivalent: "")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        return editMenu
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // Application Menu
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        appMenuItem.submenu = buildAppMenu()

        // Edit Menu: text fields (FTP dialogs, Find Files, Options…) get ⌘X/⌘C/⌘V/⌘A/⌘Z only
        // through these menu items, which go to whatever field has the focus.
        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        editMenuItem.submenu = buildEditMenu()

        // View Menu (Total Commander's "Show" menu): sorting, filters and what is shown, for the active panel.
        let viewMenuItem = NSMenuItem()
        mainMenu.addItem(viewMenuItem)
        viewMenuItem.submenu = buildViewMenu()

        // Select Menu (Total Commander's "Mark" menu): every way to select, copy names, compare folders.
        let selectMenuItem = NSMenuItem()
        mainMenu.addItem(selectMenuItem)
        selectMenuItem.submenu = buildSelectMenu()

        // Commands Menu (Total Commander's tools)
        let commandsMenuItem = NSMenuItem()
        mainMenu.addItem(commandsMenuItem)
        commandsMenuItem.submenu = buildCommandsMenu()

        // Net Menu (FTP, as in Total Commander)
        let netMenuItem = NSMenuItem()
        mainMenu.addItem(netMenuItem)
        netMenuItem.submenu = buildNetMenu()

        // Debug (UI Gallery) menu: one item, the palette (every window, popup and dialog is there).
        let galleryMenuItem = NSMenuItem()
        mainMenu.addItem(galleryMenuItem)
        let galleryMenu = NSMenu(title: "Debug (UI Gallery)")
        let paletteItem = NSMenuItem(title: "UI Debug Palette…", action: #selector(UIGallery.showGalleryPalette), keyEquivalent: "u")
        paletteItem.keyEquivalentModifierMask = [.command, .option, .shift]
        paletteItem.target = UIGallery.shared
        galleryMenu.addItem(paletteItem)
        galleryMenuItem.submenu = galleryMenu

        // Window Menu
        let windowMenuItem = NSMenuItem()
        mainMenu.addItem(windowMenuItem)

        let windowMenu = NSMenu(title: "Window")
        let openWindowItem = NSMenuItem(title: "Open Window", action: #selector(openWindowFromMenu), keyEquivalent: "o")
        openWindowItem.target = self
        windowMenu.addItem(openWindowItem)
        // The copy / move queue is about every copy, local or remote, so it lives here (like Safari's Downloads).
        let queueItem = NSMenuItem(title: Self.menuTitles[.ftpTransfers] ?? "Queue…", action: #selector(netCommand(_:)), keyEquivalent: "")
        queueItem.target = self
        queueItem.representedObject = CommandAction.ftpTransfers.rawValue
        windowMenu.addItem(queueItem)
        windowMenu.addItem(NSMenuItem.separator())

        let closeItem = NSMenuItem(title: "Close Window", action: #selector(closeWindowOrTab(_:)), keyEquivalent: "w")
        closeItem.target = self
        windowMenu.addItem(closeItem)
        let minimizeItem = NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(minimizeItem)
        windowMenuItem.submenu = windowMenu

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
        Translator.translate(mainMenu)
    }

    /// Options → General → Language: menus and every open window switch at once.
    func applyLanguage() {
        guard L10n.language != settings.display.language else { return }
        L10n.language = settings.display.language
        if let menu = NSApp.mainMenu { Translator.translate(menu) }
        for window in NSApp.windows { Translator.translate(window) }
        commanderView?.needsDisplay = true
    }

    @objc func closeWindowOrTab(_ sender: Any?) {
        if let keyWin = NSApp.keyWindow, keyWin !== window {
            keyWin.performClose(sender)
            return
        }
        if let commander = commanderView, commander.hasMultipleTabs(in: commander.model.activeSide) {
            commander.perform(.closeTab)
        } else {
            window.performClose(sender)
        }
    }

    @objc private func quitPressed() {
        let eventType = NSApp.currentEvent?.type
        let isMenuClick = eventType != nil && eventType != .keyDown
        if isMenuClick || !settings.operation.confirmations.quitWithCommandQ || quitGate.press() {
            Modal.terminate()
        } else if let commander = commanderView, window.isVisible {
            commander.showHint("Press ⌘Q again to quit")
        } else {
            NSSound.beep()
        }
    }

    static let menuTitles: [CommandAction: String] = [
        .findFiles: "Find Files…", .synchronizeDirs: "Synchronize Directories…", .openTerminal: "Open Terminal Here", .openInFinder: "Open in Finder", .multiRename: "Multi-Rename Tool…", .packFiles: "Pack…", .unpackFiles: "Unpack…", .changeAttributes: "Change Attributes…",
        .ftpConnect: "FTP Connect…", .ftpNewConnection: "FTP New Connection…", .ftpDisconnect: "FTP Disconnect", .ftpTransfers: "Queue…",
        .sortByName: "Sort by Name", .sortByExtension: "Sort by Extension", .sortByDate: "Sort by Date/Time",
        .sortBySize: "Sort by Size", .sortUnsorted: "Unsorted", .reverseOrder: "Reverse Order",
        .showAllFiles: "All Files", .showPrograms: "Programs", .showCustomFilter: "Custom Filter…",
        .toggleHiddenFiles: "Hidden Files", .toggleFunctionKeyBar: "Function Key Buttons", .toggleCommandLine: "Command Line", .toggleFolderBrackets: "[Brackets] Around Folders",
        .openCommandBrowser: "Command Browser…", .showCommandHistory: "Command History",
        .quickFilter: "Quick Filter…", .refresh: "Refresh", .swapPanels: "Swap Panels",
        .selectByMask: "Select Group…", .deselectByMask: "Unselect Group…", .selectAll: "Select All", .deselectAll: "Unselect All",
        .invertSelection: "Invert Selection", .selectSameExtension: "Select All with Same Extension",
        .deselectSameExtension: "Unselect All with Same Extension", .restoreSelection: "Restore Selection",
        .showMarkedOnly: "Show Selected Only", .copyNames: "Copy Names to Clipboard",
        .copyPaths: "Copy Names with Path to Clipboard", .copyNamesWithDetails: "Copy Names with All Details to Clipboard",
        .copyPathsWithDetails: "Copy Names with Path and All Details to Clipboard",
        .compareByDate: "Compare Directories (Newer and Missing)", .compareBySize: "Compare Directories (Size and Missing)",
        .compareShowStatus: "Show Same and Different Files", .compareHideSame: "Select New, Hide Same Files",
    ]

    /// Commander menus show each item's current key (Options → Shortcuts may change it) as a real
    /// menu shortcut, so macOS draws and aligns it like any other. The shortcut exists only while
    /// the menu is open (removed in menuDidClose), so a closed menu never takes a key: keys keep
    /// going to the panels, text fields and the shortcut recorder exactly as before.
    public func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === NSApp.windowsMenu { updateWindowMenu(menu) }
        let keys = commanderView?.settings.keys ?? settings.settings.keys
        for item in menu.items { updateItemKeyEquivalent(item, keys: keys) }
    }

    private func updateWindowMenu(_ menu: NSMenu) {
        let hasTabs = commanderView?.hasMultipleTabs(in: commanderView?.model.activeSide ?? .left) ?? false
        let title = L10n.tr(hasTabs ? "Close Tab" : "Close Window")
        for item in menu.items where item.action == #selector(closeWindowOrTab(_:)) { item.title = title }
    }

    private func updateItemKeyEquivalent(_ item: NSMenuItem, keys: KeyBindings) {
        guard let raw = item.representedObject as? String, let action = CommandAction(rawValue: raw) else { return }
        item.title = L10n.tr(Self.menuTitles[action] ?? action.label)
        if let combo = keys.keys(for: action).first, let equivalent = Self.keyEquivalent(for: combo) {
            item.keyEquivalent = equivalent.key
            item.keyEquivalentModifierMask = equivalent.modifiers
        } else {
            item.keyEquivalent = ""
            item.keyEquivalentModifierMask = []
        }
    }

    public func menuWillOpen(_ menu: NSMenu) {
        menuNeedsUpdate(menu)
    }

    public func menuDidClose(_ menu: NSMenu) {
        for item in menu.items where item.representedObject is String {
            item.keyEquivalent = ""
            item.keyEquivalentModifierMask = []
        }
    }

    /// Key presses never consult these menus (and never trigger menuNeedsUpdate).
    public func menuHasKeyEquivalent(_ menu: NSMenu, for event: NSEvent, target: AutoreleasingUnsafeMutablePointer<AnyObject?>,
                                     action: UnsafeMutablePointer<Selector?>) -> Bool {
        false
    }

    /// The menu-shortcut form of a key (character plus modifiers), or nil when a menu cannot show it.
    static func keyEquivalent(for combo: KeyCombo) -> (key: String, modifiers: NSEvent.ModifierFlags)? {
        let mods = modifierFlags(from: combo.modifiers)
        func fn(_ code: Int) -> String { String(Character(UnicodeScalar(code)!)) }
        let special: [UInt16: String] = [
            KeyCode.returnKey: "\r", KeyCode.tab: "\t", KeyCode.space: " ", KeyCode.delete: "\u{8}", KeyCode.escape: "\u{1b}",
            KeyCode.forwardDelete: fn(NSDeleteFunctionKey), KeyCode.left: fn(NSLeftArrowFunctionKey), KeyCode.right: fn(NSRightArrowFunctionKey),
            KeyCode.up: fn(NSUpArrowFunctionKey), KeyCode.down: fn(NSDownArrowFunctionKey), KeyCode.home: fn(NSHomeFunctionKey),
            KeyCode.end: fn(NSEndFunctionKey), KeyCode.pageUp: fn(NSPageUpFunctionKey), KeyCode.pageDown: fn(NSPageDownFunctionKey),
            122: fn(NSF1FunctionKey), 120: fn(NSF2FunctionKey), 99: fn(NSF3FunctionKey), 118: fn(NSF4FunctionKey),
            96: fn(NSF5FunctionKey), 97: fn(NSF6FunctionKey), 98: fn(NSF7FunctionKey), 100: fn(NSF8FunctionKey),
            101: fn(NSF9FunctionKey), 109: fn(NSF10FunctionKey), 103: fn(NSF11FunctionKey), 111: fn(NSF12FunctionKey),
        ]
        if let key = special[combo.keyCode] { return (key, mods) }
        // Letters, digits and punctuation: their (unshifted) character.
        guard let name = KeyCode.names[combo.keyCode], name.count == 1 else { return nil }
        return (name.lowercased(), mods)
    }

    private static func modifierFlags(from modifiers: KeyCombo.Modifiers) -> NSEvent.ModifierFlags {
        let pairs: [(KeyCombo.Modifiers, NSEvent.ModifierFlags)] = [
            (.control, .control), (.option, .option), (.shift, .shift), (.command, .command),
        ]
        return pairs.reduce(into: []) { if modifiers.contains($1.0) { $0.insert($1.1) } }
    }

    /// Ticks for the active panel's sort, Show filter and the View toggles.
    private static let menuChecks: [CommandAction: (PanelModel, Settings) -> Bool] = [
        .sortByName: { p, _ in p.sortOrder.column == .name },
        .sortByExtension: { p, _ in p.sortOrder.column == .ext },
        .sortByDate: { p, _ in p.sortOrder.column == .date },
        .sortBySize: { p, _ in p.sortOrder.column == .size },
        .sortUnsorted: { p, _ in p.sortOrder.column == .unsorted },
        .reverseOrder: { p, _ in !p.sortOrder.ascending },
        .showAllFiles: { p, _ in p.showFilter == .all },
        .showPrograms: { p, _ in p.showFilter == .programs },
        .showCustomFilter: { p, _ in if case .mask = p.showFilter { return true }; return false },
        .toggleHiddenFiles: { _, s in s.display.showHiddenFiles },
        .toggleFunctionKeyBar: { _, s in s.display.showFunctionKeyBar },
        .toggleCommandLine: { _, s in s.commandLine.showCommandLine },
        .toggleFolderBrackets: { _, s in s.display.showFolderBrackets },
        .showMarkedOnly: { p, _ in p.showsMarkedOnly },
    ]

    public func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(installOrRemoveCommandLineTool) {
            item.title = L10n.tr(CommandLineToolDialogs.menuTitle(for: commandLineTool))
            return true
        }
        guard let raw = item.representedObject as? String, let action = CommandAction(rawValue: raw),
              let commander = commanderView else { return true }
        if let on = Self.isOn(action, in: commander) { item.state = on ? .on : .off }
        return true
    }

    /// Whether a menu item's switch is on now; nil for commands that are no switch (no tick).
    private static func isOn(_ action: CommandAction, in commander: CommanderView) -> Bool? {
        if action == .compareShowStatus { return commander.showsComparison }
        return menuChecks[action].map { $0(commander.activeView.model, commander.settings) }
    }

    @objc private func netCommand(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let action = CommandAction(rawValue: raw) else { return }
        showWindow()
        commanderView?.perform(action)
    }

    @objc func showAboutPanel() {
        AboutWindowController.shared.present()
    }

    @objc func installOrRemoveCommandLineTool() {
        CommandLineToolDialogs.run(commandLineTool)
    }

    @objc func showOptions() {
        optionsController.onOpenFTPManager = { [weak self] in
            self?.showWindow()
            self?.commanderView?.perform(.ftpConnect)
        }
        optionsController.onRunCommand = { [weak self] command in
            self?.showWindow()
            self?.commanderView?.commandLine.execute(command)
        }
        optionsController.onClearHistory = { [weak self] in
            if let history = self?.commanderView?.commandLine.history { history.clear() } else { CommandHistoryStore().clear() }
        }
        optionsController.present()
        if activatesApp { NSApp.activate(ignoringOtherApps: true) }
    }

    @objc private func settingsDidChange() {
        applySettings()
    }

    /// Options → Display: the app has a Dock icon (and its menu bar), or runs from the menu bar icon only.
    private func applyDockPolicy() {
        guard activatesApp,
              let policy = Self.dockPolicyChange(showDockIcon: settings.display.showDockIcon, current: NSApp.activationPolicy()) else { return }
        Modal.setActivationPolicy(policy)
    }

    /// The policy to switch to for the Dock icon setting; nil when the app already has it.
    static func dockPolicyChange(showDockIcon: Bool, current: NSApplication.ActivationPolicy) -> NSApplication.ActivationPolicy? {
        let policy: NSApplication.ActivationPolicy = showDockIcon ? .regular : .accessory
        return policy == current ? nil : policy
    }

    /// Shows or removes the floppy icon in the menu bar (Options → Display).
    private func updateStatusBarIcon() {
        if settings.display.showStatusBarIcon {
            guard statusBarController == nil else { return }
            let controller = StatusBarController()
            controller.onOpenWindow = { [weak self] in self?.showWindow() }
            controller.refreshMenu()
            statusBarController = controller
        } else {
            statusBarController?.cleanup()
            statusBarController = nil
        }
    }

    private func applySettings() {
        FTPOptions.current = settings.settings.ftp
        applyLanguage()
        applyDockPolicy()
        updateStatusBarIcon()
        commanderView?.settings = settings.settings
        // Every window (dialogs, alerts and menus too) follows the theme of the panels.
        AppWindows.apply(settings.theme)
    }

    @objc private func openWindowFromMenu() {
        showWindow()
    }

    private func buildSelectMenu() -> NSMenu {
        let selectMenu = NSMenu(title: "Select")
        selectMenu.delegate = self
        let selectGroups: [[CommandAction]] = [
            [.selectByMask, .deselectByMask, .selectAll, .deselectAll, .invertSelection],
            [.selectSameExtension, .deselectSameExtension, .restoreSelection, .showMarkedOnly],
            [.copyNames, .copyPaths, .copyNamesWithDetails, .copyPathsWithDetails],
            [.compareByDate, .compareBySize, .compareShowStatus, .compareHideSame],
        ]
        for (i, group) in selectGroups.enumerated() {
            if i > 0 { selectMenu.addItem(.separator()) }
            for action in group {
                let item = NSMenuItem(title: Self.menuTitles[action] ?? action.label, action: #selector(netCommand(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = action.rawValue
                selectMenu.addItem(item)
            }
        }
        return selectMenu
    }

    private func buildCommandsMenu() -> NSMenu {
        let commandsMenu = NSMenu(title: "Commands")
        commandsMenu.delegate = self
        for action in [CommandAction.findFiles, .synchronizeDirs, .multiRename, .changeAttributes, .packFiles, .unpackFiles, nil, .openTerminal, .openInFinder, .openCommandBrowser, .showCommandHistory, .swapPanels] {
            guard let action = action else { commandsMenu.addItem(.separator()); continue }
            let item = NSMenuItem(title: Self.menuTitles[action] ?? action.label, action: #selector(netCommand(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = action.rawValue
            commandsMenu.addItem(item)
        }
        return commandsMenu
    }

    private func buildNetMenu() -> NSMenu {
        let netMenu = NSMenu(title: "Net")
        netMenu.delegate = self
        for (title, action) in [("FTP Connect…", CommandAction.ftpConnect),
                                ("FTP New Connection…", .ftpNewConnection),
                                ("FTP Disconnect", .ftpDisconnect)] {
            let item = NSMenuItem(title: title, action: #selector(netCommand(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = action.rawValue
            netMenu.addItem(item)
            if action == .ftpDisconnect { netMenu.addItem(.separator()) }
        }
        return netMenu
    }

    private func makeCommanderView() -> CommanderView {
        let home = FileManager.default.homeDirectoryForCurrentUser
        // Both panels open where they were when the app was last used.
        let model = CommanderModel(
            left: PanelModel(directory: settings.lastFolder(.left) ?? home),
            right: PanelModel(directory: settings.lastFolder(.right) ?? URL(fileURLWithPath: "/"))
        )
        let commander = CommanderView(model: model)
        commander.settings = settings.settings
        commander.onSettingsChange = { [weak self] new in self?.settings.save(new) }
        NotificationCenter.default.addObserver(self, selector: #selector(settingsDidChange),
                                               name: SettingsStore.didChange, object: settings)
        commander.onOpenFile = Modal.open
        commander.onFolderChange = { [weak self] side, folder in self?.settings.rememberFolder(folder, side: side) }
        for side in [CommanderModel.Side.left, .right] { restoreTabsAndSort(of: side, in: commander) }
        commander.onTabsChange = { [weak self] side, tabs in self?.settings.saveTabs(tabs, side: side) }
        commander.splitRatio = settings.splitRatio
        commander.onSplitChange = { [weak self] ratio in self?.settings.splitRatio = ratio }
        return commander
    }

    /// A panel's saved tabs and sort order, and its sort order saved again whenever it changes.
    private func restoreTabsAndSort(of side: CommanderModel.Side, in commander: CommanderView) {
        let saved = settings.tabs(side)
        if !saved.paths.isEmpty {
            commander.restoreTabs(PanelTabs(saved: saved.paths, active: saved.active,
                                            fallback: commander.view(for: side).model.directory), side: side)
        }
        let panel = commander.view(for: side)
        panel.model.restoreSort(settings.sortOrder(side), visibleRows: panel.visibleRows)
        panel.model.onSortChange = { [weak self, weak panel] in
            if let order = panel?.model.sortOrder { self?.settings.saveSortOrder(order, side: side) }
        }
    }

    private func makeDebugTitlebarAccessory() -> NSTitlebarAccessoryViewController {
        let debugAccessory = NSTitlebarAccessoryViewController()
        debugAccessory.layoutAttribute = .trailing
        let accessoryStack = NSStackView()
        accessoryStack.orientation = .horizontal
        accessoryStack.spacing = 6
        let openAllBtn = NSButton(title: "🐞 Open All UI Debug Windows", target: UIGallery.shared, action: #selector(UIGallery.openAllWindows))
        openAllBtn.bezelStyle = .texturedRounded
        openAllBtn.controlSize = .small
        let closeAllBtn = NSButton(title: "✕ Close All", target: UIGallery.shared, action: #selector(UIGallery.closeAllGalleryWindows))
        closeAllBtn.bezelStyle = .texturedRounded
        closeAllBtn.controlSize = .small
        accessoryStack.addView(openAllBtn, in: .trailing)
        accessoryStack.addView(closeAllBtn, in: .trailing)
        debugAccessory.view = accessoryStack
        return debugAccessory
    }

    private func createWindow() -> NSWindow {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = AppConfig.appName
        // Closing only hides it: the app keeps this window and shows it again from the Dock.
        // (Released on close, the Dock icon would bring back a freed window and crash.)
        win.isReleasedWhenClosed = false
        win.minSize = NSSize(width: 640, height: 320)
        AppWindows.apply(settings.theme)
        AppWindows.mainWindow = win
        AppWindows.style(win)
        win.center()
        if !windowAutosaveName.isEmpty { win.setFrameAutosaveName(windowAutosaveName) }

        // Titlebar button accessory for instant UI debugging
        win.addTitlebarAccessoryViewController(makeDebugTitlebarAccessory())

        let commander = makeCommanderView()
        self.commanderView = commander

        win.contentView = commander
        win.initialFirstResponder = commander
        win.makeFirstResponder(commander)
        win.delegate = self
        return win
    }

    /// Finder's "Open With → ClassicCommander" (and files dropped on the Dock icon): shown in the
    /// panel chosen in Options → Operation.
    public func application(_ sender: NSApplication, open urls: [URL]) {
        showWindow()
        commanderView?.show(urls, in: settings.operation.finderOpensIn == .left ? .left : .right)
    }

    /// Finder context menu / Quick Actions / Services: "Open in ClassicCommander".
    @objc public func openInClassicCommander(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls: [URL] = (pboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL]) ?? []
        guard !urls.isEmpty else { return }
        showWindow()
        commanderView?.show(urls, in: settings.operation.finderOpensIn == .left ? .left : .right)
    }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    public func applicationWillTerminate(_ notification: Notification) {
        CommandProcessRunner.terminateAll()
    }
}

extension AppDelegate: NSWindowDelegate {
    /// Panels are not watched for changes yet; re-read them whenever the window comes back to the front.
    public func windowDidBecomeKey(_ notification: Notification) {
        commanderView?.reloadPanels()
    }
}
