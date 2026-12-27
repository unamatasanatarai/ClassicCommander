import AppKit

/// Puts the current language (`L10n`) on windows and menus after they are built, so the code that
/// builds them keeps writing English. Each text's English original is remembered, so switching the
/// language back (or to another) works on views already translated; a text the code changes later
/// is taken as the new original.
enum Translator {
    /// English original and the text shown for it, per translated object.
    private static let originals = NSMapTable<NSObject, TextPair>.weakToStrongObjects()

    private final class TextPair {
        let english: String
        let shown: String
        init(english: String, shown: String) { self.english = english; self.shown = shown }
    }

    /// The text to show for `current`, the text now on `object`.
    static func translated(_ current: String, for object: NSObject) -> String {
        guard !current.isEmpty else { return current }
        let pair = originals.object(forKey: object)
        // Unchanged since the last pass: start again from the English; changed by the code: new English.
        let english = pair?.shown == current ? pair!.english : current
        let shown = L10n.tr(english)
        originals.setObject(TextPair(english: english, shown: shown), forKey: object)
        return shown
    }

    /// Marks a control whose texts are data (scheme names, folder names), never translated.
    static let keepAsIs = NSUserInterfaceItemIdentifier("Translator.keepAsIs")

    /// Every label, button title, menu choice, segment and placeholder under `view`.
    static func translate(_ view: NSView) {
        if view.identifier == keepAsIs { return }
        if let list = view as? PageList { list.relabel(); return }
        // Their rows are data (file names, commands), never interface text.
        if view is NSTableView || view is NSTextView { return }
        translateOwnTexts(view)
        for sub in view.subviews { translate(sub) }
    }

    /// The control's own texts (not its subviews').
    private static func translateOwnTexts(_ view: NSView) {
        switch view {
        case let popup as NSPopUpButton:
            if let menu = popup.menu { translate(menu) }
            popup.synchronizeTitleAndSelectedItem()
        case let segments as NSSegmentedControl:
            translateSegments(segments)
        case let button as NSButton:
            translateButton(button)
        case let field as NSTextField:
            translateField(field)
        default:
            break
        }
    }

    /// A button's title, unless it names its own colour (the green → / red ≠ toggles: symbols, not words).
    private static func translateButton(_ button: NSButton) {
        guard !button.title.isEmpty, (button.cell as? SquareButtonCell)?.hasOwnTitleColour != true else { return }
        let new = translated(button.title, for: button)
        if new != button.title { button.title = new }
    }

    private static func translateSegments(_ segments: NSSegmentedControl) {
        for i in 0..<segments.segmentCount {
            guard let label = segments.label(forSegment: i) else { continue }
            let key = SegmentKey.key(segments, i)
            segments.setLabel(translated(label, for: key), forSegment: i)
        }
    }

    private static func translateField(_ field: NSTextField) {
        if !field.isEditable {
            let new = translated(field.stringValue, for: field)
            if new != field.stringValue { field.stringValue = new }
        }
        if let placeholder = field.placeholderString, let cell = field.cell {
            field.placeholderString = translated(placeholder, for: cell)
        }
    }

    /// Every item of `menu` and its submenus (and the menu titles the menu bar shows).
    static func translate(_ menu: NSMenu) {
        menu.title = translated(menu.title, for: menu)
        for item in menu.items {
            if !item.title.isEmpty { item.title = translated(item.title, for: item) }
            if let sub = item.submenu { translate(sub) }
        }
    }

    static func translate(_ window: NSWindow) {
        if let root = window.contentView { translate(root) }
    }

    /// One object per segment, so each segment's English is remembered on its own.
    private final class SegmentKey: NSObject {
        private static let keys = NSMapTable<NSSegmentedControl, NSMutableArray>.weakToStrongObjects()

        static func key(_ control: NSSegmentedControl, _ index: Int) -> NSObject {
            let list = keys.object(forKey: control) ?? NSMutableArray()
            keys.setObject(list, forKey: control)
            while list.count <= index { list.add(SegmentKey()) }
            return list[index] as! NSObject
        }
    }
}
