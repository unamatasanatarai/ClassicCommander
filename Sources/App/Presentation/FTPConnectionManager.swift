import AppKit

/// "Connect to FTP server" (⌃F): saved profiles in folders, with Connect, New connection…, New URL…,
/// Duplicate…, New folder…, Edit…, Delete, Encrypt… and Cancel.
/// Double-click (or Return) connects. A failed connection leaves the dialog open with the profile selected.
public final class FTPConnectionManagerController: NSWindowController, NSOutlineViewDataSource, NSOutlineViewDelegate {
    /// Weak: AppKit may still ask this window's outline for data after the controller is gone.
    private weak var ftp: FTPController?
    /// Used when the controller is gone (nothing is shown or saved through it then).
    private lazy var detachedRepository = FTPProfileRepository(defaults: UserDefaults(suiteName: "ClassicCommander.detached") ?? .standard,
                                                              credentials: MemoryCredentialStore())
    let outline = NSOutlineView()
    let status = UI.wrappingLabel("Double-click a saved profile to connect.")
    private(set) var editor: FTPProfileEditorController?
    /// Need a saved connection selected (Delete also takes a folder); greyed out otherwise.
    let connectButton = UI.primaryButton("Connect")
    let duplicateButton = UI.button("Duplicate…")
    let editButton = UI.button("Edit…")
    let deleteButton = UI.button("Delete")

    /// Folder rows are their names; profile rows are profile ids.
    private final class Node: NSObject {
        let folder: String?
        let profileID: UUID?
        init(folder: String?, profileID: UUID?) { self.folder = folder; self.profileID = profileID }
    }
    private var folderNodes: [String: Node] = [:]
    private var profileNodes: [UUID: Node] = [:]

