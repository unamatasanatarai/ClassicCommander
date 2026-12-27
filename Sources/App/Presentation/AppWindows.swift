import AppKit

/// What every ClassicCommander window shares: titles that start with the app name (so window
/// managers such as yabai can match them, see docs/yabai.md), and the colour scheme of the main window.
enum AppWindows {
    /// Between the app name and a window's own name: "ClassicCommander - Find Files".
    static let separator = " - "

    /// The main window's title; every other window starts with it and `separator`.
    static var appTitle: String { AppConfig.appName }

    /// "ClassicCommander - <name>".
    static func title(_ name: String) -> String { appTitle + separator + name }

    /// The window colour of the current theme (Options → Color, "Window / status bars").
    private(set) static var chrome: NSColor = Theme.standard.chrome.nsColor

    /// Light or dark controls, whichever reads on the theme's window colour (the panels draw their own colours).
    static func appearance(for theme: Theme) -> NSAppearance? {
        NSAppearance(named: theme.chrome.luminance > 0.4 ? .aqua : .darkAqua)
    }

    /// Makes every window, dialog, menu and alert follow `theme`, now and when opened later.
    static func apply(_ theme: Theme) {
        // Use macOS Blue (4) for native system focus rings/controls app-wide.
        UserDefaults.standard.set(4, forKey: "AppleAccentColor")
        chrome = theme.chrome.nsColor
        accent = theme.accent.nsColor
        NSApp.appearance = appearance(for: theme)
        styleButtonsWhenShown()
        for window in NSApp.windows where window.title.hasPrefix(appTitle) {
            style(window)
            styleButtons(in: window)
        }
    }

    /// The commander window; other windows open centred on it.
    static weak var mainWindow: NSWindow?

    /// Centres a window that is about to open on the main window, moved (and shrunk) as needed
    /// to fit on that screen. Windows already on screen stay where they are.
    static func place(_ window: NSWindow) {
        guard !window.isVisible else { return }
        styleButtons(in: window)
        let main = mainWindow?.isVisible == true ? mainWindow : nil
        let screen = (main?.screen ?? NSScreen.main)?.visibleFrame
        if let anchor = main?.frame ?? screen {
            window.setFrame(centered(window.frame, on: anchor, within: screen), display: false)
        }
    }

    /// `frame` centred on `anchor`, then kept inside `screen` (when given).
    static func centered(_ frame: NSRect, on anchor: NSRect, within screen: NSRect?) -> NSRect {
        var f = frame
        f.origin = NSPoint(x: (anchor.midX - f.width / 2).rounded(), y: (anchor.midY - f.height / 2).rounded())
        guard let s = screen else { return f }
        f.size = NSSize(width: min(f.width, s.width), height: min(f.height, s.height))
        f.origin.x = min(max(f.origin.x, s.minX), s.maxX - f.width)
        f.origin.y = min(max(f.origin.y, s.minY), s.maxY - f.height)
        return f
    }

    /// Gives a window its colour: the main window takes the theme's window colour (it frames the
    /// panels and status bars), every other window — dialogs, tools, progress — the one bright
    /// dialog surface (`Palette.surface`), so they all look alike whatever the theme.
    static func style(_ window: NSWindow) {
        window.backgroundColor = window === mainWindow ? chrome : Palette.surface
    }

    /// The colours every window except the main one shares: a light grey surface with white cards
    /// on it (or their dark counterparts when the theme's appearance is dark).
    enum Palette {
        static var isDark: Bool {
            NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        }

        /// The window background.
        static var surface: NSColor {
            isDark ? NSColor(srgbRed: 36 / 255, green: 36 / 255, blue: 38 / 255, alpha: 1)
                   : NSColor(srgbRed: 244 / 255, green: 244 / 255, blue: 244 / 255, alpha: 1)
        }

