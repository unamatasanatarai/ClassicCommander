import AppKit
import UniformTypeIdentifiers

/// Configuration → Options, modelled on Total Commander's Options dialog: a page list on the left,
/// the selected page on the right, Apply / Cancel / OK at the bottom.
/// Pages: General, Panels, Selection & Mouse, Quick Search, Operations, Appearance and Shortcuts.
/// Changes apply live: each edit is saved at once and shows in the main window. OK (or closing the
/// window) keeps them; Apply keeps them and stays open; Cancel restores the settings from when the
/// dialog was opened, or from the last Apply.
public final class OptionsWindowController: NSWindowController, NSWindowDelegate {
    private let store: SettingsStore
    /// The settings being edited. Every change is saved straight away (live), except while
    /// the dialog itself is loading them.
    private(set) var working: Settings {
        didSet {
            guard isLive && working != oldValue else { return }
            // Quick locations are saved from the panels, also while this dialog is open: keep
            // the latest list unless this change is to the list itself (an import).
            var new = working
            if new.quickLocations == oldValue.quickLocations { new.quickLocations = store.settings.quickLocations }
            store.save(new)
            updateApplyButton()
        }
    }
    private var isLive = false
    /// What Cancel goes back to: the settings from when the dialog opened, or from the last Apply.
    private(set) var original: Settings {
        didSet { updateApplyButton() }
    }
    /// Keeps the changes made so far: Cancel no longer undoes them.
    private(set) lazy var applyButton = button("Apply", action: #selector(applyPressed), key: "")

    private var wells: [ThemeSlot: NSColorWell] = [:]
    private let presetPopup: NSPopUpButton = {
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        popup.identifier = Translator.keepAsIs   // scheme names, the user's own among them
        return popup
    }()
    /// "Schemes ▾": save as, rename, delete, import, export.
    private(set) lazy var schemesButton = button("Schemes…", action: #selector(schemesPressed(_:)), key: "")
    private let previewActive: PanelView
    private let previewInactive: PanelView
    private let previewPair: PreviewPair
    private let previewInput = NSTextField(string: "Sample input")
    private let previewCheckbox = NSButton(checkboxWithTitle: "Option", target: nil, action: nil)
    private let previewCancelButton = NSButton(title: "Cancel", target: nil, action: nil)
    private let previewApplyButton = NSButton(title: "Save", target: nil, action: nil)
    private let bracketsCheckbox = NSButton(checkboxWithTitle: "Show square brackets around folder names",
                                            target: nil, action: nil)
    private let functionBarCheckbox = NSButton(checkboxWithTitle: "Show function key buttons (Copy, Move, NewFolder, Delete)",
                                               target: nil, action: nil)
    /// "Show \(app) in:" Dock and menu bar / Dock only / Menu bar only.
    var presenceRadios: [NSButton] = []
    let hiddenFilesCheckbox = NSButton(checkboxWithTitle: "Show hidden files", target: nil, action: nil)
    private let hiddenFilesHint = NSTextField(wrappingLabelWithString: "")
    /// Sizes in the Copy / Move dialogs and the queue: bytes or readable.
    let sizeBytesCheckbox = NSButton(checkboxWithTitle: "Show exact byte counts in copy dialogs and the queue", target: nil, action: nil)
    /// The tab bar: always or only with two or more tabs.
    let tabBarAlwaysCheckbox = NSButton(checkboxWithTitle: "Always show the tab bar, even with one tab", target: nil, action: nil)
    private let tabBarHint = NSTextField(wrappingLabelWithString: "")
    private let sizeCheckbox = NSButton(checkboxWithTitle: "Space calculates the size of folders",
                                        target: nil, action: nil)
    /// Transfers at the same time: total, uploads, downloads (0 = the total), local copies.
    let transferFields = [NSTextField(), NSTextField(), NSTextField(), NSTextField()]
    /// "Open terminal here": which app, and its arguments ({dir} = the folder).
    let terminalPopup = NSPopUpButton()
    let terminalArgumentsField = NSTextField()
    let editorPopup = NSPopUpButton()
    private let terminalHint = NSTextField(wrappingLabelWithString: "")
    private let editorHint = NSTextField(wrappingLabelWithString: "")
    private let spaceSelectionHeading = NSTextField(labelWithString: "")
    private let ftpConnectionInfo = NSTextField(wrappingLabelWithString: "")
    private var openFTPManagerButton: NSButton?
    private let transferSteppers = [NSStepper(), NSStepper(), NSStepper(), NSStepper()]
    private let moveDownCheckbox = NSButton(checkboxWithTitle: "Space moves the cursor down after selecting",
                                            target: nil, action: nil)
    /// Select group / same extension / Compare directories: also hide what they didn't select.
    let hideOthersCheckbox = NSButton(checkboxWithTitle: "Hide the files that were not selected",
                                      target: nil, action: nil)
    /// + / − also select folders (off: files only).
    let maskFoldersCheckbox = NSButton(checkboxWithTitle: "Select / deselect by mask includes folders", target: nil, action: nil)
    /// ⇧6 preselects the extension too.
    let renameExtensionCheckbox = NSButton(checkboxWithTitle: "Rename preselects the extension too",
                                           target: nil, action: nil)
    private let renameHint = NSTextField(wrappingLabelWithString: "")
    /// Long right-click: seconds until the context menu opens.
    let holdField = NSTextField()
    let barDelayField = NSTextField()
    /// Refresh automatically: off, on create/delete/rename, or on every change.
    var autoRefreshRadios: [NSButton] = []
    /// Finder's "Open With → ClassicCommander": left or right panel.
    let finderPanelControl = NSSegmentedControl(labels: FinderPanel.allCases.map(\.label), trackingMode: .selectOne, target: nil, action: nil)
    private let holdStepper = NSStepper()
    let shortcutsPage = ShortcutsPage()
    private lazy var commandLinePage = CommandLineOptionsPage(options: working.commandLine)
    private var commandBrowser: CommandBrowserWindowController?
    private var quickSearchRadios: [NSButton] = []
    private let filterByDefaultCheckbox = NSButton(checkboxWithTitle: "Filter files by default (hide non-matching names)",
                                                   target: nil, action: nil)
    private let pageList = OptionsPageList(pages: ["General", "Panels", "Formats", "Selection & Mouse", "Quick Search", "Operations",
                                                   "Confirmations", "FTP", "Appearance", "Shortcuts", "Command Line"])
    /// Options → Formats, → Confirmations and → FTP (their controls live in `OptionsPages`).
    private(set) lazy var formatsPage = FormatsOptionsPage(formats: working.display.formats)
    private(set) lazy var confirmationsPage = ConfirmationsOptionsPage(options: working.operation.confirmations)
    private(set) lazy var ftpPage = FTPOptionsPage(options: working.ftp)
    /// General → Language: English or Polski.
    let languagePopup = NSPopUpButton()
    public var onOpenFTPManager: (() -> Void)?
    /// Runs a command in the main window's command line (the Command Browser's Run / Test).
    public var onRunCommand: ((String) -> Void)?
    public var onClearHistory: (() -> Void)?
    /// Searches every setting: the page list keeps the pages that mention it, matches are highlighted.
    let searchField = NSSearchField()
    private let noMatchLabel = NSTextField(wrappingLabelWithString: "No setting matches.")
    /// Controls highlighted by the current search.
    private(set) var highlighted: [NSView] = []
    private var pages: [NSView] = []
    private static let customTitle = "Custom"

    public init(store: SettingsStore) {
        self.store = store
        working = store.settings
        original = store.settings
        previewActive = PanelView(model: Self.previewModel(cursor: 4, marked: ["header.jpg"]))
        previewInactive = PanelView(model: Self.previewModel(cursor: 2, marked: ["menu.html"]))
        previewPair = PreviewPair(active: previewActive, inactive: previewInactive)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 740, height: 600),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: true
        )
        window.minSize = NSSize(width: 680, height: 560)
        window.title = AppWindows.title("Options")
        AppWindows.style(window)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        window.contentView = buildContent()
        window.initialFirstResponder = searchField
        window.center()
        sync()
        isLive = true
        // Settings changed elsewhere (View menu toggles) show up here and are not overwritten.
        NotificationCenter.default.addObserver(self, selector: #selector(storeChanged), name: SettingsStore.didChange, object: store)
    }

    @objc private func storeChanged() {
        guard store.settings != working else { return }
        isLive = false
        working = store.settings
        isLive = true
        sync()
        updateApplyButton()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Opens the dialog on the currently saved settings, on the page used last.
    public func present() {
        isLive = false
        working = store.settings
        original = store.settings
        isLive = true
        sync()
        if let window = window { AppWindows.place(window) }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(searchField)
        searchField.selectText(nil)
    }

    // MARK: Building the UI

    private func buildContent() -> NSView {
        let root = NSView()

        let sidebar = pageList
        pages = [buildGeneralPage(), buildPanelsPage(), formatsPage, buildSelectionPage(), buildQuickSearchPage(), buildOperationsPage(),
                 confirmationsPage, ftpPage, buildColorPage(), shortcutsPage, commandLinePage]
        formatsPage.onChange = { [weak self] formats in
            guard let self = self else { return }
            self.working.display.formats = formats
            self.previewActive.needsDisplay = true
            self.previewInactive.needsDisplay = true
        }
        confirmationsPage.onChange = { [weak self] options in self?.working.operation.confirmations = options }
        ftpPage.onChange = { [weak self] options in self?.working.ftp = options }
        commandLinePage.onChange = { [weak self] opts in
            self?.working.commandLine = opts
        }
        commandLinePage.onOpenCommandBrowser = { [weak self] in self?.openCommandBrowser() }
        commandLinePage.onClearHistory = { [weak self] in self?.clearHistory() }
        searchField.placeholderString = "Search settings"
        searchField.sendsSearchStringImmediately = true
        searchField.target = self
        searchField.action = #selector(searchChanged)
        noMatchLabel.textColor = .secondaryLabelColor
        noMatchLabel.isHidden = true
        for v in [searchField, noMatchLabel] {
            v.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(v)
        }
        shortcutsPage.onChange = { [weak self] keys in
            self?.working.keys = keys
            self?.previewPair.functionBar.keys = keys
            self?.syncShortcutHints()
        }
        sidebar.onSelect = { [weak self] index in self?.showPage(index) }

        let ok = button("OK", action: #selector(okPressed), key: "\r")
        let cancel = button("Cancel", action: #selector(cancelPressed), key: "\u{1b}")
        let buttons = NSStackView(views: [applyButton, cancel, ok])
        updateApplyButton()
        let exportButton = button("Export…", action: #selector(exportPressed), key: "")
        let importButton = button("Import…", action: #selector(importPressed), key: "")
        let fileButtons = NSStackView(views: [exportButton, importButton])
        fileButtons.spacing = AppWindows.Layout.controlSpacing
        fileButtons.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(fileButtons)
        let m = AppWindows.Layout.margin
        NSLayoutConstraint.activate([
            fileButtons.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: m),
            fileButtons.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -m),
        ])
        buttons.spacing = AppWindows.Layout.controlSpacing

        let footerSeparator = NSBox()
        footerSeparator.boxType = .separator
        footerSeparator.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(footerSeparator)

        for v in [sidebar, buttons] + pages {
            v.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(v)
        }
        for page in pages {
            // Settings pages keep their natural height; the Shortcuts table fills the space down to the footer.
            let bottomGap = -AppWindows.Layout.sectionSpacing
            let bottom = page === shortcutsPage
                ? page.bottomAnchor.constraint(equalTo: footerSeparator.topAnchor, constant: bottomGap)
                : page.bottomAnchor.constraint(lessThanOrEqualTo: footerSeparator.topAnchor, constant: bottomGap)
            NSLayoutConstraint.activate([
                page.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: m),
                page.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -m),
                page.topAnchor.constraint(equalTo: root.topAnchor, constant: m),
                bottom,
            ])
        }
        showPage(0)
        NSLayoutConstraint.activate([
            searchField.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: m),
            searchField.topAnchor.constraint(equalTo: root.topAnchor, constant: m),
            searchField.widthAnchor.constraint(equalTo: sidebar.widthAnchor),
            noMatchLabel.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 8),
            noMatchLabel.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -8),
            noMatchLabel.topAnchor.constraint(equalTo: sidebar.topAnchor, constant: 8),
            sidebar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: m),
            sidebar.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: AppWindows.Layout.controlSpacing),
            sidebar.widthAnchor.constraint(equalToConstant: 150),
            sidebar.bottomAnchor.constraint(equalTo: footerSeparator.topAnchor, constant: -AppWindows.Layout.sectionSpacing),

