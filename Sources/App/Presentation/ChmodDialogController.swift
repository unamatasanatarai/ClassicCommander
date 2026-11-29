import AppKit
import UniformTypeIdentifiers

/// GUI permission editor ("Change Attributes / chmod") for files and folders.
/// Provides a clear graphical matrix of checkboxes:
/// - Read, Write, Execute
/// - Owner (User), Group, Others
/// - Special flags: SetUID, SetGID, Sticky
/// - Octal display (e.g. 0755) and symbolic string (e.g. -rwxr-xr-x)
/// - Recursive option for folders
public final class ChmodDialogController: NSWindowController, NSTextFieldDelegate {
    public struct PermissionState {
        public var ownerRead: Bool
        public var ownerWrite: Bool
        public var ownerExecute: Bool

        public var groupRead: Bool
        public var groupWrite: Bool
        public var groupExecute: Bool

        public var otherRead: Bool
        public var otherWrite: Bool
        public var otherExecute: Bool

        public var setUID: Bool
        public var setGID: Bool
        public var sticky: Bool

        public var recursive: Bool

        public init(mode: Int = 0o755, recursive: Bool = false) {
            self.ownerRead = (mode & 0o400) != 0
            self.ownerWrite = (mode & 0o200) != 0
            self.ownerExecute = (mode & 0o100) != 0

            self.groupRead = (mode & 0o040) != 0
            self.groupWrite = (mode & 0o020) != 0
            self.groupExecute = (mode & 0o010) != 0

            self.otherRead = (mode & 0o004) != 0
            self.otherWrite = (mode & 0o002) != 0
            self.otherExecute = (mode & 0o001) != 0

            self.setUID = (mode & 0o4000) != 0
            self.setGID = (mode & 0o2000) != 0
            self.sticky = (mode & 0o1000) != 0

            self.recursive = recursive
        }

        public var mode: Int {
            let flags: [(Bool, Int)] = [
                (setUID, 0o4000), (setGID, 0o2000), (sticky, 0o1000),
                (ownerRead, 0o400), (ownerWrite, 0o200), (ownerExecute, 0o100),
                (groupRead, 0o040), (groupWrite, 0o020), (groupExecute, 0o010),
                (otherRead, 0o004), (otherWrite, 0o002), (otherExecute, 0o001),
            ]
            return flags.reduce(0) { $1.0 ? ($0 | $1.1) : $0 }
        }

        public var octalString: String {
            String(format: "%04o", mode)
        }

        public var symbolicString: String {
            triad(ownerRead, ownerWrite, ownerExecute, special: setUID, lower: "s", upper: "S")
                + triad(groupRead, groupWrite, groupExecute, special: setGID, lower: "s", upper: "S")
                + triad(otherRead, otherWrite, otherExecute, special: sticky, lower: "t", upper: "T")
        }

        private func triad(_ r: Bool, _ w: Bool, _ x: Bool, special: Bool, lower: String, upper: String) -> String {
            let exec = special ? (x ? lower : upper) : (x ? "x" : "-")
            return Self.rwxChar(r, "r") + Self.rwxChar(w, "w") + exec
        }

        private static func rwxChar(_ on: Bool, _ ch: String) -> String { on ? ch : "-" }
    }

    public let targets: [FileEntry]
    public private(set) var state: PermissionState
    private let onApply: (PermissionState) -> Void

    // UI Controls
    /// The mode as octal digits; typing 3 (755) or 4 (4755) digits sets the checkboxes.
    public let octalField = NSTextField(string: "0755")
    private let symbolicLabel = NSTextField(labelWithString: "-rwxr-xr-x")
    /// The digit under Owner, Group, Others and next to Special.
    private let ownerDigit = NSTextField(labelWithString: "7")
    private let groupDigit = NSTextField(labelWithString: "5")
    private let otherDigit = NSTextField(labelWithString: "5")
    private let specialDigit = NSTextField(labelWithString: "0")

    // Checkboxes
    public let cbOwnerRead = NSButton(checkboxWithTitle: "Read (r)", target: nil, action: nil)
    public let cbOwnerWrite = NSButton(checkboxWithTitle: "Write (w)", target: nil, action: nil)
    public let cbOwnerExec = NSButton(checkboxWithTitle: "Execute (x)", target: nil, action: nil)