        /// A recessed panel on the surface (alert detail lists).
        static var panel: NSColor {
            isDark ? NSColor(srgbRed: 48 / 255, green: 48 / 255, blue: 52 / 255, alpha: 1)
                   : NSColor(srgbRed: 233 / 255, green: 233 / 255, blue: 233 / 255, alpha: 1)
        }

        /// A raised card on the surface.
        static var card: NSColor { isDark ? NSColor(white: 0.18, alpha: 1) : .white }

        /// The hairline around a card.
        static var cardBorder: NSColor {
            isDark ? NSColor(white: 1, alpha: 0.14) : NSColor(srgbRed: 214 / 255, green: 214 / 255, blue: 214 / 255, alpha: 1)
        }

        /// A line between rows or columns inside a card (Chmod's matrix).
        static var rule: NSColor { isDark ? NSColor(white: 1, alpha: 0.08) : NSColor(white: 0, alpha: 0.07) }

        /// A dashed, stronger line inside a card (Chmod's matrix, above the Special row).
        static var strongRule: NSColor { isDark ? NSColor(white: 1, alpha: 0.18) : NSColor(white: 0, alpha: 0.14) }

        /// A tinted band across a card, setting a row apart (Chmod's Special row).
        static var band: NSColor {
            isDark ? NSColor(white: 1, alpha: 0.04) : NSColor(srgbRed: 249 / 255, green: 248 / 255, blue: 245 / 255, alpha: 1)
        }

        /// A key pill's text (Shortcuts), and its quieter parts (the × that removes it).
        static var pillText: NSColor {
            isDark ? NSColor(srgbRed: 0.92, green: 0.92, blue: 0.94, alpha: 1) : NSColor(srgbRed: 0.12, green: 0.12, blue: 0.13, alpha: 1)
        }
        static var pillMute: NSColor {
            isDark ? NSColor(srgbRed: 0.65, green: 0.65, blue: 0.68, alpha: 1) : NSColor(srgbRed: 0.40, green: 0.40, blue: 0.43, alpha: 1)
        }
    }

    // MARK: Buttons

    private static var keyObserver: NSObjectProtocol?
    private static var buttonNavMonitor: Any?
    private static var closeObserver: NSObjectProtocol?