            footerSeparator.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            footerSeparator.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            footerSeparator.bottomAnchor.constraint(equalTo: buttons.topAnchor, constant: -AppWindows.Layout.sectionSpacing),

            buttons.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -m),
            buttons.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -m),
            ok.widthAnchor.constraint(greaterThanOrEqualToConstant: AppWindows.Layout.buttonMinWidth),
            cancel.widthAnchor.constraint(equalTo: ok.widthAnchor),
            applyButton.widthAnchor.constraint(equalTo: ok.widthAnchor),
        ])
        return root
    }

    /// The Command Browser edits this dialog's copy of the user commands (OK keeps, Cancel undoes).
    func openCommandBrowser() {
        if commandBrowser == nil {
            commandBrowser = CommandBrowserWindowController(
                commands: working.commandLine.userCommands,
                onCommandsChange: { [weak self] commands in self?.setUserCommands(commands) },
                onExecuteCommand: { [weak self] cmd in self?.onRunCommand?(cmd) })
        }
        commandBrowser?.present(commands: working.commandLine.userCommands)
    }

    /// Clear history: the main window's history when there is one (it would save its copy back).
    func clearHistory() {
        if let clear = onClearHistory { clear() } else { CommandHistoryStore().clear() }
    }

    private func setUserCommands(_ commands: [UserDefinedCommand]) {
        working.commandLine.userCommands = commands
        commandLinePage.options = working.commandLine
    }

    /// Shows one page and hides the others; also used by the page list.
    func showPage(_ index: Int) {
        for (i, page) in pages.enumerated() {
            page.isHidden = i != index
        }
        pageList.select(index)
    }

    public func pageIndex(for title: String) -> Int? {
        pageList.pages.firstIndex(of: title)
    }

    // MARK: Search

    /// Texts of a control a search can match (labels, checkbox and button titles, menu choices).
    static func searchableText(of view: NSView) -> String? {
        switch view {
        case let popup as NSPopUpButton: return popup.itemTitles.joined(separator: " ")
        case let seg as NSSegmentedControl: return (0..<seg.segmentCount).compactMap { seg.label(forSegment: $0) }.joined(separator: " ")
        case let button as NSButton: return button.title
        case let field as NSTextField where !field.isEditable: return field.stringValue
        default: return nil
        }
    }

    /// Every view below `root` (depth first).
    static func allViews(in root: NSView) -> [NSView] { [root] + root.subviews.flatMap(allViews) }

    /// All words of the query appear in the text (any case).
    static func matches(_ text: String, _ words: [String]) -> Bool {
        let t = text.lowercased()
        return words.allSatisfy { t.contains($0) }
    }

    /// Filters the page list to pages with a match, highlights the matching settings, and passes
    /// the search to the Shortcuts page (commands and keys).
    @objc func searchChanged() {
        for view in highlighted { view.layer?.backgroundColor = nil }
        highlighted = []
        let words = searchField.stringValue.lowercased().split(separator: " ").map(String.init)
        shortcutsPage.filterField.stringValue = words.isEmpty ? "" : searchField.stringValue
        shortcutsPage.filterChanged()
        guard !words.isEmpty else {
            pageList.show(Array(pages.indices))
            noMatchLabel.isHidden = true
            return
        }
        let found = pages.indices.filter { highlightMatches(on: pages[$0], words: words) }
        pageList.show(found)
        noMatchLabel.isHidden = !found.isEmpty
        if let first = found.first, !found.contains(where: { !pages[$0].isHidden }) { showPage(first) }
    }

    private func highlightMatches(on page: NSView, words: [String]) -> Bool {
        let hits = Self.allViews(in: page).filter { Self.searchableText(of: $0).map { Self.matches($0, words) } ?? false }
        let commandHit = page === shortcutsPage && !shortcutsPage.actions.isEmpty
        for view in hits where page !== shortcutsPage {
            view.wantsLayer = true
            view.layer?.backgroundColor = NSColor.systemYellow.withAlphaComponent(0.35).cgColor
            highlighted.append(view)
        }
        return !hits.isEmpty || commandHit
    }

    var visiblePageTitle: String? {
        pages.firstIndex { !$0.isHidden }.map { pageList.pages[$0] }
    }

    // MARK: Page layout helpers

    /// A page: bold title, then sections (each a header and its controls) with space between them.
    private static func page(_ title: String, sections: [[NSView]]) -> NSStackView {
        let heading = NSTextField(labelWithString: title)
        heading.font = .boldSystemFont(ofSize: 15)
        let groups = sections.map { views -> NSStackView in
            let group = NSStackView(views: views)
            group.orientation = .vertical
            group.alignment = .leading
            group.spacing = 6
            return group
        }
        let stack = NSStackView(views: [heading] + groups)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 18
        stack.setCustomSpacing(AppWindows.Layout.sectionSpacing, after: heading)
        return stack
    }

    /// A section header inside a page.
    private static func sectionHeader(_ text: String = "") -> NSTextField {
        let label = NSTextField(labelWithString: text)
        styleSectionHeader(label)
        return label
    }

    private static func styleSectionHeader(_ label: NSTextField) {
        label.font = .systemFont(ofSize: 13, weight: .semibold)
    }

    /// Small grey explanation under a control.
    private static func hint(_ text: String = "", label: NSTextField? = nil) -> NSTextField {
        let hint = label ?? NSTextField(wrappingLabelWithString: text)
        hint.textColor = .secondaryLabelColor
        hint.font = .systemFont(ofSize: 11)
        hint.preferredMaxLayoutWidth = 480
        return hint
    }

    /// A checkbox with its hint lined up under the checkbox title.
    private static func checkbox(_ box: NSButton, hint text: NSTextField) -> NSStackView {
        let hintRow = NSStackView(views: [hint(label: text)])
        hintRow.edgeInsets = NSEdgeInsets(top: 0, left: 20, bottom: 0, right: 0)
        let stack = NSStackView(views: [box, hintRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 1
        return stack
    }

    private static func radios(_ buttons: [NSButton]) -> NSStackView {
        let group = NSStackView(views: buttons)
        group.orientation = .vertical
        group.alignment = .leading
        group.spacing = 4
        return group
    }

    private func makeRadios(_ labels: [String], action: Selector) -> [NSButton] {
        labels.enumerated().map { i, label in
            let r = NSButton(radioButtonWithTitle: label, target: self, action: action)
            r.tag = i
            return r
        }
    }

    // MARK: Pages

    /// How the app fits into macOS: Dock / menu bar, Finder, the terminal and editor it opens.
    private func buildGeneralPage() -> NSView {
        presenceRadios = makeRadios(AppPresence.allCases.map(\.label), action: #selector(presenceChosen(_:)))
        let presenceHint = Self.hint("Menu bar only hides the Dock icon; click the menu bar icon to bring the window back.")

        finderPanelControl.target = self
        finderPanelControl.action = #selector(finderPanelChosen)
        let finderRow = NSStackView(views: [NSTextField(labelWithString: "Open With → \(AppConfig.appName) opens in:"), finderPanelControl])
        finderRow.spacing = 8

        terminalPopup.target = self
        terminalPopup.action = #selector(terminalChosen)
        terminalArgumentsField.placeholderString = "empty: open the folder with the app"
        terminalArgumentsField.target = self
        terminalArgumentsField.action = #selector(terminalArgumentsChanged)
        terminalArgumentsField.widthAnchor.constraint(equalToConstant: 260).isActive = true
        editorPopup.target = self
        editorPopup.action = #selector(editorChosen)
        let appsGrid = NSGridView(views: [
            [NSTextField(labelWithString: "Terminal:"), terminalPopup],
            [NSTextField(labelWithString: "Arguments:"), terminalArgumentsField],
            [NSGridCell.emptyContentView, Self.hint(label: terminalHint)],
            [NSTextField(labelWithString: "Editor:"), editorPopup],
            [NSGridCell.emptyContentView, Self.hint(label: editorHint)],
        ])
        appsGrid.column(at: 0).xPlacement = .trailing
        appsGrid.rowSpacing = 6
        appsGrid.row(at: 3).topPadding = 8

        languagePopup.addItems(withTitles: AppLanguage.allCases.map(\.label))
        languagePopup.target = self
        languagePopup.action = #selector(languageChosen)
        let languageRow = NSStackView(views: [NSTextField(labelWithString: "Language of menus and dialogs:"), languagePopup])
        languageRow.spacing = 8

        return Self.page("General", sections: [
            [Self.sectionHeader("Language"), languageRow,
             Self.hint("Menus, Options and the common dialogs switch at once; some longer texts are still English.")],
            [Self.sectionHeader("Show \(AppConfig.appName) in"), Self.radios(presenceRadios), presenceHint],
            [Self.sectionHeader("Finder"), finderRow],
            [Self.sectionHeader("External Apps"), appsGrid],
        ])
    }

    /// What a file list shows and how it updates.
    private func buildPanelsPage() -> NSView {
        for box in [bracketsCheckbox, functionBarCheckbox, hiddenFilesCheckbox, sizeBytesCheckbox, tabBarAlwaysCheckbox] {
            box.target = self
            box.action = #selector(displayToggled)
        }
        autoRefreshRadios = makeRadios(AutoRefresh.allCases.map(\.label), action: #selector(autoRefreshChosen(_:)))
        return Self.page("Panels", sections: [
            [Self.sectionHeader("Files"), Self.checkbox(hiddenFilesCheckbox, hint: hiddenFilesHint), bracketsCheckbox],
            [Self.sectionHeader("Layout"), Self.checkbox(tabBarAlwaysCheckbox, hint: tabBarHint), functionBarCheckbox],
            [Self.sectionHeader("Refresh Automatically"), Self.radios(autoRefreshRadios)],
        ])
    }

    /// Space, select-by-mask and the right mouse button.
    private func buildSelectionPage() -> NSView {
        for box in [sizeCheckbox, moveDownCheckbox, hideOthersCheckbox, maskFoldersCheckbox, renameExtensionCheckbox] {
            box.target = self
            box.action = #selector(operationToggled)
        }
        Self.styleSectionHeader(spaceSelectionHeading)

        let holdFormatter = NumberFormatter()
        holdFormatter.minimum = NSNumber(value: OperationOptions.contextMenuHoldRange.lowerBound)
        holdFormatter.maximum = NSNumber(value: OperationOptions.contextMenuHoldRange.upperBound)
        holdFormatter.maximumFractionDigits = 1
        holdFormatter.minimumFractionDigits = 0
        holdField.formatter = holdFormatter
        holdField.alignment = .right
        holdField.widthAnchor.constraint(equalToConstant: 44).isActive = true
        holdStepper.minValue = OperationOptions.contextMenuHoldRange.lowerBound
        holdStepper.maxValue = OperationOptions.contextMenuHoldRange.upperBound
        holdStepper.increment = 0.5
        holdStepper.valueWraps = false
        for control in [holdField, holdStepper] as [NSControl] {
            control.target = self
            control.action = #selector(holdChanged(_:))
        }
        let holdRow = NSStackView(views: [NSTextField(labelWithString: "Hold the right mouse button"), holdField, holdStepper,
                                          NSTextField(labelWithString: "seconds for the context menu")])
        holdRow.spacing = 6
        let delayFormatter = NumberFormatter()
        delayFormatter.minimum = 0
        delayFormatter.maximumFractionDigits = 0
        delayFormatter.allowsFloats = false
        barDelayField.formatter = delayFormatter
        barDelayField.alignment = .right
        barDelayField.widthAnchor.constraint(equalToConstant: 60).isActive = true
        barDelayField.target = self
        barDelayField.action = #selector(barDelayChanged)
        let barDelayRow = NSStackView(views: [NSTextField(labelWithString: "Show the hold bar after"), barDelayField,
                                              NSTextField(labelWithString: "ms (0: at once)")])
        barDelayRow.spacing = 6

        return Self.page("Selection & Mouse", sections: [
            [spaceSelectionHeading, sizeCheckbox, moveDownCheckbox],
            [Self.sectionHeader("Select by Mask"),
             Self.checkbox(maskFoldersCheckbox, hint: NSTextField(wrappingLabelWithString: "Off: only files are selected.")),
             Self.checkbox(hideOthersCheckbox, hint: NSTextField(wrappingLabelWithString: "Also after Select same extension and Compare directories; Esc shows them again."))],
            [Self.sectionHeader("Mouse"), holdRow, barDelayRow],
        ])
    }

    private func buildQuickSearchPage() -> NSView {
        quickSearchRadios = makeRadios(QuickSearchOptions.Activation.allCases.map(\.label), action: #selector(quickSearchRadioChanged(_:)))
        filterByDefaultCheckbox.target = self
        filterByDefaultCheckbox.action = #selector(quickSearchChanged)
        let help = NSTextField(wrappingLabelWithString: """
            Typing searches for files matching the typed text (* and ? are wildcards).
            When filtering, only matching names stay visible (Esc clears the filter).
            In the box: ↓ or ⌃↩ next match, ↑ previous, ↩ open / keep filter, Esc close.
            ⌃S in the box switches between filter and jump mode.
            With “Letters alone”, keys that have a shortcut (h j k l, 5–8 …) keep their shortcut.
            """)
        help.textColor = .secondaryLabelColor
        help.preferredMaxLayoutWidth = 480
        return Self.page("Quick Search", sections: [
            [Self.sectionHeader("Start Quick Search With"), Self.radios(quickSearchRadios)],
            [Self.sectionHeader("Matching"), filterByDefaultCheckbox, help],
        ])
    }

    /// Copy, move, rename and how many transfers run at once (local and FTP / SFTP).
    private func buildOperationsPage() -> NSView {
        let localRow = NSStackView(views: [NSTextField(labelWithString: "Local copies at once:"), makeTransferControl(3)])
        localRow.spacing = 10
        let localHint = Self.hint("1 = one after another. Local copies also count toward the total below.")

        var rows: [[NSView]] = []
        for (i, name) in ["Total open transfers:", "Max uploads:", "Max downloads:"].enumerated() {
            let rowLabel = NSTextField(labelWithString: name)
            rowLabel.setContentHuggingPriority(.required, for: .horizontal)
            rows.append([rowLabel, makeTransferControl(i)])
        }
        let grid = NSGridView(views: rows)
        grid.column(at: 0).xPlacement = .trailing
        // As wide as the widest label: the hugging grid otherwise cut "Total open transfers:" short.
        grid.column(at: 0).width = ceil(rows.map { $0[0].intrinsicContentSize.width }.max() ?? 0)
        grid.column(at: 1).xPlacement = .leading
        grid.rowSpacing = AppWindows.Layout.controlSpacing
        grid.columnSpacing = 10
        grid.setContentHuggingPriority(.required, for: .horizontal)
        let transfersHint = Self.hint("0 uploads or downloads = up to the total. Applies to files that start next.")

        _ = Self.hint(label: ftpConnectionInfo)
        let openManagerButton = button("Open FTP Connection Manager…", action: #selector(openFTPManagerPressed), key: "")
        openFTPManagerButton = openManagerButton

        return Self.page("Operations", sections: [
            [Self.sectionHeader("Copy & Move"),
             Self.checkbox(sizeBytesCheckbox, hint: NSTextField(wrappingLabelWithString: "Off: readable sizes, e.g. 1,9 MB.")),
             localRow, localHint],
            [Self.sectionHeader("Rename"), Self.checkbox(renameExtensionCheckbox, hint: renameHint)],
            [Self.sectionHeader("FTP & SFTP Transfers"), grid, transfersHint, ftpConnectionInfo, openManagerButton],
        ])
    }

    /// Field + stepper for transfer limit `i` (0 total, 1 uploads, 2 downloads, 3 local copies).
    private func makeTransferControl(_ i: Int) -> NSStackView {
        let field = transferFields[i], stepper = transferSteppers[i]
        let minimum = Self.transferMinimum(i)
        field.alignment = .right
        field.widthAnchor.constraint(equalToConstant: 48).isActive = true
        let formatter = NumberFormatter()
        formatter.minimum = NSNumber(value: minimum)
        formatter.maximum = 32
        formatter.allowsFloats = false
        field.formatter = formatter
        field.target = self
        field.action = #selector(transfersChanged(_:))
        stepper.minValue = Double(minimum)
        stepper.maxValue = 32
        stepper.increment = 1
        stepper.valueWraps = false
        stepper.target = self
        stepper.action = #selector(transfersChanged(_:))
        let pair = NSStackView(views: [field, stepper])
        pair.spacing = 4
        return pair
    }

    /// Total and local copies need at least 1; 0 uploads / downloads means "up to the total".
    private static func transferMinimum(_ i: Int) -> Int { i == 1 || i == 2 ? 0 : 1 }

    @objc func quickSearchRadioChanged(_ sender: NSButton) {
        for (i, r) in quickSearchRadios.enumerated() { r.state = i == sender.tag ? .on : .off }
        working.quickSearch.activation = QuickSearchOptions.Activation.allCases[sender.tag]
        working.quickSearch.filterByDefault = filterByDefaultCheckbox.state == .on
    }

    @objc func quickSearchChanged() {
        if let idx = quickSearchRadios.firstIndex(where: { $0.state == .on }) {
            working.quickSearch.activation = QuickSearchOptions.Activation.allCases[idx]
        }
        working.quickSearch.filterByDefault = filterByDefaultCheckbox.state == .on
    }

    @objc func openFTPManagerPressed() {
        if let onOpenFTPManager = onOpenFTPManager {
            onOpenFTPManager()
        } else {
            (NSApp.delegate as? AppDelegate)?.showWindow()
            (NSApp.delegate as? AppDelegate)?.commanderView?.perform(.ftpConnect)
        }
    }

    private func buildColorPage() -> NSView {
        let title = NSTextField(labelWithString: "Appearance")
        title.font = .boldSystemFont(ofSize: 15)

        presetPopup.target = self
        presetPopup.action = #selector(presetChosen)
        let presetRow = NSStackView(views: [NSTextField(labelWithString: "Scheme:"), presetPopup, schemesButton])
        presetRow.spacing = 8

        // Two label/well pairs per row.
        let grid = buildColorWellGrid()

        let previewLabel = Self.sectionHeader("Preview")
        let preview = previewPair
        preview.translatesAutoresizingMaskIntoConstraints = false
        preview.heightAnchor.constraint(equalToConstant: PreviewPair.preferredHeight).isActive = true

        previewInput.isEditable = false
        previewInput.isSelectable = false
        previewInput.wantsLayer = true
        previewInput.layer?.borderWidth = 1.5
        previewInput.widthAnchor.constraint(equalToConstant: 140).isActive = true
        previewCheckbox.state = .on
        previewCheckbox.refusesFirstResponder = true
        for b in [previewCancelButton, previewApplyButton] {
            b.bezelStyle = .rounded
            b.refusesFirstResponder = true
            b.widthAnchor.constraint(greaterThanOrEqualToConstant: 76).isActive = true
        }
        let controlsPreview = NSStackView(views: [previewInput, previewCheckbox, NSView(), previewCancelButton, previewApplyButton])
        controlsPreview.spacing = 10
        controlsPreview.alignment = .centerY

        let stack = NSStackView(views: [title, presetRow, grid, previewLabel, preview, controlsPreview])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.setCustomSpacing(8, after: grid)
        stack.setCustomSpacing(4, after: previewLabel)
        preview.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        controlsPreview.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return stack
    }

    private func button(_ title: String, action: Selector, key: String) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.bezelStyle = .rounded
        b.keyEquivalent = key
        return b
    }

    // MARK: State

    /// Pushes `working` into the wells, the preset menu and the preview.
    private func sync() {
        syncDisplayAndOperation()
        syncThemeAndPreview()
    }

    private func syncDisplayAndOperation() {
        let checkboxes: [(NSButton, Bool)] = [
            (bracketsCheckbox, working.display.showFolderBrackets),
            (functionBarCheckbox, working.display.showFunctionKeyBar),
            (hiddenFilesCheckbox, working.display.showHiddenFiles),
            (sizeBytesCheckbox, working.display.sizeFormat == .bytes),
            (tabBarAlwaysCheckbox, working.display.tabBar == .always),
            (filterByDefaultCheckbox, working.quickSearch.filterByDefault),
            (sizeCheckbox, working.operation.spaceCalculatesFolderSize),
            (moveDownCheckbox, working.operation.spaceMovesCursorDown),
            (hideOthersCheckbox, working.operation.selectionHidesOthers),
            (maskFoldersCheckbox, working.operation.maskSelectsFolders),
            (renameExtensionCheckbox, working.operation.renameSelectsExtension),
        ]
        for (box, on) in checkboxes { box.state = on ? .on : .off }
        Self.selectRadio(presenceRadios, at: AppPresence.allCases.firstIndex(of: working.display.presence) ?? 0)
        languagePopup.selectItem(at: AppLanguage.allCases.firstIndex(of: working.display.language) ?? 0)
        formatsPage.formats = working.display.formats
        confirmationsPage.options = working.operation.confirmations
        ftpPage.options = working.ftp
        syncOperationControls()
        shortcutsPage.bindings = working.keys
    }

    private func syncOperationControls() {
        Self.selectRadio(quickSearchRadios, at: QuickSearchOptions.Activation.allCases.firstIndex(of: working.quickSearch.activation) ?? 0)
        holdField.doubleValue = working.operation.contextMenuHold
        holdStepper.doubleValue = working.operation.contextMenuHold
        barDelayField.integerValue = working.operation.contextMenuBarDelay
        finderPanelControl.selectedSegment = FinderPanel.allCases.firstIndex(of: working.operation.finderOpensIn) ?? 0
        Self.selectRadio(autoRefreshRadios, at: AutoRefresh.allCases.firstIndex(of: working.operation.autoRefresh) ?? 1)
        reloadTerminalPopup()
        terminalArgumentsField.stringValue = working.operation.terminalArguments
        reloadEditorPopup()
        syncTransferLimitControls()
        syncShortcutHints()
    }

    private func syncShortcutHints() {
        let keys = working.keys
        func joined(_ action: CommandAction, separator: String = ", ") -> String {
            keys.keys(for: action).map(\.displayName).joined(separator: separator)
        }
        let hiddenKeys = joined(.toggleHiddenFiles)
        hiddenFilesHint.stringValue = "Names starting with a dot."
            + (hiddenKeys.isEmpty ? "" : " \(hiddenKeys) shows or hides them in the panels.")
        let newTabKeys = joined(.newTab)
        tabBarHint.stringValue = (newTabKeys.isEmpty ? "" : "\(newTabKeys) opens a new tab; ") + "middle-click closes one."

        let selectKeys = joined(.toggleSelection)
        spaceSelectionHeading.stringValue = selectKeys.isEmpty ? "Selecting" : "Selecting with \(selectKeys)"
        let selectSubject = selectKeys.isEmpty ? "Selecting" : selectKeys
        sizeCheckbox.title = "\(selectSubject) calculates the size of folders"
        moveDownCheckbox.title = "\(selectSubject) moves the cursor down after selecting"

        let renameKeys = joined(.renameInPlace)
        renameHint.stringValue = (renameKeys.isEmpty ? "" : "\(renameKeys). ") + "Off: only the name is selected."
        if let offRadio = autoRefreshRadios.first {
            let refreshKeys = joined(.refresh, separator: " or ")
            offRadio.title = refreshKeys.isEmpty
                ? "Off (manual refresh only)"
                : "Off (press \(refreshKeys) to refresh manually)"
        }
        let terminalKeys = joined(.openTerminal)
        terminalHint.stringValue = "For Open terminal here" + (terminalKeys.isEmpty ? "" : " (\(terminalKeys))")
            + ". {dir} is replaced by the folder, e.g. Alacritty: --working-directory {dir}"
        let editKeys = joined(.editFile)
        let newKeys = joined(.editNewFile)
        let editHint = editKeys.isEmpty ? "" : " (\(editKeys))"
        let newHint = newKeys.isEmpty ? "" : " (\(newKeys))"
        editorHint.stringValue = "Text editor for Edit\(editHint) and Edit new file\(newHint)."

        let ftpKeys = joined(.ftpConnect)
        let ftpHint = ftpKeys.isEmpty ? "" : " (\(ftpKeys))"
        ftpConnectionInfo.stringValue = """
            Saved FTP, FTPS, and SFTP connections are configured in the Connection Manager\(ftpHint).
            Passwords and SSH passphrases are stored encrypted in the macOS Keychain.
            Supported protocols: FTP (active/passive), FTPS (explicit AUTH TLS & implicit TLS), SFTP.
            """
        openFTPManagerButton?.title = "Open FTP Connection Manager…\(ftpHint)"
    }

    private func syncTransferLimitControls() {
        let values = [working.operation.maxTransfers, working.operation.maxUploads, working.operation.maxDownloads, working.operation.maxLocals]
        for i in values.indices {
            transferFields[i].integerValue = values[i]
            transferSteppers[i].integerValue = values[i]
        }
    }

    private static func selectRadio(_ radios: [NSButton], at index: Int) {
        for (i, r) in radios.enumerated() { r.state = i == index ? .on : .off }
    }

    private func buildColorWellGrid() -> NSGridView {
        let slots = ThemeSlot.allCases
        let rows: [[NSView]] = stride(from: 0, to: slots.count, by: 2).map { i in
            var row: [NSView] = slots[i..<min(i + 2, slots.count)].flatMap { makeColorSlotViews($0) }
            while row.count < 4 { row.append(NSGridCell.emptyContentView) }
            return row
        }
        let grid = NSGridView(views: rows)
        grid.rowSpacing = 3
        grid.columnSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 2).xPlacement = .trailing
        grid.column(at: 2).leadingPadding = 16
        for r in 0..<grid.numberOfRows { grid.row(at: r).yPlacement = .center }
        // As wide as its labels and wells, at the start of the page: a wider window adds space after it.
        grid.widthAnchor.constraint(equalToConstant: ceil(grid.fittingSize.width)).isActive = true
        return grid
    }

    private func makeColorSlotViews(_ slot: ThemeSlot) -> [NSView] {
        let well = SquareColorWell()
        well.target = self
        well.action = #selector(wellChanged(_:))
        well.translatesAutoresizingMaskIntoConstraints = false
        well.widthAnchor.constraint(equalToConstant: 38).isActive = true
        well.heightAnchor.constraint(equalToConstant: 18).isActive = true
        wells[slot] = well
        let lbl = NSTextField(labelWithString: slot.label + ":")
        lbl.font = .systemFont(ofSize: 12)
        return [lbl, well]
    }

    private func syncThemeAndPreview() {
        previewActive.display = working.display
        previewInactive.display = working.display
        for (slot, well) in wells {
            well.color = working.theme[slot].nsColor
        }
        fillSchemeMenu()
        previewPair.apply(working.theme, keys: working.keys)
        updateAccentPreview()
    }

    private func updateAccentPreview() {
        let accent = working.theme.accent.nsColor
        (previewApplyButton.cell as? SquareButtonCell)?.showsAsActive = true
        previewApplyButton.bezelColor = accent   // the outline of the default button, in the accent being chosen
        previewCheckbox.contentTintColor = accent
        previewInput.layer?.borderColor = accent.withAlphaComponent(0.75).cgColor
    }

    @objc private func wellChanged(_ sender: NSColorWell) {
        guard let slot = wells.first(where: { $0.value === sender })?.key else { return }
        working.theme[slot] = RGBColor(sender.color)
        // Only the menu and preview need refreshing; resetting the wells would fight the colour panel.
        fillSchemeMenu()
        previewPair.apply(working.theme, keys: working.keys)
        updateAccentPreview()
    }

    @objc private func presetChosen() {
        guard let scheme = SchemeLibrary.all(working.savedSchemes).first(where: { $0.name == presetPopup.titleOfSelectedItem })
        else { return }
        working.theme = scheme.theme
        sync()
    }

    // MARK: Colour schemes

    /// The scheme menu: the built-in schemes, then the saved ones, then "Custom" when the colours
    /// are none of them; the scheme the colours are is selected: `prefer` (or the one selected until
    /// now) when its colours are the ones in use, else the first with these colours.
    private func fillSchemeMenu(prefer: String? = nil) {
        let preferred = prefer ?? presetPopup.titleOfSelectedItem
        presetPopup.removeAllItems()
        presetPopup.addItems(withTitles: Theme.presets.map(\.name))
        if !working.savedSchemes.isEmpty {
            presetPopup.menu?.addItem(.separator())
            for scheme in working.savedSchemes { presetPopup.menu?.addItem(withTitle: scheme.name, action: nil, keyEquivalent: "") }
        }
        let all = SchemeLibrary.all(working.savedSchemes)
        if let name = all.first(where: { $0.name == preferred && $0.theme == working.theme })?.name
            ?? SchemeLibrary.name(of: working.theme, in: working.savedSchemes) {
            presetPopup.selectItem(withTitle: name)
        } else {
            presetPopup.addItem(withTitle: Self.customTitle)
            presetPopup.selectItem(withTitle: Self.customTitle)
        }
    }

    /// The saved scheme chosen in the menu (nil for a built-in one or "Custom").
    var selectedSavedScheme: String? {
        guard let title = presetPopup.titleOfSelectedItem else { return nil }
        return working.savedSchemes.contains { $0.name == title } ? title : nil
    }

    /// The scheme actions, under the button. Rename and Delete are for saved schemes only: the
    /// built-in ones stay as they are.
    func schemesMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let saved = selectedSavedScheme != nil
        let items: [(String, Selector, Bool)] = [
            ("Save As…", #selector(saveSchemeAs), true),
            ("Rename…", #selector(renameScheme), saved),
            ("Delete…", #selector(deleteScheme), saved),
            ("Import…", #selector(importScheme), true),
            ("Export…", #selector(exportScheme), true),
        ]
        for (i, (title, action, enabled)) in items.enumerated() {
            if i == 3 { menu.addItem(.separator()) }
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.isEnabled = enabled
            if !enabled { item.toolTip = "Built-in schemes cannot be renamed or deleted." }
            menu.addItem(item)
        }
        return menu
    }

    @objc private func schemesPressed(_ sender: NSButton) {
        Modal.popUp(schemesMenu(), at: NSPoint(x: 0, y: sender.isFlipped ? sender.bounds.height + 2 : -2), in: sender)
    }

    /// Asks for a scheme name (nil: cancelled). Replaceable in tests.
    var askSchemeName: (_ title: String, _ message: String, _ name: String, _ ok: String) -> String? = { title, message, name, ok in
        let (alert, field) = AlertPrompts.textAlert(title: title, message: message, defaultValue: name, okTitle: ok)
        guard Modal.run(alert) == .alertFirstButtonReturn else { return nil }
        return field.stringValue
    }

    /// Asks before a saved scheme is deleted. Replaceable in tests.
    var confirmSchemeDeletion: (String) -> Bool = { name in
        Modal.run(OptionsWindowController.deleteSchemeAlert(name: name)) == .alertFirstButtonReturn
    }

    static func deleteSchemeAlert(name: String) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "Delete the scheme “\(name)”?"
        alert.informativeText = "The colours in use now stay as they are."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        return alert
    }

    /// Runs a change to the saved schemes; a refused one (a name taken, a built-in scheme) is told.
    /// `selectNew`: the scheme the change added (at the end) is selected; else the selection stays.
    private func changeSchemes(selectNew: Bool = false, renamed: (from: String, to: String)? = nil,
                               _ change: () throws -> [SavedScheme]) {
        do {
            let before = presetPopup.titleOfSelectedItem
            working.savedSchemes = try change()
            let renamedTo = renamed.flatMap { r in before == r.from ? working.savedSchemes.first { $0.name.caseInsensitiveCompare(r.to.trimmingCharacters(in: .whitespaces)) == .orderedSame }?.name : nil }
            fillSchemeMenu(prefer: selectNew ? working.savedSchemes.last?.name : renamedTo ?? before)
        } catch let e as SearchValidationError {
            report(e.message)
        } catch {
            report(error.localizedDescription)
        }
    }

    /// Saves the colours in use under a new name.
    @objc func saveSchemeAs() {
        let current = presetPopup.titleOfSelectedItem ?? ""
        let suggestion = SchemeLibrary.unique(current == Self.customTitle || SchemeLibrary.isBuiltIn(current) ? "My scheme" : current,
                                              in: working.savedSchemes)
        guard let name = askSchemeName("Save colour scheme", "Save the colours in use as:", suggestion, "Save") else { return }
        changeSchemes(selectNew: true) { try SchemeLibrary.saving(working.theme, as: name, in: working.savedSchemes) }
    }

    @objc func renameScheme() {
        guard let old = selectedSavedScheme,
              let name = askSchemeName("Rename colour scheme", "New name for “\(old)”:", old, "Rename") else { return }
        changeSchemes(renamed: (old, name)) { try SchemeLibrary.renaming(old, to: name, in: working.savedSchemes) }
    }

    @objc func deleteScheme() {
        guard let name = selectedSavedScheme, confirmSchemeDeletion(name) else { return }
        changeSchemes { try SchemeLibrary.deleting(name, in: working.savedSchemes) }
    }

    /// Reads a scheme file (or a settings file's colours), adds it to the saved schemes and uses it.
    @objc func importScheme() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        Modal.choose(panel, for: window) { [weak self] urls in
            guard let url = urls.first, let self = self else { return }
            self.changeSchemes(selectNew: true) {
                let list = try SchemeLibrary.importing(try Data(contentsOf: url),
                                                       fallbackName: url.deletingPathExtension().lastPathComponent,
                                                       into: self.working.savedSchemes)
                if let added = list.last { self.working.theme = added.theme }
                return list
            }
            self.sync()
        }
    }

    /// Writes the colours in use, under the scheme's name, to a file.
    @objc func exportScheme() {
        let name = presetPopup.titleOfSelectedItem ?? Self.customTitle
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name + ".json"
        panel.allowedContentTypes = [.json]
        Modal.choose(panel, for: window) { [weak self] urls in
            guard let url = urls.first, let self = self else { return }
            do {
                try SchemeLibrary.export(SavedScheme(name: name, theme: self.working.theme)).write(to: url, options: .atomic)
            } catch {
                self.report("Could not export the scheme: \(error.localizedDescription)")
            }
        }
    }

    @objc private func displayToggled() {
        working.display.showFolderBrackets = bracketsCheckbox.state == .on
        working.display.showFunctionKeyBar = functionBarCheckbox.state == .on
        working.display.showHiddenFiles = hiddenFilesCheckbox.state == .on
        working.display.tabBar = tabBarAlwaysCheckbox.state == .on ? .always : .whenSeveral
        working.display.sizeFormat = sizeBytesCheckbox.state == .on ? .bytes : .readable
        previewActive.display = working.display
        previewInactive.display = working.display
    }

    /// Installed terminals (and the chosen app, if it is another one), then "Other…".
    private func reloadTerminalPopup() {
        terminalPopup.removeAllItems()
        var paths: [String] = []
        for preset in TerminalLauncher.presets {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: preset.bundleID) else { continue }
            terminalPopup.addItem(withTitle: preset.name)
            terminalPopup.lastItem?.representedObject = url.path
            paths.append(url.path)
        }
        let current = working.operation.terminalApp
        if !paths.contains(current) {
            terminalPopup.addItem(withTitle: FileManager.default.displayName(atPath: current))
            terminalPopup.lastItem?.representedObject = current
        }
        terminalPopup.menu?.addItem(.separator())
        terminalPopup.addItem(withTitle: "Other…")
        terminalPopup.selectItem(at: terminalPopup.indexOfItem(withRepresentedObject: current))
    }

    @objc func terminalChosen() {
        guard let path = terminalPopup.selectedItem?.representedObject as? String else { return chooseOtherTerminal() }
        useTerminal(path)
    }

    /// Picks the app and fills in the arguments a known terminal needs.
    func useTerminal(_ path: String) {
        working.operation.terminalApp = path
        let id = Bundle(path: path)?.bundleIdentifier
        working.operation.terminalArguments = TerminalLauncher.preset(forBundleID: id)?.arguments ?? ""
        terminalArgumentsField.stringValue = working.operation.terminalArguments
        reloadTerminalPopup()
    }

    private func chooseOtherTerminal() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.message = "Choose the terminal app to open folders with"
        Modal.choose(panel, for: window) { [weak self] urls in
            guard let self = self else { return }
            if let url = urls.first { self.useTerminal(url.path) } else { self.reloadTerminalPopup() }
        }
    }

    /// "Not chosen" (the default), the chosen app if any, then "Choose…".
    private func reloadEditorPopup() {
        editorPopup.removeAllItems()
        let current = working.operation.editorApp
        editorPopup.addItem(withTitle: "Not chosen")
        editorPopup.lastItem?.representedObject = ""
        if !current.isEmpty {
            editorPopup.addItem(withTitle: FileManager.default.displayName(atPath: current))
            editorPopup.lastItem?.representedObject = current
        }
        editorPopup.menu?.addItem(.separator())
        editorPopup.addItem(withTitle: "Choose…")
        editorPopup.selectItem(at: editorPopup.indexOfItem(withRepresentedObject: current))
    }

    @objc func editorChosen() {
        guard let path = editorPopup.selectedItem?.representedObject as? String else { return chooseEditor() }
        useEditor(path)
    }

    func useEditor(_ path: String) {
        working.operation.editorApp = path
        reloadEditorPopup()
    }

    private func chooseEditor() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.message = "Choose the text editor to edit files with"
        Modal.choose(panel, for: window) { [weak self] urls in
            guard let self = self else { return }
            if let url = urls.first { self.useEditor(url.path) } else { self.reloadEditorPopup() }
        }
    }

    @objc func terminalArgumentsChanged() {
        working.operation.terminalArguments = terminalArgumentsField.stringValue.trimmingCharacters(in: .whitespaces)
    }

    /// A field or its stepper changed: keep both in step and save (live).
    @objc func transfersChanged(_ sender: NSControl) {
        for i in transferFields.indices where sender === transferFields[i] || sender === transferSteppers[i] {
            let v = min(32, max(Self.transferMinimum(i), sender.integerValue))
            transferFields[i].integerValue = v
            transferSteppers[i].integerValue = v
        }
        working.operation.maxTransfers = transferFields[0].integerValue
        working.operation.maxUploads = transferFields[1].integerValue
        working.operation.maxDownloads = transferFields[2].integerValue
        working.operation.maxLocals = transferFields[3].integerValue
    }

    @objc private func operationToggled() {
        working.operation.spaceCalculatesFolderSize = sizeCheckbox.state == .on
        working.operation.spaceMovesCursorDown = moveDownCheckbox.state == .on
        working.operation.selectionHidesOthers = hideOthersCheckbox.state == .on
        working.operation.maskSelectsFolders = maskFoldersCheckbox.state == .on
        working.operation.renameSelectsExtension = renameExtensionCheckbox.state == .on
    }

    @objc func presenceChosen(_ sender: NSButton? = nil) {
        let i = sender?.tag ?? presenceRadios.firstIndex { $0.state == .on } ?? 0
        Self.selectRadio(presenceRadios, at: i)
        working.display.presence = AppPresence.allCases.indices.contains(i) ? AppPresence.allCases[i] : .both
        displayToggled()
    }

    @objc func languageChosen() {
        working.display.language = AppLanguage.allCases[max(0, languagePopup.indexOfSelectedItem)]
    }

    @objc func autoRefreshChosen(_ sender: NSButton? = nil) {
        let i = sender?.tag ?? autoRefreshRadios.firstIndex { $0.state == .on } ?? 1
        Self.selectRadio(autoRefreshRadios, at: i)
        working.operation.autoRefresh = AutoRefresh.allCases.indices.contains(i) ? AutoRefresh.allCases[i] : .structure
    }

    @objc func finderPanelChosen() {
        working.operation.finderOpensIn = finderPanelControl.selectedSegment == 1 ? .right : .left
    }

    /// The hold field or its stepper changed: keep both in step and save (live).
    @objc func holdChanged(_ sender: NSControl) {
        let range = OperationOptions.contextMenuHoldRange
        let value = min(range.upperBound, max(range.lowerBound, (sender.doubleValue * 10).rounded() / 10))
        holdField.doubleValue = value
        holdStepper.doubleValue = value
        working.operation.contextMenuHold = value
    }

    /// Milliseconds before the hold bar shows: any whole number from 0 (saved live).
    @objc func barDelayChanged() {
        let value = max(0, barDelayField.integerValue)
        barDelayField.integerValue = value
        working.operation.contextMenuBarDelay = value
    }

    // MARK: Export / import

    /// Writes every setting to a JSON file.
    @objc private func exportPressed() {
        shortcutsPage.stopRecording()
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "ClassicCommander Settings.json"
        panel.allowedContentTypes = [.json]
        Modal.choose(panel, for: window) { [weak self] urls in
            guard let url = urls.first, let self = self else { return }
            do {
                try self.exportSettings(to: url)
            } catch {
                self.report("Could not export the settings: \(error.localizedDescription)")
            }
        }
    }

    /// Reads a JSON file and applies it at once (Cancel still restores the settings from before).
    @objc private func importPressed() {
        shortcutsPage.stopRecording()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        Modal.choose(panel, for: window) { [weak self] urls in
            guard let url = urls.first, let self = self else { return }
            do {
                try self.importSettings(from: url)
            } catch let e as SearchValidationError {
                self.report(e.message)
            } catch {
                self.report("Could not read the file: \(error.localizedDescription)")
            }
        }
    }

    func exportSettings(to url: URL) throws {
        try SettingsFile.export(working).write(to: url, options: .atomic)
    }

    func importSettings(from url: URL) throws {
        let data = try Data(contentsOf: url)
        var imported = try SettingsFile.importing(data, onto: working)
        // The terminal command starts a program: a settings file from elsewhere may only change it
        // after the user has seen exactly what would run.
        let ops = imported.operation, current = working.operation
        if ops.terminalApp != current.terminalApp || ops.terminalArguments != current.terminalArguments {
            let command = ops.terminalApp + (ops.terminalArguments.isEmpty ? "" : "  " + ops.terminalArguments)
            if !confirmTerminalChange(command) {
                imported.operation.terminalApp = current.terminalApp
                imported.operation.terminalArguments = current.terminalArguments
            }
        }
        working = imported
        sync()
    }

    /// Asks before an imported file changes "Open terminal here". Replaceable in tests.
    var confirmTerminalChange: (String) -> Bool = { command in
        Modal.run(OptionsWindowController.terminalChangeAlert(command: command)) == .alertSecondButtonReturn
    }

    static func terminalChangeAlert(command: String) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Use the terminal from the imported settings?"
        // The command in the detail panel, in the body's own colour: the one thing to read closely.
        alert.informativeText = "Open Terminal Here would start this program.\nCommand: \(command)\nOnly accept this if you trust where the settings file came from."
        alert.addButton(withTitle: "Keep My Terminal")
        alert.addButton(withTitle: "Use Imported Terminal")
        return alert
    }

    private func report(_ message: String) {
        Modal.sheet(Self.reportAlert(message), for: window)
    }

    static func reportAlert(_ message: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Settings"
        alert.informativeText = message
        return alert
    }

    @objc private func okPressed() {
        window?.close()
    }

    /// Everything changed so far stays (it is already saved and showing): Cancel now goes back to here.
    @objc private func applyPressed() {
        shortcutsPage.stopRecording()
        original = store.settings
    }

    /// Settings changed since the dialog opened or since the last Apply (quick locations are the panels' own).
    var hasUnappliedChanges: Bool {
        var now = working
        now.quickLocations = original.quickLocations
        return now != original
    }

    private func updateApplyButton() {
        applyButton.isEnabled = hasUnappliedChanges
    }

    /// Undoes everything changed since the dialog opened (or since the last Apply).
    @objc private func cancelPressed() {
        shortcutsPage.stopRecording()
        isLive = false
        working = original
        commandLinePage.options = original.commandLine
        var back = original
        back.quickLocations = store.settings.quickLocations   // Cancel is about this dialog's options
        store.save(back)
        window?.close()
    }

    public func windowWillClose(_ notification: Notification) {
        shortcutsPage.stopRecording()
        wells.values.forEach { $0.deactivate() }
        NSColorPanel.shared.orderOut(nil)
    }

    // MARK: Preview

    private static func previewModel(cursor: Int, marked: [String] = []) -> PanelModel {
        let model = PanelModel(directory: URL(fileURLWithPath: "/Preview/dev"), lister: PreviewLister())
        if !marked.isEmpty {
            model.setMarks(Set(marked))
        }
        model.setCursor(cursor, visibleRows: 20)
        return model
    }
}

/// Fixed sample entries for the preview panels.
private struct PreviewLister: DirectoryListing {
    func entries(in directory: URL) throws -> [FileEntry] {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        func file(_ name: String, _ size: Int64, _ days: Double) -> FileEntry {
            FileEntry(name: name, url: directory.appendingPathComponent(name), kind: .file, size: size,
                      modified: base.addingTimeInterval(-days * 86_400), permissions: 0o644)
        }
        func dir(_ name: String, _ days: Double) -> FileEntry {
            FileEntry(name: name, url: directory.appendingPathComponent(name), kind: .directory,
                      modified: base.addingTimeInterval(-days * 86_400), permissions: 0o755)
        }
        return [
            dir("inc", 300), dir("media", 420),
            file("1pix.gif", 43, 900), file("bg_main.jpg", 481, 500), file("header.jpg", 15_965, 480),
            file("index.php", 1_678, 40), file("menu.html", 16_531, 200), file("readme.txt", 16_531, 200),
        ]
    }
}

/// Two preview panels side by side (the left one drawn active, the right one inactive), with the
/// command line and the function key buttons under them, as in the main window.
final class PreviewPair: NSView {
    static let panelHeight: CGFloat = 196
    static let preferredHeight = panelHeight + CommandLineBarView.height + FunctionKeyBar.height

    let active: PanelView
    let inactive: PanelView
    let activeTabBar = TabBarView()
    let inactiveTabBar = TabBarView()
    let commandLine = CommandLineBarView()
    let functionBar = FunctionKeyBar()

    init(active: PanelView, inactive: PanelView) {
        self.active = active
        self.inactive = inactive
        super.init(frame: .zero)

        var tabs1 = PanelTabs(folder: URL(fileURLWithPath: "/Preview/dev"))
        tabs1.add(folder: URL(fileURLWithPath: "/Preview/src"), focus: nil)
        tabs1.select(0)
        activeTabBar.tabs = tabs1
        activeTabBar.isActive = true

        var tabs2 = PanelTabs(folder: URL(fileURLWithPath: "/Preview/dev"))
        tabs2.add(folder: URL(fileURLWithPath: "/Preview/bin"), focus: nil)
        tabs2.select(0)
        inactiveTabBar.tabs = tabs2
        inactiveTabBar.isActive = false

        for (p, bar) in [(active, activeTabBar), (inactive, inactiveTabBar)] {
            p.showsVolumeInfo = true
            p.tabHeight = TabBarView.height
            p.addSubview(bar)
            addSubview(p)
        }
        active.isActive = true
        inactive.isActive = false
        commandLine.directoryPath = "/Preview/dev"
        commandLine.commandText = "ls -la"
        commandLine.inputField.refusesFirstResponder = true
        addSubview(commandLine)
        addSubview(functionBar)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }

    /// Colours (and the keys the buttons show) of every part of the preview.
    func apply(_ theme: Theme, keys: KeyBindings) {
        for panel in [active, inactive] { panel.theme = theme }
        for bar in [activeTabBar, inactiveTabBar] { bar.theme = theme }
        commandLine.theme = theme
        functionBar.theme = theme
        functionBar.keys = keys
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        // The gap between the panels is window background, as in the main window.
        functionBar.theme.chrome.nsColor.setFill()
        dirtyRect.fill()
    }

    override func layout() {
        super.layout()
        let gap: CGFloat = 6
        let half = floor((bounds.width - gap) / 2)
        let panelHeight = max(0, bounds.height - CommandLineBarView.height - FunctionKeyBar.height)
        active.frame = NSRect(x: 0, y: 0, width: half, height: panelHeight)
        inactive.frame = NSRect(x: half + gap, y: 0, width: bounds.width - half - gap, height: panelHeight)
        commandLine.frame = NSRect(x: 0, y: panelHeight, width: bounds.width, height: CommandLineBarView.height)
        functionBar.frame = NSRect(x: 0, y: commandLine.frame.maxY, width: bounds.width, height: FunctionKeyBar.height)
        for (p, bar) in [(active, activeTabBar), (inactive, inactiveTabBar)] {
            bar.frame = NSRect(x: 0, y: p.layoutInfo.driveBar.maxY, width: p.bounds.width, height: TabBarView.height)
        }
    }

    // The preview is for looking at, not clicking.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The page list on the left of the Options dialog.
final class OptionsPageList: NSScrollView, NSTableViewDataSource, NSTableViewDelegate {
    let pages: [String]
    var onSelect: ((Int) -> Void)?
    private let table = NSTableView()
    /// The pages listed (a search leaves out the others), as indexes into `pages`.
    private(set) var shown: [Int]

    init(pages: [String]) {
        self.pages = pages
        shown = Array(pages.indices)
        super.init(frame: .zero)
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("page"))
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 26
        table.intercellSpacing = NSSize(width: 0, height: 2)
        table.allowsEmptySelection = false
        table.dataSource = self
        table.delegate = self
        documentView = table
        hasVerticalScroller = true
        borderType = .bezelBorder
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func select(_ index: Int) {
        guard let row = shown.firstIndex(of: index), table.selectedRow != row else { return }
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
    }

    /// Lists only these pages (keeping the selected one selected when it is among them).
    func show(_ indexes: [Int]) {
        let selected = shown.indices.contains(table.selectedRow) ? shown[table.selectedRow] : nil
        shown = indexes
        table.allowsEmptySelection = true
        table.reloadData()
        if let s = selected, let row = shown.firstIndex(of: s) {
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        table.allowsEmptySelection = shown.isEmpty
    }

    /// Shows the page names again in the current language, keeping the selection.
    func relabel() { show(shown) }

    func numberOfRows(in tableView: NSTableView) -> Int { shown.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let label = NSTextField(labelWithString: L10n.tr(pages[shown[row]]))
        label.lineBreakMode = .byTruncatingTail
        return AppWindows.centeredCell(label, leading: 6)
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if shown.indices.contains(table.selectedRow) { onSelect?(shown[table.selectedRow]) }
    }
}