    init(ftp: FTPController) {
        self.ftp = ftp
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 580, height: 280), styleMask: [.titled, .closable, .resizable],
                              backing: .buffered, defer: true)
        window.title = AppWindows.title("Connect to FTP server")
        AppWindows.style(window)
        window.minSize = NSSize(width: 500, height: 250)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.contentView = build()
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    public func present(newConnection: Bool = false) {
        reload()
        if selectedProfile == nil { selectFirstProfile() }
        if let window = window { AppWindows.place(window) }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        if newConnection { newProfile() }
    }

    private var repository: FTPProfileRepository { ftp?.repository ?? detachedRepository }

    // MARK: Building

    private func build() -> NSView {
        let scroll = ListView(table: outline, columns: [
            .init("name", "Saved connections", width: 220, minWidth: 150, sortable: false),
            .init("detail", "Connection", width: 240, sortable: false),
        ])
        outline.outlineTableColumn = outline.tableColumns.first
        outline.dataSource = self
        outline.delegate = self
        outline.target = self
        outline.doubleAction = #selector(connectSelected)

        let buttons: [(NSButton, Selector)] = [
            (connectButton, #selector(connectSelected)),
            (UI.button("New connection…"), #selector(newProfile)),
            (UI.button("New URL…"), #selector(newURL)),
            (duplicateButton, #selector(duplicate)),
            (UI.button("New folder…"), #selector(newFolder)),
            (editButton, #selector(edit)), (deleteButton, #selector(deleteSelected)),
        ]
        var views: [NSView] = []
        for (b, sel) in buttons {
            b.target = self
            b.action = sel
            b.widthAnchor.constraint(equalToConstant: 160).isActive = true
            views.append(b)
        }
        let side = NSStackView(views: views)
        side.orientation = .vertical
        side.spacing = 6
        // All buttons always visible: the column must not be clipped by the stack layout.
        side.setClippingResistancePriority(.required, for: .vertical)
        side.setHuggingPriority(.required, for: .vertical)
        let cancel = UI.cancelButton(target: self, action: #selector(close))
        let bottom = ButtonRow(leading: [status], cancel: cancel)
        status.textColor = .secondaryLabelColor
        status.preferredMaxLayoutWidth = 420

        let title = UI.label("Connect to FTP server")
        title.font = .boldSystemFont(ofSize: 15)
        let main = NSStackView(views: [scroll, side])
        main.alignment = .top
        main.spacing = 12
        let stack = NSStackView(views: [title, main, bottom])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: AppWindows.Layout.margin, left: AppWindows.Layout.margin, bottom: AppWindows.Layout.margin, right: AppWindows.Layout.margin)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let root = NSView()
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            main.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -2 * AppWindows.Layout.margin),
            bottom.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -2 * AppWindows.Layout.margin),
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 160),
            scroll.heightAnchor.constraint(greaterThanOrEqualTo: side.heightAnchor),
        ])
        return root
    }

    func reload(select id: UUID? = nil) {
        let selected = id ?? selectedProfile?.id
        outline.reloadData()
        for folder in repository.folders { outline.expandItem(folderNode(folder)) }
        if let id = selected, let node = profileNodes[id] {
            let row = outline.row(forItem: node)
            if row >= 0 { outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false) }
        }
        updateButtons()
    }

    /// Selects the first saved connection as listed (folders are expanded, so it may sit in one), so
    /// Return connects straight away. No connections: nothing is selected.
    private func selectFirstProfile() {
        guard let row = (0..<outline.numberOfRows).first(where: { (outline.item(atRow: $0) as? Node)?.profileID != nil }) else { return }
        outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        updateButtons()
    }

    /// Connect, Duplicate and Edit need a saved connection; Delete a connection or a folder.
    func updateButtons() {
        let hasProfile = selectedProfile != nil
        for b in [connectButton, duplicateButton, editButton] { b.isEnabled = hasProfile }
        deleteButton.isEnabled = outline.selectedRow >= 0
    }

    public func outlineViewSelectionDidChange(_ notification: Notification) { updateButtons() }

    private func folderNode(_ name: String) -> Node {
        if let n = folderNodes[name] { return n }
        let n = Node(folder: name, profileID: nil)
        folderNodes[name] = n
        return n
    }

    private func profileNode(_ id: UUID) -> Node {
        if let n = profileNodes[id] { return n }
        let n = Node(folder: nil, profileID: id)
        profileNodes[id] = n
        return n
    }

    private func children(of item: Any?) -> [Node] {
        if let node = item as? Node {
            guard let folder = node.folder else { return [] }
            return repository.profiles(in: folder).map { profileNode($0.id) }
        }
        return repository.folders.map(folderNode) + repository.profiles(in: nil).map { profileNode($0.id) }
    }

    public func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int { children(of: item).count }
    public func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any { children(of: item)[index] }
    public func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool { (item as? Node)?.folder != nil }

    public func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? Node else { return nil }
        let colID = tableColumn?.identifier.rawValue
        let profile = node.profileID.flatMap(repository.profile)
        let label = UI.label(Self.cellText(node: node, profile: profile, columnID: colID))
        if node.folder != nil { label.font = .boldSystemFont(ofSize: 13) }
        if colID == "detail" {
            label.textColor = (profile?.isEncrypted == false) ? .systemOrange : .secondaryLabelColor
        }
        label.lineBreakMode = .byTruncatingTail
        return Self.centered(label)
    }

    private static func cellText(node: Node, profile: FTPProfile?, columnID: String?) -> String {
        if let folder = node.folder { return columnID == "name" ? folder : "" }
        guard let p = profile else { return "" }
        return columnID == "name" ? p.name : p.summary
    }

    /// A cell with its text vertically centred in the row (a bare label sits at the top).
    static func centered(_ label: NSTextField) -> NSTableCellView {
        let cell = NSTableCellView()
        cell.textField = label
        label.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            label.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -2),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    var selectedProfile: FTPProfile? {
        guard let node = outline.item(atRow: outline.selectedRow) as? Node, let id = node.profileID else { return nil }
        return repository.profile(id)
    }

    private var selectedFolder: String? {
        guard let node = outline.item(atRow: outline.selectedRow) as? Node else { return nil }
        if let f = node.folder { return f }
        return node.profileID.flatMap(repository.profile)?.folder
    }

    // MARK: Actions

    @objc func connectSelected() {
        guard let profile = selectedProfile else {
            status.stringValue = "Select a saved profile (not a folder) to connect."
            return NSSound.beep()
        }
        guard let (password, remember) = resolveCredentials(for: profile) else { return }
        connect(profile, password: password, remember: remember)
    }

    private func resolveCredentials(for profile: FTPProfile) -> (password: String?, remember: Bool)? {
        let existing = existingPassword(for: profile)
        if !requiresSecret(profile) || existing != nil { return (existing, false) }
        return promptedCredentials(for: profile)
    }

    private func existingPassword(for profile: FTPProfile) -> String? {
        profile.anonymous ? nil : repository.credentials.password(for: profile.id)
    }

    private func promptedCredentials(for profile: FTPProfile) -> (password: String?, remember: Bool)? {
        guard let typed = askPassword(for: profile) else { return nil }
        return Self.normalizedPromptedCredentials(password: typed.password, save: typed.save)
    }

    private static func normalizedPromptedCredentials(password: String, save: Bool) -> (password: String?, remember: Bool) {
        let nonEmpty = password.isEmpty ? nil : password
        return (nonEmpty, save && nonEmpty != nil)
    }

    private func requiresSecret(_ profile: FTPProfile) -> Bool {
        profile.usesKeyFile ? SFTPClient.keyNeedsPassphrase(profile.keyFilePath) : !profile.anonymous
    }

    /// `remember`: once the login works, the password typed in the prompt goes into the Keychain.
    func connect(_ profile: FTPProfile, password: String?, remember: Bool = false) {
        status.stringValue = "Connecting to \(profile.hostAndPort)…"
        guard let ftp = ftp, let commander = ftp.commander else { return }
        ftp.connect(profile, password: password, side: commander.model.activeSide) { [weak self] result in
            self?.handleConnectResult(result, profile: profile, password: password, remember: remember)
        }
    }

    private func handleConnectResult(_ result: Result<Void, FTPError>, profile: FTPProfile, password: String?, remember: Bool) {
        switch result {
        case .success:
            if remember, let password = password {
                var saved = profile
                saved.savePassword = true
                repository.save(saved, password: password)
            }
            status.stringValue = "Connected to \(profile.hostAndPort)."
            close()
        case .failure(let e):
            // Stay open with the profile still selected, and say what to do.
            status.stringValue = "Could not connect to \(profile.hostAndPort): \(e.message)"
            reload(select: profile.id)
            if ftp?.runSynchronously != true { NSSound.beep() }
        }
    }

    /// The password (or key passphrase) prompt, with "Save in Keychain" (ticked when the profile saves passwords).
    private func askPassword(for profile: FTPProfile) -> (password: String, save: Bool)? {
        let field = UI.secureField()
        field.frame = NSRect(x: 0, y: 0, width: 260, height: SquareControls.boxHeight)   // an alert's accessory is placed by its frame
        let alert = Self.passwordAlert(for: profile, field: field)
        guard Modal.run(alert) == .alertFirstButtonReturn else { return nil }
        return (field.stringValue, alert.suppressionButton?.state == .on)
    }

    static func passwordAlert(for profile: FTPProfile, field: NSSecureTextField) -> NSAlert {
        let alert = NSAlert()
        configurePasswordPromptText(for: profile, on: alert)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: "Connect")
        alert.addButton(withTitle: "Cancel")
        configurePasswordSuppression(for: profile, on: alert)
        return alert
    }

    private static func configurePasswordSuppression(for profile: FTPProfile, on alert: NSAlert) {
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = profile.usesKeyFile ? "Save passphrase in Keychain" : "Save password in Keychain"
        alert.suppressionButton?.state = profile.savePassword ? .on : .off
    }

    private static func configurePasswordPromptText(for profile: FTPProfile, on alert: NSAlert) {
        if profile.usesKeyFile {
            alert.messageText = "Passphrase for the key \(profile.keyFile)"
            alert.informativeText = "Used to unlock the key on this Mac; it is not sent to the server. Leave it empty to use ssh-agent."
        } else {
            alert.messageText = "Password for \(profile.loginName)@\(profile.hostAndPort)"
            alert.informativeText = profile.isEncrypted ? "" : "Warning: this connection is not encrypted; the password is sent in plain text."
        }
    }

    @objc func newProfile() {
        var p = FTPProfile()
        p.folder = selectedFolder
        openEditor(p, password: nil, isNew: true)
    }

    @objc private func newURL() {
        let (alert, field) = Self.newURLAlert()
        guard Modal.run(alert) == .alertFirstButtonReturn else { return }
        guard let (profile, password) = FTPProfile.fromURL(field.stringValue) else {
            status.stringValue = "That is not an ftp://, ftps:// or sftp:// address."
            return NSSound.beep()
        }
        openEditor(profile, password: password, isNew: true)
    }

    static func newURLAlert() -> (NSAlert, NSTextField) {
        let alert = NSAlert()
        alert.messageText = "New connection from URL"
        alert.informativeText = "e.g. ftp://user@ftp.example.com:21/var/www, ftps://… (implicit TLS) or sftp://user@host/path. A password in the URL is moved to the Keychain."
        let field = UI.textField()
        field.frame = NSRect(x: 0, y: 0, width: 380, height: SquareControls.boxHeight)   // an alert's accessory is placed by its frame
        alert.accessoryView = field
        alert.addButton(withTitle: "Continue")
        alert.addButton(withTitle: "Cancel")
        return (alert, field)
    }

    @objc private func duplicate() {
        guard let p = selectedProfile, let copy = repository.duplicate(p.id) else { return NSSound.beep() }
        reload(select: copy.id)
        edit()
    }

    @objc private func newFolder() {
        let (alert, field) = Self.newFolderAlert()
        guard Modal.run(alert) == .alertFirstButtonReturn else { return }
        repository.addFolder(field.stringValue)
        reload()
    }

    static func newFolderAlert() -> (NSAlert, NSTextField) {
        let alert = NSAlert()
        alert.messageText = "New folder for connections"
        let field = UI.textField()
        field.frame = NSRect(x: 0, y: 0, width: 260, height: SquareControls.boxHeight)   // an alert's accessory is placed by its frame
        alert.accessoryView = field
        alert.addButton(withTitle: "Create")
        alert.addButton(withTitle: "Cancel")
        return (alert, field)
    }

    @objc func edit() {
        guard let p = selectedProfile else { return NSSound.beep() }
        openEditor(p, password: repository.credentials.password(for: p.id), isNew: false)
    }

    private func openEditor(_ profile: FTPProfile, password: String?, isNew: Bool) {
        let editor = FTPProfileEditorController(profile: profile, password: password, folders: repository.folders, isNew: isNew)
        editor.onSave = { [weak self] saved, pw in
            self?.repository.save(saved, password: pw)
            self?.reload(select: saved.id)
            self?.editor = nil
        }
        editor.onCancel = { [weak self] in self?.editor = nil }
        self.editor = editor
        if let window = window, ftp?.runSynchronously != true { window.beginSheet(editor.window!) }
    }

    @objc private func deleteSelected() {
        guard let node = outline.item(atRow: outline.selectedRow) as? Node else { return NSSound.beep() }
        let alert = Self.deleteAlert(folder: node.folder, profileName: node.folder == nil ? selectedProfile?.name : nil)
        guard Modal.run(alert) == .alertFirstButtonReturn else { return }
        deleteNode(node)
        reload()
    }

    private func deleteNode(_ node: Node) {
        if let folder = node.folder { repository.deleteFolder(folder) }
        else if let id = node.profileID { repository.delete(id) }
    }

    /// Deleting a folder of connections (`folder`) or a saved connection (`profileName`).
    static func deleteAlert(folder: String?, profileName: String?) -> NSAlert {
        let alert = NSAlert()
        if let folder = folder {
            alert.messageText = "Delete the folder “\(folder)”?"
            alert.informativeText = "Its connections move to the top level; no connection settings are lost."
        } else if let name = profileName {
            alert.messageText = "Delete the saved connection “\(name)”?"
            alert.informativeText = "Only the saved profile and its stored password are removed. Files on the server are not touched."
        }
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        Modal.defaultToCancel(alert)
        return alert
    }

}
