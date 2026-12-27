import Cocoa

/// Square controls everywhere, the Shortcuts filter's exact-first ranking and its sortable columns.
public enum LookAndFilterTests {
    struct Fail: Error, CustomStringConvertible { let description: String }

    static func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        if try !condition() { throw Fail(description: message) }
    }

    /// Draws `view`'s window and returns the colour at `point` (in the view's coordinates).
    static func colour(at point: NSPoint, in view: NSView) -> NSColor? {
        guard let root = view.window?.contentView else { return nil }
        root.layoutSubtreeIfNeeded()
        guard let rep = root.bitmapImageRepForCachingDisplay(in: root.bounds) else { return nil }
        root.cacheDisplay(in: root.bounds, to: rep)
        let p = root.convert(point, from: view)
        let scale = CGFloat(rep.pixelsWide) / root.bounds.width
        let y = root.isFlipped ? p.y : root.bounds.height - p.y
        return rep.colorAt(x: Int(p.x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB)
    }

    static func isClose(_ a: NSColor?, _ b: NSColor) -> Bool {
        guard let a = a, let b = b.usingColorSpace(.sRGB) else { return false }
        return abs(a.redComponent - b.redComponent) < 0.12 && abs(a.greenComponent - b.greenComponent) < 0.12
            && abs(a.blueComponent - b.blueComponent) < 0.12
    }

    public static func run(testRunner: (String, () throws -> Void) -> Void) {
        testRunner("Filter: whole-word matches first, then partial, then fuzzy; each tier by position") {
            try expect(FuzzyMatch.rank("copy", in: "Copy (F5)")?.tier == .exact, "a whole word")
            try expect(FuzzyMatch.rank("f5", in: "Copy (F5)")?.tier == .exact, "a key")
            try expect(FuzzyMatch.rank("cop", in: "Copy (F5)")?.tier == .substring, "part of a word")
            try expect(FuzzyMatch.rank("nwfl", in: "New folder")?.tier == .fuzzy, "letters in order")
            try expect(FuzzyMatch.rank("copy nwfl", in: "Copy New folder")?.tier == .fuzzy, "the weakest word decides")
            try expect(FuzzyMatch.rank("", in: "x")?.tier == .exact && FuzzyMatch.rank("zz", in: "x") == nil, "empty, none")
            let ranked = FuzzyMatch.filter(["Cxoxpxy", "Copying files", "Move, then copy", "Copy (F5)"], query: "copy") { $0 }
            try expect(ranked == ["Copy (F5)", "Move, then copy", "Copying files", "Cxoxpxy"], "tiers: \(ranked)")
            try expect(FuzzyMatch.rank("copy", in: "Copy") ?? FuzzyMatch.Rank(tier: .fuzzy, score: 0)
                       > FuzzyMatch.Rank(tier: .substring, score: 5000), "a better tier beats any score")
        }

        testRunner("Shortcuts: columns sort (within the filter's tiers); exact matches stay on top") {
            let page = ShortcutsPage()
            let table = try CommanderTests.findView(NSTableView.self, in: page)
            try expect(page.actions == CommandAction.allCases, "unsorted: menu order")
            table.sortDescriptors = [NSSortDescriptor(key: "action", ascending: true)]
            let labels = page.actions.map(\.label)
            try expect(labels == labels.sorted { $0.localizedStandardCompare($1) == .orderedAscending }, "by command")
            table.sortDescriptors = [NSSortDescriptor(key: "action", ascending: false)]
            try expect(page.actions.first?.label == labels.last, "by command, the other way")
            table.sortDescriptors = [NSSortDescriptor(key: "keys", ascending: true)]
            let withoutKeys = page.actions.firstIndex { page.bindings.keys(for: $0).isEmpty } ?? page.actions.count
            try expect(page.actions[withoutKeys...].allSatisfy { page.bindings.keys(for: $0).isEmpty }, "commands without keys last")
            table.sortDescriptors = [NSSortDescriptor(key: "keys", ascending: false)]
            try expect(page.bindings.keys(for: page.actions[0]).isEmpty, "…and first the other way")
            table.sortDescriptors = [NSSortDescriptor(key: "scope", ascending: true)]
            let places = page.actions.map { ShortcutsPage.placeName($0.scope) }
            try expect(places == places.sorted { $0.localizedStandardCompare($1) == .orderedAscending }, "by place")
            // With a filter, sorting happens inside each tier: whole-word matches of "copy" stay above the rest.
            page.filterField.stringValue = "copy"
            table.sortDescriptors = [NSSortDescriptor(key: "action", ascending: false)]
            let tiers = page.actions.map { FuzzyMatch.rank("copy", in: page.searchText(for: $0))!.tier }
            try expect(tiers == tiers.sorted(by: >), "tiers kept: \(tiers)")
            let exact = page.actions.prefix { FuzzyMatch.rank("copy", in: page.searchText(for: $0))!.tier == .exact }.map(\.label)
            try expect(exact.count > 1 && exact == exact.sorted { $0.localizedStandardCompare($1) == .orderedDescending },
                       "the exact ones sorted: \(exact)")
            try expect(page.compare(.copy, .copy, by: "keys") == .orderedSame, "same keys")
            var none = page.bindings
            for action in [CommandAction.copy, .move] {
                for combo in none.keys(for: action) { none.remove(combo, from: action) }
            }
            page.bindings = none
            try expect(page.compare(.copy, .move, by: "keys") == .orderedSame, "both without keys")
        }

        testRunner("One box for all: fields, passwords, combos, selects, buttons and segments are 21 points, level on one baseline") {
            SquareControls.install()
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 60), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            let label = NSTextField(labelWithString: "Label:")
            let field = NSTextField(string: "Field")
            let secret = NSSecureTextField(string: "pw")
            let combo = NSComboBox()
            combo.addItems(withObjectValues: ["Combo"])
            let select = NSPopUpButton()
            select.addItems(withTitles: ["Select"])
            let button = NSButton(title: "Button", target: nil, action: nil)
            button.bezelStyle = .rounded
            let segments = NSSegmentedControl(labels: ["A", "B"], trackingMode: .selectOne, target: nil, action: nil)
            let check = NSButton(checkboxWithTitle: "Check", target: nil, action: nil)
            let boxes: [NSView] = [field, secret, combo, select, button, segments]
            for view in [field, secret, combo] { view.widthAnchor.constraint(equalToConstant: 80).isActive = true }
            let row = NSStackView(views: [label] + boxes + [check])
            row.frame = NSRect(x: 10, y: 10.5, width: 880, height: 40)   // half a point: still whole-point boxes
            window.contentView!.addSubview(row)
            AppWindows.styleButtons(in: window)
            try expect(row.alignment == .firstBaseline, "the row lines up on its text")
            try expect(field.font == NSFont.systemFont(ofSize: 13), "the field's font set (AppKit's default draws a point lower)")
            row.layoutSubtreeIfNeeded()
            let rects = boxes.map { row.convert(SquareControls.bezelRect($0.bounds, in: $0), from: $0) }
            try expect(SquareSecureTextField.isAdopted(secret), "the password field in the stack is adopted")
            row.removeArrangedSubview(secret)   // the stack stops observing it: no crash (its class is AppKit's)
            secret.removeFromSuperview()
            row.insertArrangedSubview(secret, at: 2)
            row.layoutSubtreeIfNeeded()
            try expect(rects.allSatisfy { $0.height == SquareControls.boxHeight }, "one height: \(rects.map(\.height))")
            try expect(Set(rects.map(\.minY)).count == 1, "one top and bottom: \(rects.map(\.minY))")
            // Laid out as drawn: AppKit's alignment rect is the box we draw.
            for view in [combo, select, button] as [NSView] {
                let box = row.convert(SquareControls.bezelRect(view.bounds, in: view), from: view)
                let laidOut = view.alignmentRect(forFrame: view.frame)   // (the box snaps to whole points)
                try expect(laidOut.height == box.height && abs(laidOut.minY - box.minY) <= 0.5,
                           "\(type(of: view)) laid out as its box: \(laidOut) vs \(box)")
                try expect(view.firstBaselineOffsetFromTop == SquareControls.fieldBaseline(for: (view as? NSControl)?.font), "baseline as a field's")
            }
            try expect(SquareControls.fieldBaseline(for: nil) == SquareControls.fieldBaseline(for: .systemFont(ofSize: 13)), "the default font: 13 points")
            // Not for checkboxes, small controls, or a square segmented control's AppKit cousin.
            try expect(BoxAlignment.insets(of: check) == nil && BoxAlignment.baseline(of: check) == nil, "checkbox keeps AppKit's")
            let small = NSPopUpButton()
            small.controlSize = .small
            try expect(BoxAlignment.insets(of: small) == nil, "small keeps AppKit's")
            let capsule = NSSegmentedControl(labels: ["A"], trackingMode: .selectOne, target: nil, action: nil)
            capsule.segmentStyle = .capsule
            try expect(BoxAlignment.baseline(of: capsule) == nil, "only square segments")
            try expect(BoxAlignment.insets(of: NSSlider()) == nil, "other controls keep AppKit's")
        }

        testRunner("Our own menus everywhere: context menus of lists, shortcuts in menus; whole-point boxes, text areas") {
            var shown: [NSMenu] = []
            Modal.poppedUp = { shown.append($0) }
            defer { Modal.poppedUp = nil }
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            func mouse(_ type: NSEvent.EventType, _ flags: NSEvent.ModifierFlags = [], at point: NSPoint) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: point, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
                                   context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            }
            // Shortcuts: right click and control-click on a row open the row's menu as ours.
            let page = ShortcutsPage()
            page.frame = window.contentView!.bounds
            window.contentView!.addSubview(page)
            page.layoutSubtreeIfNeeded()
            let table = try CommanderTests.findView(NSTableView.self, in: page)
            let firstRow = table.convert(table.rect(ofRow: 0), to: nil)
            let onRow = NSPoint(x: firstRow.midX, y: firstRow.midY)
            table.rightMouseDown(with: mouse(.rightMouseDown, at: onRow))
            try expect(shown.count == 1, "the row's menu, ours")
            table.mouseDown(with: mouse(.leftMouseDown, .control, at: onRow))
            try expect(shown.count == 2, "control-click: the same menu")
            table.rightMouseDown(with: mouse(.rightMouseDown, at: NSPoint(x: 1, y: 1)))   // below the rows: AppKit's handling
            // Synchronize: the row under the mouse is selected, the menu filled by its delegate.
            final class Filler: NSObject, NSMenuDelegate {
                func menuNeedsUpdate(_ menu: NSMenu) { menu.removeAllItems(); menu.addItem(withTitle: "Copy", action: nil, keyEquivalent: "") }
            }
            let filler = Filler()
            let sync = SyncTableView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
            final class Rows: NSObject, NSTableViewDataSource { func numberOfRows(in tableView: NSTableView) -> Int { 3 } }
            let rows = Rows()
            sync.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("c")))
            sync.dataSource = rows
            window.contentView!.addSubview(sync)
            sync.reloadData()
            let menu = NSMenu()
            menu.delegate = filler
            let syncRow = sync.convert(sync.rect(ofRow: 1), to: nil)
            sync.rightMouseDown(with: mouse(.rightMouseDown, at: NSPoint(x: syncRow.midX, y: syncRow.midY)))   // no menu: AppKit's
            sync.menu = menu
            sync.rightMouseDown(with: mouse(.rightMouseDown, at: NSPoint(x: syncRow.midX, y: syncRow.midY)))
            try expect(sync.selectedRow == 1 && shown.last === menu && menu.items.map(\.title) == ["Copy"], "row selected, menu filled, ours")
            let before = shown.count
            sync.mouseDown(with: mouse(.leftMouseDown, .control, at: NSPoint(x: syncRow.midX, y: syncRow.midY)))
            try expect(shown.count == before + 1, "control-click: the same")
            sync.mouseDown(with: mouse(.leftMouseDown, at: NSPoint(x: syncRow.midX, y: syncRow.midY)))   // a plain click selects
            menu.delegate = nil
            menu.removeAllItems()
            Modal.popUpContextMenu(menu, for: mouse(.rightMouseDown, at: .zero), in: sync)
            try expect(shown.count == before + 1, "an empty menu is not shown")

            // A menu item's key equivalent picks it; the label shows its modifiers.
            let drives = NSMenu()
            let first = drives.addItem(withTitle: "Macintosh HD", action: #selector(NSObject.copy), keyEquivalent: "1")
            first.target = filler   // (an item with nothing to do is disabled)
            first.keyEquivalentModifierMask = []
            let save = drives.addItem(withTitle: "Save", action: nil, keyEquivalent: "s")
            save.keyEquivalentModifierMask = [.command, .shift, .option, .control]
            let level = HeldMenu.Level(menu: drives, appearance: nil)
            func key(_ chars: String, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
                NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                                 characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: 18)!
            }
            try expect(HeldMenu.item(forKey: key("1"), in: level) === first, "1 picks the first drive")
            try expect(HeldMenu.item(forKey: key("1", .command), in: level) == nil, "⌘1 is another key")
            try expect(HeldMenu.item(forKey: key(""), in: level) == nil, "no character: nothing")
            try expect(first.keyEquivalentLabel == "1" && save.keyEquivalentLabel == "⌃⌥⇧⌘S", "labels")
            try expect(NSMenuItem(title: "x", action: nil, keyEquivalent: "").keyEquivalentLabel.isEmpty, "none")
            level.view.highlighted = 0
            level.view.display()

            // Whole points: a control set on a half point lands on a whole one, edges rounded each on its own.
            let button = NSButton(title: "B", target: nil, action: nil)
            window.contentView!.addSubview(button)
            button.frame = NSRect(x: 10.5, y: 20.5, width: 155.5, height: 32)
            try expect(button.frame.minX.truncatingRemainder(dividingBy: 1) == 0 && button.frame.minY.truncatingRemainder(dividingBy: 1) == 0
                       && button.frame.maxX.truncatingRemainder(dividingBy: 1) == 0, "whole points: \(button.frame)")
            button.setFrameOrigin(NSPoint(x: 3.5, y: 4.5))
            try expect(button.frame.minX.truncatingRemainder(dividingBy: 1) == 0, "the origin alone too")
            try expect(WholePoints.snapped(NSRect(x: 0.4, y: 0.6, width: 1, height: 1), of: NSView()) == NSRect(x: 0, y: 1, width: 1, height: 1), "no superview")

            // Text areas: our border on top, clicks go through it, as big as the scroll view.
            let area = NSScrollView(frame: NSRect(x: 0, y: 0, width: 100, height: 50))
            area.borderType = .bezelBorder
            window.contentView!.addSubview(area)
            AppWindows.styleButtons(in: window)
            try expect(SquareScrollBorder.isAdopted(area) && area.borderType == .noBorder, "adopted: AppKit's border gone")
            let border = area.subviews.compactMap { $0 as? SquareScrollBorderView }.first
            area.setFrameSize(NSSize(width: 120, height: 60))
            try expect(border?.frame == area.bounds && border?.hitTest(NSPoint(x: 5, y: 5)) == nil, "follows the scroll view; clicks go through")
            border?.display()
            border?.removeFromSuperview()

            // Search fields: no halo while focused (the border shows it).
            let search = NSSearchField(frame: NSRect(x: 0, y: 0, width: 120, height: 22))
            window.contentView!.addSubview(search)
            search.cell?.drawFocusRingMask(withFrame: search.bounds, in: search)
            search.focusRingType = .none
            search.cell?.drawFocusRingMask(withFrame: search.bounds, in: search)
            search.display()
        }

        testRunner("Square look: buttons, pop-ups, combo boxes and tabs draw square corners; the styling pass") {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 260), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            let root = NSView(frame: window.contentView!.bounds)
            window.contentView = root
            func add<T: NSView>(_ v: T, _ frame: NSRect) -> T { v.frame = frame; root.addSubview(v); return v }
            let ok = add(NSButton(title: "OK", target: nil, action: nil), NSRect(x: 10, y: 200, width: 100, height: 32))
            ok.bezelStyle = .rounded
            ok.keyEquivalent = "\r"
            let plain = add(NSButton(title: "Plain", target: nil, action: nil), NSRect(x: 120, y: 200, width: 100, height: 32))
            plain.bezelStyle = .rounded
            let toggle = add(NSButton(title: "On", target: nil, action: nil), NSRect(x: 230, y: 200, width: 100, height: 32))
            toggle.setButtonType(.pushOnPushOff)
            toggle.bezelStyle = .rounded
            toggle.state = .on
            let pill = add(NSButton(title: "Pill", target: nil, action: nil), NSRect(x: 340, y: 200, width: 80, height: 24))
            pill.bezelStyle = .recessed
            pill.setButtonType(.pushOnPushOff)
            let help = add(NSButton(title: "", target: nil, action: nil), NSRect(x: 430, y: 200, width: 30, height: 30))
            help.bezelStyle = .helpButton
            let disabled = add(NSButton(title: "Off", target: nil, action: nil), NSRect(x: 470, y: 200, width: 100, height: 32))
            disabled.bezelStyle = .rounded
            disabled.isEnabled = false
            _ = add(NSButton(checkboxWithTitle: "Check", target: nil, action: nil), NSRect(x: 580, y: 200, width: 100, height: 20))
            let popup = add(NSPopUpButton(frame: .zero, pullsDown: false), NSRect(x: 10, y: 150, width: 150, height: 26))
            popup.addItems(withTitles: ["Alacritty", "Terminal"])
            let pullDown = add(NSPopUpButton(frame: .zero, pullsDown: true), NSRect(x: 170, y: 150, width: 150, height: 26))
            pullDown.addItems(withTitles: ["Menu", "One"])
            pullDown.isEnabled = false
            let flat = add(NSPopUpButton(frame: .zero, pullsDown: false), NSRect(x: 330, y: 150, width: 150, height: 26))
            flat.addItems(withTitles: ["Flat"])
            flat.isBordered = false
            let combo = add(NSComboBox(), NSRect(x: 10, y: 100, width: 200, height: 26))
            let typed = add(NSTextField(), NSRect(x: 10, y: 200, width: 100, height: 22))
            try expect(typed.font?.pointSize == 12, "AppKit's default")
            combo.stringValue = "*.txt"
            let plainCombo = add(NSComboBox(), NSRect(x: 220, y: 100, width: 200, height: 26))
            plainCombo.isBezeled = false
            plainCombo.isBordered = false
            plainCombo.isEnabled = false
            let segments = add(NSSegmentedControl(labels: ["Left", "Right"], trackingMode: .selectOne, target: nil, action: nil),
                               NSRect(x: 10, y: 60, width: 160, height: 24))
            let search = add(NSSearchField(), NSRect(x: 180, y: 60, width: 200, height: 24))
            let secret = add(NSSecureTextField(string: "pw"), NSRect(x: 500, y: 60, width: 100, height: 24))
            let rounded = add(NSTextField(string: "r"), NSRect(x: 390, y: 60, width: 100, height: 24))
            rounded.bezelStyle = .roundedBezel
            try expect(ok.cell is SquareButtonCell && popup.cell is SquarePopUpButtonCell && combo.cell is SquareComboBoxCell,
                       "square cells installed")

            AppWindows.styleButtons(in: window)
            try expect(SquareSecureTextField.isAdopted(secret) && secret.font?.pointSize == NSFont.systemFontSize,
                       "password fields draw like text fields, in the controls' font")
            SquareSecureTextField.adopt(secret)   // once is enough
            try expect(secret.layer?.borderWidth == 1 && secret.layer?.borderColor == SquareControls.border.cgColor, "square grey border")
            let noRing = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 50, height: 20))
            noRing.focusRingType = .none
            noRing.isBezeled = false
            SquareSecureTextField.adopt(noRing)
            try expect(!SquareSecureTextField.isAdopted(noRing), "unbezeled fields are left alone")
            window.makeFirstResponder(secret)
            try expect(secret.layer?.borderColor == AppWindows.accent.cgColor, "the accent border while typing")
            secret.viewDidChangeEffectiveAppearance()
            secret.textDidEndEditing(Notification(name: NSText.didEndEditingNotification, object: secret.currentEditor()))
            window.makeFirstResponder(nil)
            try expect(secret.layer?.borderColor == SquareControls.border.cgColor, "grey again after typing")
            SquareSecureTextField.refreshBorder(noRing)   // not adopted: left alone
            try expect(noRing.layer?.borderWidth ?? 0 == 0, "no border on a field it never adopted")
            // Icon buttons: the template image is tinted for the light box (AppKit would draw it white).
            let icon = add(NSButton(image: NSImage(systemSymbolName: "arrow.up", accessibilityDescription: nil)!, target: nil, action: nil),
                           NSRect(x: 610, y: 60, width: 26, height: 24))
            icon.bezelStyle = .regularSquare
            _ = colour(at: .zero, in: icon)
            icon.isEnabled = false
            _ = colour(at: .zero, in: icon)
            // The active button (the one Return presses) has the accent outline, grey while disabled;
            // every other button, the plain border. OK, the main action, is active first.
            let plainCell = plain.cell as! SquareButtonCell
            let okCell = ok.cell as! SquareButtonCell
            try expect(okCell.activeOutline(in: ok) == AppWindows.accent, "the main action starts active")
            try expect(plainCell.activeOutline(in: plain) == nil, "a plain button: no outline")
            ActiveButton.setActive(plain)
            try expect(plainCell.activeOutline(in: plain) == AppWindows.accent && okCell.activeOutline(in: ok) == nil,
                       "the outline moves: only one button has it")
            _ = colour(at: .zero, in: plain)
            plain.isEnabled = false
            try expect(plainCell.activeOutline(in: plain) == NSColor.secondaryLabelColor, "disabled active: grey outline")
            plain.isEnabled = true
            ActiveButton.reset(in: window)
            try expect(ActiveButton.isActive(ok), "reset: back to the main action")
            plainCell.showsAsActive = true
            try expect(plainCell.activeOutline(in: plain) == AppWindows.accent, "shown as active (previews)")
            // The Options accent preview: its outline is the accent being chosen, and its title stays the
            // label colour (AppKit would draw a title over a bezel colour white, invisible on the white box).
            try expect(!plainCell.titleIsAppKitWhite(in: plain), "no bezel colour: AppKit's own title")
            plain.bezelColor = .systemPink
            try expect(plainCell.activeOutline(in: plain) == .systemPink && plainCell.titleIsAppKitWhite(in: plain),
                       "a bezel colour: its outline, and the title drawn in the label colour")
            plain.bezelColor = nil
            plainCell.showsAsActive = false
            // A click on a dialog's button makes it active.
            _ = plainCell.startTracking(at: .zero, in: plain)
            try expect(ActiveButton.isActive(plain), "clicked: active")
            ActiveButton.reset(in: window)
            try expect(SquareButtonCell.templateSource(given: NSImage(), own: nil).isTemplate == false, "no template: as given")
            let template = NSImage(systemSymbolName: "trash", accessibilityDescription: nil)!
            try expect(SquareButtonCell.templateSource(given: NSImage(), own: template) === template, "disabled copy: the button's own icon")
            try expect(SquareButtonCell.templateSource(given: template, own: nil) === template, "a template as given")
            // Disabled checkboxes and radios are grey, on or off.
            let grey = SquareControls.markColours(on: true, enabled: false, pressed: false, focused: false)
            try expect(grey.fill == grey.border && grey.fill != AppWindows.accent, "disabled on: grey")
            _ = SquareControls.markColours(on: false, enabled: false, pressed: false, focused: false)
            try expect(typed.font?.pointSize == NSFont.systemFontSize, "fields in the controls' 13-point font")
            try expect(segments.segmentStyle == .smallSquare && search.bezelStyle == .squareBezel && rounded.bezelStyle == .squareBezel,
                       "the styling pass squares segments and fields")

            // The default button: a white box whose accent outline runs into its very corner (no rounding).
            let okRect = SquareControls.bezelRect(ok.bounds, in: ok)
            let corner = NSPoint(x: okRect.minX + 0.5, y: okRect.minY + 0.5)
            try expect(isClose(colour(at: corner, in: ok), AppWindows.accent) && isClose(colour(at: NSPoint(x: okRect.midX, y: okRect.midY - 8), in: ok), AppWindows.Palette.card),
                       "square accent outline, white inside: \(String(describing: colour(at: corner, in: ok)))")
            let popRect = SquareControls.bezelRect(popup.bounds, in: popup)
            try expect(!isClose(colour(at: NSPoint(x: popRect.minX + 0.5, y: popRect.minY + 0.5), in: popup), window.backgroundColor),
                       "square pop-up corner")
            // Pressed and recessed-on states, focus rings (the bezel rectangle) and a view that isn't flipped.
            plain.highlight(true)
            pill.state = .on
            _ = colour(at: .zero, in: plain)
            plain.highlight(false)
            popup.highlight(true)
            _ = colour(at: .zero, in: popup)
            popup.highlight(false)
            let image = NSImage(size: NSSize(width: 300, height: 60))
            image.lockFocus()
            segments.cell?.drawFocusRingMask(withFrame: segments.bounds, in: segments)
            for control in [ok, help, popup, flat, combo] as [NSControl] {
                control.cell?.drawFocusRingMask(withFrame: control.bounds, in: control)
                let ring = control.cell?.focusRingMaskBounds(forFrame: control.bounds, in: control) ?? .zero
                try expect(control === flat || control === help || ring == SquareControls.bezelRect(control.bounds, in: control),
                           "square focus ring for \(control): \(ring)")
            }
            image.unlockFocus()
            try expect(SquareControls.bezelRect(ok.bounds, in: ok) == okRect && SquareControls.bezelRect(NSRect(x: 0, y: 0, width: 10, height: 10), in: NSView()).width == 10,
                       "bezel rectangles")
            try expect(!SquareControls.isSquared(.helpButton) && SquareControls.isSquared(.rounded), "round by nature stays round")

            // Text fields: no halo, a one-pixel accent line on the border while typing.
            let field = add(NSTextField(string: "f"), NSRect(x: 10, y: 140, width: 200, height: 24))
            let label = add(NSTextField(labelWithString: "l"), NSRect(x: 220, y: 140, width: 100, height: 24))
            try expect(field.cell is SquareTextFieldCell && label.cell is SquareTextFieldCell, "square text-field cells installed")
            let fieldCell = field.cell as! SquareTextFieldCell, labelCell = label.cell as! SquareTextFieldCell
            try expect(fieldCell.drawsSharpFocus(in: field) && !labelCell.drawsSharpFocus(in: label), "only bordered fields")
            try expect(window.makeFirstResponder(field) && fieldCell.isEditing(in: field), "editing once focused")
            let edge = NSPoint(x: 0.5, y: field.bounds.midY)
            try expect(isClose(colour(at: edge, in: field), AppWindows.accent), "accent border: \(String(describing: colour(at: edge, in: field)))")
            image.lockFocus()
            fieldCell.drawFocusRingMask(withFrame: field.bounds, in: field)
            secret.cell?.drawFocusRingMask(withFrame: secret.bounds, in: secret)
            noRing.cell?.draw(withFrame: noRing.bounds, in: noRing)
            labelCell.drawFocusRingMask(withFrame: label.bounds, in: label)
            image.unlockFocus()
            window.makeFirstResponder(nil)
            try expect(!fieldCell.isEditing(in: field), "not editing once focus leaves")
        }

        testRunner("Combo boxes: the arrow and ↓ open our own list under the box; click, Return or Esc") {
            let window = NSWindow(contentRect: NSRect(x: 200, y: 400, width: 420, height: 80), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            final class Watch: NSObject, NSComboBoxDelegate {
                var picked = 0, acted = 0
                func comboBoxSelectionDidChange(_ notification: Notification) { picked += 1 }
                @objc func act(_ sender: Any?) { acted += 1 }
            }
            let watch = Watch()
            let combo = NSComboBox(frame: NSRect(x: 10, y: 20, width: 400, height: 26))
            window.contentView!.addSubview(combo)
            combo.addItems(withObjectValues: ["one", "two", "three"])
            combo.stringValue = "two"
            combo.delegate = watch
            combo.target = watch
            combo.action = #selector(Watch.act(_:))
            let empty = NSComboBox(frame: NSRect(x: 10, y: 50, width: 100, height: 26))
            window.contentView!.addSubview(empty)
            window.orderFront(nil)
            defer { ComboList.current?.close() }

            func click(_ x: CGFloat, on box: NSComboBox) {
                let point = box.convert(NSPoint(x: x, y: 13), to: nil)
                box.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0,
                                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            }
            click(390, on: combo)
            guard let list = ComboList.current else { throw Fail(description: "the arrow opens the list") }
            let boxOnScreen = window.convertToScreen(combo.convert(combo.bounds, to: nil))
            let panel = list.tableView.window!
            try expect(list.isShown && panel.frame.minX == boxOnScreen.minX && panel.frame.width == boxOnScreen.width
                       && panel.frame.maxY <= boxOnScreen.minY + 1, "under the box, as wide: \(panel.frame)")
            try expect(list.tableView.selectedRow == 1, "the current value selected")
            // Hover lights the row under the mouse, as in a menu.
            let row0 = list.tableView.rect(ofRow: 0)
            list.list.hover(at: NSPoint(x: row0.midX, y: row0.midY))
            try expect(list.tableView.selectedRow == 0, "hover lights row 0")
            let row2 = list.tableView.convert(NSPoint(x: list.tableView.rect(ofRow: 2).midX, y: list.tableView.rect(ofRow: 2).midY), to: nil)
            panel.sendEvent(NSEvent.mouseEvent(with: .mouseMoved, location: row2, modifierFlags: [], timestamp: 0,
                                                         windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!)
            try expect(list.tableView.selectedRow == 2, "moving the mouse lights row 2")
            list.list.hover(at: NSPoint(x: -50, y: -50))   // outside the rows: unchanged
            list.tableView.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
            _ = list.tableView.view(atColumn: 0, row: 0, makeIfNecessary: true)
            try expect(list.handle(KeyCombo(KeyCode.down)) && list.tableView.selectedRow == 2, "↓ moves")
            try expect(list.handle(KeyCombo(KeyCode.up)) && list.tableView.selectedRow == 1, "↑ moves")
            try expect(!list.handle(KeyCombo(0)), "letters pass")
            list.tableView.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                                          context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: KeyCode.returnKey)!)
            try expect(combo.stringValue == "two" && watch.picked == 1 && watch.acted == 1 && !list.isShown, "Return picks: \(combo.stringValue)")
            list.tableView.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                                          context: nil, characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0)!)

            // The arrow again toggles; the text part is AppKit's; Esc closes; an empty list never opens.
            click(390, on: combo)
            click(390, on: combo)
            try expect(ComboList.current == nil, "a second click closes it")
            try expect(!(combo.cell as! SquareComboBoxCell).arrowRect(in: combo.bounds, of: combo).contains(NSPoint(x: 20, y: 13)),
                       "the text is for typing")
            click(90, on: empty)
            try expect(ComboList.current == nil, "nothing to list")
            var opened: ComboList?
            ComboList.opened = { opened = $0 }
            defer { ComboList.opened = nil }
            window.makeFirstResponder(combo)
            let down = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.option], timestamp: 0, windowNumber: window.windowNumber,
                                        context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: KeyCode.down)!
            try expect(AppWindows.openComboList(down, in: window) && opened?.combo === combo, "⌥↓ opens it")
            window.makeFirstResponder(nil)
            try expect(!AppWindows.openComboList(down, in: window), "only while typing in a combo box")
            ComboList.opened = nil
            let shown = ComboList.open(for: combo)
            try expect(shown?.handle(KeyCombo(KeyCode.escape)) == true && shown?.isShown == false, "Esc closes")
            ComboList.open(for: combo)?.pick(0)
            try expect(combo.stringValue == "one", "picked one")
            if let again = ComboList.open(for: combo) {
                again.tableView.selectRowIndexes(IndexSet(integer: 2), byExtendingSelection: false)
                CoverageTests.send(again, "clicked")   // a click on no row picks nothing
                again.close()
            }
        }

        testRunner("Square tabs: a segmented strip above the pages switches them; items come and go") {
            let tabs = SquareTabView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
            var selected: [String] = []
            final class Watch: NSObject, NSTabViewDelegate {
                var onSelect: (String) -> Void = { _ in }
                func tabView(_ tabView: NSTabView, didSelect item: NSTabViewItem?) { onSelect(item?.label ?? "") }
            }
            let watch = Watch()
            watch.onSelect = { selected.append($0) }
            tabs.delegate = watch
            for title in ["General", "Advanced"] {
                let item = NSTabViewItem(identifier: title)
                item.label = title
                item.view = NSView()
                tabs.addTabViewItem(item)
            }
            let extra = NSTabViewItem(identifier: "Extra")
            extra.label = "Extra"
            extra.view = NSView()
            tabs.insertTabViewItem(extra, at: 1)
            try expect(tabs.strip.segmentCount == 3 && tabs.strip.label(forSegment: 1) == "Extra", "strip follows the items")
            try expect(tabs.tabViewType == .noTabsNoBorder && tabs.strip.segmentStyle == .smallSquare, "no rounded AppKit tabs")
            tabs.layout()
            try expect(tabs.contentRect.height == 200 - SquareTabView.stripHeight - 8 && tabs.strip.frame.height == SquareTabView.stripHeight,
                       "pages under the strip: \(tabs.contentRect)")
            tabs.strip.selectedSegment = 2
            CoverageTests.send(tabs, "stripChanged")
            try expect(tabs.selectedTabViewItem?.label == "Advanced" && selected.last == "Advanced", "the strip selects")
            tabs.selectTabViewItem(at: 0)
            try expect(tabs.strip.selectedSegment == 0, "selecting a page marks its segment")
            tabs.strip.selectedSegment = -1
            CoverageTests.send(tabs, "stripChanged")
            try expect(tabs.selectedTabViewItem?.label == "General", "no segment: nothing changes")
            tabs.removeTabViewItem(extra)
            try expect(tabs.strip.segmentCount == 2, "removed from the strip")
        }

        testRunner("Options: the transfer limit labels are never cut short") {
            let suite = "Look-\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let options = OptionsWindowController(store: SettingsStore(defaults: defaults))
            options.showPage(options.pageIndex(for: "Operations") ?? 0)
            options.window?.contentView?.layoutSubtreeIfNeeded()
            for name in ["Total open transfers:", "Max uploads:", "Max downloads:"] {
                let label = try CommanderTests.findView(NSTextField.self, in: options.window!.contentView!, where: { $0.stringValue == name })
                try expect(label.frame.width >= label.intrinsicContentSize.width, "\(name) \(label.frame.width) < \(label.intrinsicContentSize.width)")
            }
            options.window?.close()
        }
    }
}