    /// Every window's buttons get the one button style (`styleButtons`) when the window becomes key,
    /// so windows built anywhere, and buttons added after they were built, all look the same.
    static func styleButtonsWhenShown() {
        if keyObserver == nil {
            keyObserver = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil,
                                                                 queue: .main) { note in
                if let window = note.object as? NSWindow {
                    styleButtons(in: window)
                    Translator.translate(window)
                    ActiveButton.focusActive(in: window)
                }
            }
            // A dialog opens again on its main action, not on the button pressed last time.
            closeObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil,
                                                                   queue: .main) { note in
                if let window = note.object as? NSWindow { ActiveButton.reset(in: window) }
            }
        }
        if buttonNavMonitor == nil {
            buttonNavMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                guard let window = event.window, window !== mainWindow else { return event }
                return handleDialogKey(event, in: window) ? nil : event
            }
        }
    }

    /// Keys every dialog shares: ↓ opens a combo's list, Return presses the active button, the
    /// arrows move between buttons. Tab is left to AppKit; the button it lands on becomes active.
    /// True when the key was used up.
    static func handleDialogKey(_ event: NSEvent, in window: NSWindow) -> Bool {
        if openComboList(event, in: window) { return true }
        if ActiveButton.handleReturn(event, in: window) { return true }
        if handleButtonNav(event, in: window) { return true }
        if event.keyCode == KeyCode.tab {
            // After AppKit has moved the focus (next pass of the run loop, also inside modal dialogs).
            RunLoop.main.perform(inModes: [.common, .modalPanel]) { ActiveButton.followFocus(in: window) }
        }
        return false
    }

    /// ↓ or ⌥↓ while typing in a combo box opens our list (`ComboList`) instead of AppKit's.
    static func openComboList(_ event: NSEvent, in window: NSWindow) -> Bool {
        guard event.keyCode == KeyCode.down,
              event.modifierFlags.intersection([.command, .control, .shift]).isEmpty,
              let combo = (window.firstResponder as? NSTextView)?.delegate as? NSComboBox,
              combo.cell is SquareComboBoxCell, !combo.usesDataSource else { return false }
        return ComboList.open(for: combo) != nil
    }

    /// Moves focus between visible, enabled push buttons using Arrow keys
    /// whenever a button currently has focus (or no text/table control has focus).
    @discardableResult
    static func handleButtonNav(_ event: NSEvent, in window: NSWindow) -> Bool {
        guard !isTextOrTableResponder(window.firstResponder),
              event.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return false }
        let currentButton = (window.firstResponder as? NSButton).flatMap { isPushButton($0) ? $0 : nil }
        return navigateByArrow(keyCode: event.keyCode, from: currentButton, in: window)
    }

    /// From the focused button, or else from the active one (which takes the focus first when it
    /// can; a disabled one is only a starting point).
    private static func navigateByArrow(keyCode: UInt16, from current: NSButton?, in window: NSWindow) -> Bool {
        guard let direction = arrowDirection(for: keyCode) else { return false }
        if let current = current { return moveButtonFocus(from: current, in: window, direction: direction) }
        if let active = ActiveButton.active(in: window) {
            if active.isEnabled {
                window.makeFirstResponder(active)
                return true
            }
            if moveButtonFocus(from: active, in: window, direction: direction) { return true }
        }
        return focusInitialOrFirstButton(in: window)
    }

    private static func isTextOrTableResponder(_ responder: NSResponder?) -> Bool {
        responder is NSText || responder is NSTextView || responder is NSTableView || responder is NSComboBox
    }

    private static func focusInitialOrFirstButton(in window: NSWindow) -> Bool {
        if let initial = window.initialFirstResponder as? NSButton, isPushButton(initial), initial.isEnabled {
            window.makeFirstResponder(initial)
            ActiveButton.setActive(initial)
            return true
        }
        if let root = window.contentView, let first = firstPushButton(in: root) {
            window.makeFirstResponder(first)
            ActiveButton.setActive(first)
            return true
        }
        return false
    }

    private static let arrowDirections: [UInt16: (dx: CGFloat, dy: CGFloat)] = [
        123: (-1, 0), // Left
        124: (1, 0),  // Right
        125: (0, -1), // Down
        126: (0, 1),  // Up
    ]

    private static func arrowDirection(for keyCode: UInt16) -> (dx: CGFloat, dy: CGFloat)? {
        arrowDirections[keyCode]
    }

    private static func firstPushButton(in view: NSView) -> NSButton? {
        guard !view.isHidden else { return nil }
        if let b = view as? NSButton, isPushButton(b), b.isEnabled { return b }
        for sub in view.subviews {
            if let found = firstPushButton(in: sub) { return found }
        }
        return nil
    }

    static func moveButtonFocus(from current: NSButton, in window: NSWindow, direction: (dx: CGFloat, dy: CGFloat)) -> Bool {
        guard let root = window.contentView else { return false }
        var buttons: [NSButton] = []
        collectEnabledPushButtons(in: root, into: &buttons)
        let curRect = current.convert(current.bounds, to: nil)
        let curCenter = NSPoint(x: curRect.midX, y: curRect.midY)
        let best = buttons.compactMap { candidate -> (button: NSButton, score: CGFloat)? in
            guard candidate !== current else { return nil }
            let r = candidate.convert(candidate.bounds, to: nil)
            return directionalScore(dx: r.midX - curCenter.x, dy: r.midY - curCenter.y, direction: direction).map { (candidate, $0) }
        }.min { $0.score < $1.score }
        guard let target = best?.button else { return false }
        window.makeFirstResponder(target)
        ActiveButton.setActive(target)
        return true
    }

    private static func collectEnabledPushButtons(in view: NSView, into buttons: inout [NSButton]) {
        guard !view.isHidden else { return }
        if let b = view as? NSButton, isPushButton(b), b.isEnabled { buttons.append(b) }
        for subview in view.subviews { collectEnabledPushButtons(in: subview, into: &buttons) }
    }

    private static func directionalScore(dx: CGFloat, dy: CGFloat, direction: (dx: CGFloat, dy: CGFloat)) -> CGFloat? {
        let primary = dx * direction.dx + dy * direction.dy
        guard primary > 4 else { return nil }
        let perp = abs(dx * direction.dy + dy * direction.dx)
        return primary + perp * 3.0
    }

    static func styleButtons(in window: NSWindow) {
        if let root = window.contentView?.superview ?? window.contentView { styleButtons(in: root) }
    }

    /// Global design tokens (matching the unified dialog & control palette).
    private(set) static var accent = Theme.standard.accent.nsColor   // #0a63e0 by default
    static let danger = NSColor(srgbRed: 197 / 255, green: 34 / 255, blue: 31 / 255, alpha: 1)   // #c5221f
    static let errorText = NSColor(srgbRed: 179 / 255, green: 38 / 255, blue: 30 / 255, alpha: 1) // #b3261e

    /// Unified layout metrics shared across all windows, dialogs, and popups.
    enum Layout {
        /// The space around the content of every alert, dialog, prompt and popup window.
        static let margin: CGFloat = 20
        static let sectionSpacing: CGFloat = 12
        static let controlSpacing: CGFloat = 8
        static let buttonMinWidth: CGFloat = 88
        /// Between the rows of a form grid (`UI.formGrid`).
        static let formRowSpacing: CGFloat = 8
        /// Between a form grid's label column and its control column.
        static let formColumnSpacing: CGFloat = 10
        /// The rows of a list (`ListView`).
        static let rowHeight: CGFloat = 22
        /// The rows of a long list of files (Synchronize, Find Files results, Multi-Rename).
        static let compactRowHeight: CGFloat = 18
    }

    /// Makes the window exactly as tall as its content needs (wrapped text measured at the
    /// window's width), so the space under the buttons is the margin and nothing more.
    static func fitToContent(_ window: NSWindow) {
        guard let content = window.contentView else { return }
        let width = window.contentRect(forFrameRect: window.frame).width
        // Twice: wrapping labels learn their width in the first pass, their height in the second.
        for _ in 0..<2 {
            content.layoutSubtreeIfNeeded()
            window.setContentSize(NSSize(width: width, height: content.fittingSize.height))
        }
    }

    /// One look for every push button: square (`SquareButtonCell`), regular size, the regular system font;
    /// segmented controls and search fields are made square too (`squareCorners`).
    /// Buttons in the same stack, or the same grid column, are as wide as the widest of them.
    /// Checkboxes, radio buttons, pop-ups, toggle pills (`.recessed`), and compact icon-only
    /// buttons (`.regularSquare` with `.imageOnly`) are left alone; hidden views and the pages
    /// of tab views are included. Running it again changes nothing.
    static func styleButtons(in root: NSView) {
        var groups: [ObjectIdentifier: [NSButton]] = [:]
        var order: [ObjectIdentifier] = []
        collectPushButtons(in: root, groups: &groups, order: &order)
        for key in order { equalizeWidths(groups[key] ?? []) }
    }

    private static func collectPushButtons(in view: NSView, groups: inout [ObjectIdentifier: [NSButton]], order: inout [ObjectIdentifier]) {
        squareCorners(of: view)
        if let button = view as? NSButton, isPushButton(button) {
            stylePushButton(button)
            if let key = groupKey(of: button) {
                if groups[key] == nil { order.append(key) }
                groups[key, default: []].append(button)
            }
        }
        for subview in view.subviews { collectPushButtons(in: subview, groups: &groups, order: &order) }
        if let tabs = view as? NSTabView { collectTabPages(in: tabs, groups: &groups, order: &order) }
    }

    private static func collectTabPages(in tabs: NSTabView, groups: inout [ObjectIdentifier: [NSButton]], order: inout [ObjectIdentifier]) {
        for item in tabs.tabViewItems {
            if let page = item.view, page.superview == nil {
                collectPushButtons(in: page, groups: &groups, order: &order)
            }
        }
    }

    /// Segmented controls and search (or other rounded) fields take AppKit's square styles; buttons,
    /// pop-ups and combo boxes draw square themselves (`SquareControls`).
    static func squareCorners(of view: NSView) {
        if let field = view as? NSTextField { squareField(field) }
        if let grid = view as? NSGridView { alignOnBaselines(grid) }
        if let stack = view as? NSStackView { alignOnBaselines(stack) }
        if let scroll = view as? NSScrollView { SquareScrollBorder.adopt(scroll) }
        if let segments = view as? NSSegmentedControl, segments.segmentStyle != .smallSquare {
            segments.segmentStyle = .smallSquare
        }
    }

    /// A text field in the controls' font; secure fields draw square themselves, search and rounded
    /// fields take AppKit's square bezel.
    static func squareField(_ field: NSTextField) {
        matchControlFont(field)
        if let secure = field as? NSSecureTextField { SquareSecureTextField.adopt(secure) }
        if field.isBezeled, field.bezelStyle != .squareBezel, field.bezelStyle == .roundedBezel || field is NSSearchField {
            field.bezelStyle = .squareBezel
        }
    }

    /// Form grids line each label up with its control's text (first baselines). AppKit puts a row's
    /// views at the top, so a label beside a taller field or pop-up sits too high. Grids that place
    /// their rows themselves are left alone.
    static func alignOnBaselines(_ grid: NSGridView) {
        guard grid.rowAlignment == .none,
              (0..<grid.numberOfRows).allSatisfy({ grid.row(at: $0).yPlacement == .inherited && grid.row(at: $0).rowAlignment == .inherited })
        else { return }
        grid.rowAlignment = .firstBaseline
    }

    /// A row with a label, a checkbox or a radio button among other controls with text (fields, pop-ups,
    /// buttons, segments) lines them up on their text, not their middles. Empty spacer views may sit
    /// between them; rows with anything else (icons, lists) stay centred.
    static func alignOnBaselines(_ stack: NSStackView) {
        let views = stack.arrangedSubviews
        func hasText(_ view: NSView) -> Bool {
            view is NSTextField || view is NSButton || view is NSSegmentedControl || view is CompositeControl
        }
        func isSpacer(_ view: NSView) -> Bool { type(of: view) == NSView.self && view.subviews.isEmpty }
        func anchorsText(_ view: NSView) -> Bool {
            if let field = view as? NSTextField { return !field.isEditable }
            return ((view as? NSButton)?.cell as? SquareButtonCell)?.isToggle == true
        }
        guard stack.orientation == .horizontal, stack.alignment == .centerY,
              views.filter(hasText).count > 1, views.contains(where: anchorsText),
              views.allSatisfy({ hasText($0) || isSpacer($0) })
        else { return }
        stack.alignment = .firstBaseline
    }

    /// Text fields type in the same font as buttons, pop-ups and checkboxes: AppKit gives a new field the
    /// 12-point system font, the other controls 13. Fields given a font of their own (another size or
    /// face) keep it.
    static func matchControlFont(_ field: NSTextField) {
        // Set even when it is 13 already: a field with AppKit's default font draws its text a point
        // lower in the box than one given the same font (which centres it, as in the other boxes).
        guard field.isEditable, let font = field.font, [12, 13].contains(font.pointSize),
              font.fontName == NSFont.systemFont(ofSize: 12).fontName else { return }
        field.font = .systemFont(ofSize: NSFont.systemFontSize)
    }

    /// Push buttons are bordered: checkboxes and radio buttons are not (pop-ups are NSButtons too).
    static func isPushButton(_ button: NSButton) -> Bool {
        button.isBordered && !(button is NSPopUpButton)
    }

    static func stylePushButton(_ button: NSButton) {
        if shouldUseRoundedBezel(button) { button.bezelStyle = .rounded }
        button.controlSize = .regular
        // Titles drawn in their own colours (Synchronize's arrows) or with underlined mnemonics keep them.
        if !hasCustomTitleStyling(button.attributedTitle) {
            button.font = .systemFont(ofSize: NSFont.systemFontSize)
        }
    }

    private static func shouldUseRoundedBezel(_ button: NSButton) -> Bool {
        let isIconOnlySquare = button.bezelStyle == .regularSquare && button.imagePosition == .imageOnly
        return !isIconOnlySquare && button.bezelStyle != .recessed && button.bezelStyle != .inline
    }

    private static func hasCustomTitleStyling(_ title: NSAttributedString) -> Bool {
        guard title.length > 0 else { return false }
        let colour = title.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        if colour.map({ $0 != .controlTextColor }) ?? false { return true }
        var hasUnderline = false
        title.enumerateAttribute(.underlineStyle, in: NSRange(location: 0, length: title.length)) { val, _, stop in
            if let style = val as? Int, style != 0 { hasUnderline = true; stop.pointee = true }
        }
        return hasUnderline
    }

    /// Buttons side by side: the arranged views of one stack, or one column of a grid.
    static func groupKey(of button: NSButton) -> ObjectIdentifier? {
        if let stack = button.superview as? NSStackView, stack.arrangedSubviews.contains(button) {
            return ObjectIdentifier(stack)
        }
        if let grid = button.superview as? NSGridView, let column = grid.cell(for: button)?.column {
            return ObjectIdentifier(column)
        }
        return nil
    }

    static let equalWidthID = "AppWindows.equalWidth"

    /// At least as wide as the widest button of the group (below required: fixed widths win).
    static func equalizeWidths(_ buttons: [NSButton]) {
        let titled = buttons.filter { !$0.title.isEmpty }
        guard titled.count > 1 else { return }
        let width = titled.map(\.intrinsicContentSize.width).max() ?? 0
        for button in titled {
            if let old = button.constraints.first(where: { $0.identifier == equalWidthID }) {
                old.constant = width
                continue
            }
            let c = button.widthAnchor.constraint(greaterThanOrEqualToConstant: width)
            c.priority = NSLayoutConstraint.Priority(999)
            c.identifier = equalWidthID
            c.isActive = true
        }
    }

    // MARK: - Table Cells

    /// Wraps a label in an `NSTableCellView` so its text is vertically centred and padded in the row.
    static func centeredCell(_ label: NSTextField, leading: CGFloat = 4) -> NSTableCellView {
        let cell = NSTableCellView()
        cell.textField = label
        label.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: leading),
            label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -leading),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    // MARK: - Tab Navigation & Key View Order

    /// Sets a closed-loop tab key view navigation sequence for `views` in `window`.
    /// A composite control (`NumberField`, `PickerField`) is visited part by part.
    static func setTabOrder(_ views: [NSView], in window: NSWindow) {
        let validViews = keyViews(views.filter { !$0.isHidden }).filter { !$0.isHidden }
        guard !validViews.isEmpty else { return }
        window.autorecalculatesKeyViewLoop = false
        for i in 0..<(validViews.count - 1) {
            validViews[i].nextKeyView = validViews[i + 1]
        }
        validViews.last?.nextKeyView = validViews.first
        if window.initialFirstResponder == nil || window.initialFirstResponder === window.contentView {
            window.initialFirstResponder = validViews.first
        }
    }
}