    public let cbGroupRead = NSButton(checkboxWithTitle: "Read (r)", target: nil, action: nil)
    public let cbGroupWrite = NSButton(checkboxWithTitle: "Write (w)", target: nil, action: nil)
    public let cbGroupExec = NSButton(checkboxWithTitle: "Execute (x)", target: nil, action: nil)

    public let cbOtherRead = NSButton(checkboxWithTitle: "Read (r)", target: nil, action: nil)
    public let cbOtherWrite = NSButton(checkboxWithTitle: "Write (w)", target: nil, action: nil)
    public let cbOtherExec = NSButton(checkboxWithTitle: "Execute (x)", target: nil, action: nil)

    public let cbSetUID = NSButton(checkboxWithTitle: "SetUID (s)", target: nil, action: nil)
    public let cbSetGID = NSButton(checkboxWithTitle: "SetGID (s)", target: nil, action: nil)
    public let cbSticky = NSButton(checkboxWithTitle: "Sticky bit (t)", target: nil, action: nil)

    public let cbRecursive = NSButton(checkboxWithTitle: "Include subfolders and files (recursive)", target: nil, action: nil)

    private var presetChips: [(mode: Int, button: NSButton, title: String, sub: String)] = []

    public init(targets: [FileEntry], initialMode: Int? = nil, onApply: @escaping (PermissionState) -> Void) {
        self.targets = targets
        self.onApply = onApply
        let mode = initialMode ?? targets.first?.permissions ?? 0o755
        self.state = PermissionState(mode: mode)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 420),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: true
        )
        window.title = AppWindows.title("Change permissions")
        AppWindows.style(window)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.contentView = build()
        syncStateToUI()
        AppWindows.fitToContent(window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    public func present() {
        guard let window = window else { return }
        AppWindows.place(window)
        window.makeKeyAndOrderFront(nil)
    }

    private func makeHeaderRow() -> NSStackView {
        let heading = NSTextField(labelWithString: "Permissions")
        heading.font = .systemFont(ofSize: 20, weight: .semibold)

        let targetDesc = targets.count == 1 ? targets[0].name : "\(targets.count) selected items"
        let targetLabel = NSTextField(labelWithString: targetDesc)
        targetLabel.font = .systemFont(ofSize: 14)
        targetLabel.textColor = .secondaryLabelColor
        targetLabel.lineBreakMode = .byTruncatingMiddle
        targetLabel.toolTip = targetDesc
        targetLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let headerText = NSStackView(views: [heading, targetLabel])
        headerText.orientation = .vertical
        headerText.alignment = .leading
        headerText.spacing = 2

        symbolicLabel.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        symbolicLabel.textColor = .secondaryLabelColor
        symbolicLabel.setContentHuggingPriority(.required, for: .horizontal)

        octalField.font = .monospacedSystemFont(ofSize: 26, weight: .medium)
        octalField.alignment = .center
        octalField.isBezeled = false
        octalField.isBordered = false
        octalField.drawsBackground = false
        octalField.focusRingType = .none
        octalField.delegate = self
        octalField.toolTip = "Type the mode: 3 digits (755) or 4 with the special bits (4755)"
        octalField.setAccessibilityLabel("Mode in octal")
        // The field sits in a rounded box tall enough for its large digits.
        let octalBox = makeMatrixCard(isDark: NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
        octalBox.cornerRadius = 8
        pin(octalField, in: octalBox, insets: NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 10))
        octalBox.widthAnchor.constraint(equalToConstant: 110).isActive = true
        octalBox.heightAnchor.constraint(equalToConstant: 46).isActive = true
        octalField.centerYAnchor.constraint(equalTo: octalBox.centerYAnchor).isActive = true

        let badgeStack = NSStackView(views: [symbolicLabel, octalBox])
        badgeStack.spacing = 14
        badgeStack.alignment = .centerY

        let topRow = NSStackView(views: [headerText, NSView(), badgeStack])
        topRow.alignment = .centerY
        topRow.spacing = 16
        return topRow
    }

    private func makeColHeader(_ text: String, align: NSTextAlignment = .center) -> NSTextField {
        let lbl = NSTextField(labelWithString: text)
        lbl.font = .systemFont(ofSize: 13)
        lbl.textColor = .secondaryLabelColor
        lbl.alignment = align
        return lbl
    }

    /// "Owner" with its digit under it.
    private func makeClassHeader(_ text: String, digit: NSTextField) -> NSStackView {
        digit.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        digit.textColor = .labelColor
        let stack = NSStackView(views: [makeColHeader(text), digit])
        stack.orientation = .vertical
        stack.spacing = 0
        return stack
    }

    /// "Read (r)": the word, then the letter in monospace.
    private func makeRowLabel(_ text: String, _ letter: String) -> NSTextField {
        let attr = NSMutableAttributedString(string: text + " ", attributes: [
            .font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.labelColor,
        ])
        attr.append(NSAttributedString(string: "(\(letter))", attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .regular), .foregroundColor: NSColor.secondaryLabelColor,
        ]))
        return NSTextField(labelWithAttributedString: attr)
    }

    private func configureMatrixBoxes() {
        let matrixBoxes = [
            (cbOwnerRead, "Owner Read"), (cbOwnerWrite, "Owner Write"), (cbOwnerExec, "Owner Execute"),
            (cbGroupRead, "Group Read"), (cbGroupWrite, "Group Write"), (cbGroupExec, "Group Execute"),
            (cbOtherRead, "Others Read"), (cbOtherWrite, "Others Write"), (cbOtherExec, "Others Execute"),
            (cbSetUID, "SetUID"), (cbSetGID, "SetGID"), (cbSticky, "Sticky bit"),
        ]
        for (b, accLabel) in matrixBoxes {
            b.title = ""
            b.target = self
            b.action = #selector(checkboxChanged)
            b.setAccessibilityLabel(accLabel)
        }
    }

    private func makeMatrixCard(isDark: Bool) -> NSBox {
        let card = NSBox()
        card.boxType = .custom
        card.borderWidth = 1
        card.cornerRadius = 10
        card.borderColor = AppWindows.Palette.cardBorder
        card.fillColor = AppWindows.Palette.card
        card.titlePosition = .noTitle
        card.contentViewMargins = .zero
        return card
    }

    /// Fills `box` with `view` (NSBox lays out its own content view; constraints go inside it).
    private func pin(_ view: NSView, in box: NSBox, insets: NSEdgeInsets = NSEdgeInsets()) {
        guard let content = box.contentView else { return }
        view.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: insets.left),
            view.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -insets.right),
            view.topAnchor.constraint(greaterThanOrEqualTo: content.topAnchor, constant: insets.top),
            view.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -insets.bottom),
        ])
        if insets.top == 0 && insets.bottom == 0 {
            view.topAnchor.constraint(equalTo: content.topAnchor).isActive = true
            view.bottomAnchor.constraint(equalTo: content.bottomAnchor).isActive = true
        }
    }

    private static let classColumnWidth: CGFloat = 62
    private static let rowHeight: CGFloat = 30

    /// Owner / Group / Others × Read / Write / Execute, lines between the rows, the Special row
    /// on a tinted band.
    private func makeMatrix(isDark: Bool) -> NSView {
        func line(dashed: Bool = false) -> NSBox {
            let l = NSBox()
            l.boxType = .custom
            l.borderWidth = 0
            l.fillColor = isDark ? NSColor(white: 1, alpha: dashed ? 0.18 : 0.08) : NSColor(white: 0, alpha: dashed ? 0.14 : 0.07)
            l.heightAnchor.constraint(equalToConstant: 1).isActive = true
            return l
        }
        func row(_ label: NSView, _ cells: [NSView]) -> NSStackView {
            label.widthAnchor.constraint(equalToConstant: 96).isActive = true
            for c in cells { c.widthAnchor.constraint(equalToConstant: Self.classColumnWidth).isActive = true }
            let r = NSStackView(views: [label] + cells)
            r.spacing = 0
            r.alignment = .centerY
            r.edgeInsets = NSEdgeInsets(top: 0, left: 14, bottom: 0, right: 8)
            r.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.rowHeight).isActive = true
            return r
        }
        func centered(_ v: NSView) -> NSView {
            // Centred under the column heading, like the Special checkboxes over their captions.
            let wrap = NSStackView(views: [v])
            wrap.orientation = .vertical
            wrap.alignment = .centerX
            return wrap
        }
        let header = row(NSView(), [makeClassHeader("Owner", digit: ownerDigit), makeClassHeader("Group", digit: groupDigit),
                                    makeClassHeader("Others", digit: otherDigit)])
        let read = row(makeRowLabel("Read", "r"), [cbOwnerRead, cbGroupRead, cbOtherRead].map(centered))
        let write = row(makeRowLabel("Write", "w"), [cbOwnerWrite, cbGroupWrite, cbOtherWrite].map(centered))
        let exec = row(makeRowLabel("Execute", "x"), [cbOwnerExec, cbGroupExec, cbOtherExec].map(centered))

        let specialTitle = NSTextField(labelWithString: "Special")
        specialTitle.font = .systemFont(ofSize: 14, weight: .semibold)
        specialDigit.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        specialDigit.textColor = .secondaryLabelColor
        let specialLabel = NSStackView(views: [specialTitle, specialDigit])
        specialLabel.spacing = 12
        func special(_ box: NSButton, _ caption: String) -> NSView {
            let c = NSTextField(labelWithString: caption)
            c.font = .systemFont(ofSize: 11)
            c.textColor = .secondaryLabelColor
            let s = NSStackView(views: [box, c])
            s.orientation = .vertical
            s.spacing = 2
            return s
        }
        let specialRow = row(specialLabel, [special(cbSetUID, "SetUID"), special(cbSetGID, "SetGID"), special(cbSticky, "Sticky")])
        let band = NSBox()
        band.boxType = .custom
        band.borderWidth = 0
        band.fillColor = isDark ? NSColor(white: 1, alpha: 0.04) : NSColor(srgbRed: 249/255, green: 248/255, blue: 245/255, alpha: 1)
        band.contentViewMargins = .zero
        band.titlePosition = .noTitle
        specialRow.edgeInsets.top = 6
        specialRow.edgeInsets.bottom = 6
        pin(specialRow, in: band)

        let stack = NSStackView(views: [header, line(), read, line(), write, line(), exec, line(dashed: true), band])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        header.edgeInsets.top = 8
        header.edgeInsets.bottom = 4
        for v in [header, read, write, exec, band] as [NSView] {
            v.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        for v in stack.arrangedSubviews where v is NSBox && v !== band {
            v.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        return stack
    }

    /// The presets, two columns: "755 Programs" (number in monospace).
    private func makePresets() -> NSView {
        let presetsTitle = makeColHeader("Presets", align: .left)
        func makeChip(_ mode: Int, _ title: String, _ sub: String, _ tip: String, _ action: Selector) -> NSButton {
            let b = NSButton(title: "\(title) \(sub)", target: self, action: action)
            b.bezelStyle = .rounded
            b.toolTip = tip
            presetChips.append((mode, b, title, sub))
            return b
        }
        let p755 = makeChip(0o755, "755", "Programs", "Owner can edit/enter; everyone else can view and execute.", #selector(preset755Pressed))
        let p644 = makeChip(0o644, "644", "Files", "Owner can edit; everyone else can view.", #selector(preset644Pressed))
        let p600 = makeChip(0o600, "600", "Private", "Only owner can read & write.", #selector(preset600Pressed))
        let p444 = makeChip(0o444, "444", "Read-only", "Strictly read-only for everyone.", #selector(preset444Pressed))
        let p777 = makeChip(0o777, "777", "Everyone", "Full read, write, and execute for everyone.", #selector(preset777Pressed))
        let p000 = makeChip(0o000, "000", "None", "Zero permissions for everybody.", #selector(preset000Pressed))
        let rows = [[p755, p644], [p600, p444], [p777, p000]].map { pair -> NSStackView in
            for b in pair { b.widthAnchor.constraint(equalToConstant: 118).isActive = true }
            let row = NSStackView(views: pair)
            row.spacing = 8
            return row
        }
        let stack = NSStackView(views: [presetsTitle] + rows)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        return stack
    }

    private func build() -> NSView {
        let isDark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let topRow = makeHeaderRow()
        configureMatrixBoxes()
        let card = makeMatrixCard(isDark: isDark)
        let matrix = makeMatrix(isDark: isDark)
        let divider = NSBox()
        divider.boxType = .custom
        divider.borderWidth = 0
        divider.fillColor = isDark ? NSColor(white: 1, alpha: 0.08) : NSColor(white: 0, alpha: 0.07)
        divider.widthAnchor.constraint(equalToConstant: 1).isActive = true
        let presets = makePresets()
        let presetsWrap = NSStackView(views: [presets])
        presetsWrap.edgeInsets = NSEdgeInsets(top: 0, left: 20, bottom: 0, right: 10)
        let cardContent = NSStackView(views: [matrix, divider, presetsWrap])
        cardContent.spacing = 0
        cardContent.alignment = .centerY
        cardContent.distribution = .fill
        divider.heightAnchor.constraint(equalTo: cardContent.heightAnchor).isActive = true
        matrix.heightAnchor.constraint(equalTo: cardContent.heightAnchor).isActive = true
        pin(cardContent, in: card)

        cbRecursive.target = self
        cbRecursive.action = #selector(checkboxChanged)
        cbRecursive.title = "Include subfolders and files (recursive)"
        let hasFolder = targets.contains { $0.kind == .directory }
        cbRecursive.isHidden = !hasFolder

        let applyButton = NSButton(title: "Apply", target: self, action: #selector(applyPressed))
        applyButton.bezelStyle = .rounded
        applyButton.keyEquivalent = "\r"
        applyButton.bezelColor = AppWindows.accent
        applyButton.widthAnchor.constraint(greaterThanOrEqualToConstant: AppWindows.Layout.buttonMinWidth).isActive = true

        let cancelButton = NSButton(title: "Cancel", target: self, action: #selector(cancelPressed))
        cancelButton.bezelStyle = .rounded
        cancelButton.keyEquivalent = "\u{1b}"
        cancelButton.widthAnchor.constraint(greaterThanOrEqualToConstant: AppWindows.Layout.buttonMinWidth).isActive = true

        // "Recursive" (folders only) on the buttons' row: no extra line under the card.
        let buttonRow = NSStackView(views: (hasFolder ? [cbRecursive] : []) + [NSView(), cancelButton, applyButton])
        buttonRow.spacing = 12
        buttonRow.alignment = .centerY

        let views: [NSView] = [topRow, card, buttonRow]

        let m = AppWindows.Layout.margin
        let mainStack = NSStackView(views: views)
        mainStack.orientation = .vertical
        mainStack.alignment = .leading
        mainStack.spacing = 18
        mainStack.edgeInsets = NSEdgeInsets(top: m, left: m, bottom: m, right: m)
        mainStack.translatesAutoresizingMaskIntoConstraints = false

        let root = NSView()
        root.addSubview(mainStack)
        NSLayoutConstraint.activate([
            mainStack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            mainStack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            mainStack.topAnchor.constraint(equalTo: root.topAnchor),
            mainStack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            root.widthAnchor.constraint(equalToConstant: 640),
            topRow.widthAnchor.constraint(equalTo: mainStack.widthAnchor, constant: -m * 2),
            card.widthAnchor.constraint(equalTo: mainStack.widthAnchor, constant: -m * 2),
            buttonRow.widthAnchor.constraint(equalTo: mainStack.widthAnchor, constant: -m * 2),
        ])

        if let window = window {
            AppWindows.setTabOrder([
                octalField,
                cbOwnerRead, cbGroupRead, cbOtherRead,
                cbOwnerWrite, cbGroupWrite, cbOtherWrite,
                cbOwnerExec, cbGroupExec, cbOtherExec,
                cbSetUID, cbSetGID, cbSticky,
                cancelButton, applyButton
            ], in: window)
        }
        return root
    }

    // MARK: Typing the mode

    /// "755" or "4755" (only 0–7, 3 or 4 digits) as a mode; nil otherwise.
    public static func mode(fromOctal text: String) -> Int? {
        guard (3...4).contains(text.count), text.allSatisfy({ ("0"..."7").contains($0) }) else { return nil }
        return Int(text, radix: 8)
    }

    /// Keeps only octal digits (at most 4) and applies a complete mode as it is typed.
    public func controlTextDidChange(_ obj: Notification) {
        let typed = octalField.stringValue
        let digits = String(typed.filter { ("0"..."7").contains($0) }.prefix(4))
        if digits != typed { octalField.stringValue = digits }
        guard let mode = Self.mode(fromOctal: digits) else { return }
        state = PermissionState(mode: mode, recursive: cbRecursive.state == .on)
        syncStateToUI(keepField: true)
    }

    /// Leaving the field shows the mode in full again (also after an incomplete entry).
    public func controlTextDidEndEditing(_ obj: Notification) {
        octalField.stringValue = state.octalString
    }

    private func syncStateToUI(keepField: Bool = false) {
        let pairs: [(NSButton, Bool)] = [
            (cbOwnerRead, state.ownerRead), (cbOwnerWrite, state.ownerWrite), (cbOwnerExec, state.ownerExecute),
            (cbGroupRead, state.groupRead), (cbGroupWrite, state.groupWrite), (cbGroupExec, state.groupExecute),
            (cbOtherRead, state.otherRead), (cbOtherWrite, state.otherWrite), (cbOtherExec, state.otherExecute),
            (cbSetUID, state.setUID), (cbSetGID, state.setGID), (cbSticky, state.sticky),
            (cbRecursive, state.recursive),
        ]
        for (button, on) in pairs { button.state = on ? .on : .off }
        if !keepField { octalField.stringValue = state.octalString }
        updateLabels()
    }

    /// The symbolic form, the class digits and the presets follow the state.
    private func updateLabels() {
        symbolicLabel.stringValue = state.symbolicString
        let digits = Array(state.octalString)
        for (label, digit) in zip([specialDigit, ownerDigit, groupDigit, otherDigit], digits) { label.stringValue = String(digit) }
        updatePresetChips()
    }

    private func updatePresetChips() {
        for chip in presetChips {
            let active = chip.mode == state.mode
            // Bold accent text marks the current one (a bezel colour only shows in the key window).
            let attr = NSMutableAttributedString(string: "\(chip.title) ", attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 13, weight: active ? .bold : .semibold),
                .foregroundColor: active ? AppWindows.accent : NSColor.secondaryLabelColor,
            ])
            attr.append(NSAttributedString(string: chip.sub, attributes: [
                .font: NSFont.systemFont(ofSize: 13, weight: active ? .bold : .regular),
                .foregroundColor: active ? AppWindows.accent : NSColor.labelColor,
            ]))
            chip.button.attributedTitle = attr
        }
    }

    @objc private func checkboxChanged() {
        state.ownerRead = cbOwnerRead.state == .on
        state.ownerWrite = cbOwnerWrite.state == .on
        state.ownerExecute = cbOwnerExec.state == .on

        state.groupRead = cbGroupRead.state == .on
        state.groupWrite = cbGroupWrite.state == .on
        state.groupExecute = cbGroupExec.state == .on

        state.otherRead = cbOtherRead.state == .on
        state.otherWrite = cbOtherWrite.state == .on
        state.otherExecute = cbOtherExec.state == .on

        state.setUID = cbSetUID.state == .on
        state.setGID = cbSetGID.state == .on
        state.sticky = cbSticky.state == .on

        state.recursive = cbRecursive.state == .on

        octalField.stringValue = state.octalString
        updateLabels()
    }

    @objc private func preset755Pressed() {
        state = PermissionState(mode: 0o755, recursive: cbRecursive.state == .on)
        syncStateToUI()
    }

    @objc private func preset644Pressed() {
        state = PermissionState(mode: 0o644, recursive: cbRecursive.state == .on)
        syncStateToUI()
    }

    @objc private func preset600Pressed() {
        state = PermissionState(mode: 0o600, recursive: cbRecursive.state == .on)
        syncStateToUI()
    }

    @objc private func preset444Pressed() {
        state = PermissionState(mode: 0o444, recursive: cbRecursive.state == .on)
        syncStateToUI()
    }

    @objc private func preset777Pressed() {
        state = PermissionState(mode: 0o777, recursive: cbRecursive.state == .on)
        syncStateToUI()
    }

    @objc private func preset000Pressed() {
        state = PermissionState(mode: 0o000, recursive: cbRecursive.state == .on)
        syncStateToUI()
    }

    @objc private func applyPressed() {
        // A mode typed but not yet confirmed counts (Return in the field presses Apply).
        if let mode = Self.mode(fromOctal: octalField.stringValue), mode != state.mode {
            state = PermissionState(mode: mode, recursive: cbRecursive.state == .on)
        }
        onApply(state)
        close()
    }

    @objc private func cancelPressed() {
        close()
    }
}
