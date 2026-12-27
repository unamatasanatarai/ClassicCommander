import Cocoa

/// Saved colour schemes (save as, rename, delete, import, export; the built-in ones never change)
/// and the small square popups and dialogs that go with them.
public enum SchemeTests {
    struct Fail: Error, CustomStringConvertible { let description: String }

    static func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        if try !condition() { throw Fail(description: message) }
    }

    static func throwsMessage(_ body: () throws -> Any) -> String? {
        do { _ = try body(); return nil } catch let e as SearchValidationError { return e.message } catch { return "\(error)" }
    }

    static func temporaryFile(_ name: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("scheme-\(UUID().uuidString)-\(name)")
    }

    public static func run(testRunner: (String, () throws -> Void) -> Void) {
        testRunner("Schemes: names are unique and never a built-in's; built-in schemes are never renamed or deleted") {
            let blue = Theme.classicBlue, tc = Theme.totalCommander
            var list = try SchemeLibrary.saving(blue, as: "  Mine ", in: [])
            try expect(list == [SavedScheme(name: "Mine", theme: blue)], "saved, trimmed: \(list)")
            try expect(throwsMessage { try SchemeLibrary.saving(tc, as: "mine", in: list) }?.contains("already exists") == true, "duplicate")
            try expect(throwsMessage { try SchemeLibrary.saving(tc, as: "classic blue", in: list) }?.contains("built-in") == true, "built-in name")
            try expect(throwsMessage { try SchemeLibrary.saving(tc, as: "   ", in: list) }?.contains("needs a name") == true, "empty")
            list = try SchemeLibrary.saving(tc, as: "Other", in: list)
            list = try SchemeLibrary.renaming("Mine", to: "MINE", in: list)
            try expect(list.map(\.name) == ["MINE", "Other"], "renamed in place, own name in other letters: \(list)")
            try expect(throwsMessage { try SchemeLibrary.renaming("MINE", to: "other", in: list) }?.contains("already exists") == true, "rename clash")
            try expect(throwsMessage { try SchemeLibrary.renaming("Classic Blue", to: "X", in: list) } == "Built-in schemes cannot be renamed.", "built-in rename")
            try expect(throwsMessage { try SchemeLibrary.renaming("Gone", to: "X", in: list) }?.contains("no saved scheme") == true, "rename missing")
            for preset in Theme.presets {
                try expect(throwsMessage { try SchemeLibrary.deleting(preset.name, in: list) } == "Built-in schemes cannot be deleted.", "built-in delete")
                try expect(throwsMessage { try SchemeLibrary.deleting(preset.name.uppercased(), in: list) } == "Built-in schemes cannot be deleted.",
                           "built-in delete, any letters")
            }
            try expect(throwsMessage { try SchemeLibrary.deleting("Gone", in: list) }?.contains("no saved scheme") == true, "delete missing")
            try expect(try SchemeLibrary.deleting("MINE", in: list).map(\.name) == ["Other"], "deleted")
            try expect(SchemeLibrary.all(list).count == Theme.presets.count + 2, "built-in first, then saved")
            try expect(SchemeLibrary.name(of: tc, in: list) == "Total Commander", "a built-in match wins")
            try expect(SchemeLibrary.unique("Other", in: list) == "Other 2" && SchemeLibrary.unique("New", in: list) == "New", "unique names")
        }

        testRunner("Schemes: files — export, import (scheme or settings file), names from the file, damaged files") {
            let scheme = SavedScheme(name: "Night", theme: .totalCommander)
            let data = try SchemeLibrary.export(scheme)
            var list = try SchemeLibrary.importing(data, fallbackName: "file", into: [])
            try expect(list == [scheme], "round trip: \(list)")
            list = try SchemeLibrary.importing(data, fallbackName: "file", into: list)
            try expect(list.last?.name == "Night 2", "a taken name gets a number")
            var settings = Settings.standard
            settings.theme = .classicBlueCyan
            list = try SchemeLibrary.importing(try SettingsFile.export(settings), fallbackName: "From settings", into: [])
            try expect(list == [SavedScheme(name: "From settings", theme: .classicBlueCyan)], "a settings file's colours, the file's name")
            list = try SchemeLibrary.importing(Data(#"{"format":"ClassicCommander colour scheme","version":1,"name":"Classic Blue","theme":\#(String(data: try JSONEncoder().encode(Theme.classicBlue), encoding: .utf8)!)}"#.utf8),
                                               fallbackName: " ", into: [])
            try expect(list.first?.name == "Classic Blue 2", "never a built-in's name: \(list)")
            for bad in ["not json", #"{"format":"other","version":1}"#, #"{"format":"ClassicCommander colour scheme","version":1}"#] {
                try expect(throwsMessage { try SchemeLibrary.importing(Data(bad.utf8), fallbackName: "x", into: []) }?.contains("not a ClassicCommander colour scheme") == true,
                           "refused: \(bad)")
            }
            list = try SchemeLibrary.importing(Data(#"{"format":"ClassicCommander colour scheme","version":1,"theme":\#(String(data: try JSONEncoder().encode(Theme.classicBlue), encoding: .utf8)!)}"#.utf8),
                                               fallbackName: "  ", into: [])
            try expect(list.first?.name == "Imported", "no name anywhere")
        }

        testRunner("Schemes: saved with the settings and in settings files") {
            let suite = "Schemes-\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let store = SettingsStore(defaults: defaults)
            var s = store.settings
            s.savedSchemes = [SavedScheme(name: "Kept", theme: .totalCommander)]
            store.save(s)
            try expect(SettingsStore(defaults: defaults).settings.savedSchemes == s.savedSchemes, "reloaded")
            let imported = try SettingsFile.importing(try SettingsFile.export(s), onto: .standard)
            try expect(imported.savedSchemes == s.savedSchemes, "in the settings file")
        }

        testRunner("Options: Schemes… — save as, rename, delete (never a built-in), import, export") {
            let suite = "Schemes-\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            let file = temporaryFile("scheme.json")
            defer {
                defaults.removePersistentDomain(forName: suite)
                try? FileManager.default.removeItem(at: file)
                CoverageTests.resetAnswers()
                Modal.poppedUp = nil
            }
            CoverageTests.resetAnswers()
            let store = SettingsStore(defaults: defaults)
            let options = OptionsWindowController(store: store)
            options.present()
            options.showPage(options.pageIndex(for: "Appearance") ?? 0)
            let popup = try CommanderTests.findView(NSPopUpButton.self, in: options.window!.contentView!, where: { $0.itemTitles.contains("Classic Blue") })

            func menu() -> NSMenu {
                var shown: NSMenu?
                Modal.poppedUp = { shown = $0 }
                options.schemesButton.performClick(nil)
                return shown ?? NSMenu()
            }
            func enabled(_ title: String) -> Bool { menu().item(withTitle: title)?.isEnabled == true }
            try expect(!enabled("Rename…") && !enabled("Delete…") && enabled("Save As…") && enabled("Import…") && enabled("Export…"),
                       "a built-in scheme: no rename, no delete")
            options.deleteScheme()
            options.renameScheme()
            try expect(store.settings.savedSchemes.isEmpty, "nothing happens to a built-in")

            var asked: [String] = []
            options.askSchemeName = { _, _, name, _ in asked.append(name); return "Mine" }
            options.saveSchemeAs()
            try expect(asked == ["My scheme"] && store.settings.savedSchemes.map(\.name) == ["Mine"], "saved: \(asked)")
            try expect(popup.itemTitles.contains("Mine"), "in the menu")
            popup.selectItem(withTitle: "Mine")
            try expect(options.selectedSavedScheme == "Mine" && enabled("Rename…") && enabled("Delete…"), "a saved scheme can change")
            options.saveSchemeAs()
            try expect(asked.last == "Mine 2" && store.settings.savedSchemes.count == 1, "a taken name is refused (and told)")
            options.askSchemeName = { _, _, _, _ in nil }
            options.saveSchemeAs()

            options.askSchemeName = { _, _, _, _ in "Mine renamed" }
            popup.selectItem(withTitle: "Mine")
            options.renameScheme()
            try expect(store.settings.savedSchemes.map(\.name) == ["Mine renamed"] && popup.titleOfSelectedItem == "Mine renamed", "renamed")

            var confirmed: [String] = []
            options.confirmSchemeDeletion = { confirmed.append($0); return false }
            options.deleteScheme()
            try expect(store.settings.savedSchemes.count == 1, "not confirmed: kept")
            options.confirmSchemeDeletion = { confirmed.append($0); return true }
            options.deleteScheme()
            try expect(confirmed == ["Mine renamed", "Mine renamed"] && store.settings.savedSchemes.isEmpty, "deleted")
            try expect(Theme.presets.allSatisfy { popup.itemTitles.contains($0.name) }, "built-in schemes all stay")

            // Export, then import it back as a new scheme that is put to use.
            Modal.answerPanel = { _ in [file] }
            options.exportScheme()
            try expect(FileManager.default.fileExists(atPath: file.path), "exported")
            var theme = store.settings.theme
            theme.accent = RGBColor(hex: "#123456")!
            try SchemeLibrary.export(SavedScheme(name: "Imported one", theme: theme)).write(to: file)
            options.importScheme()
            try expect(store.settings.savedSchemes.map(\.name) == ["Imported one"] && store.settings.theme == theme, "imported and used")
            try expect(popup.titleOfSelectedItem == "Imported one", "selected")
            try Data("not json".utf8).write(to: file)
            options.importScheme()
            try expect(store.settings.savedSchemes.count == 1, "a damaged file is refused")
            Modal.answerPanel = { _ in [URL(fileURLWithPath: "/nonexistent/dir/x.json")] }
            options.exportScheme()

            // The real prompts, answered by the hooks.
            CoverageTests.answer(.alertFirstButtonReturn, text: "Typed")
            let fresh = OptionsWindowController(store: store)
            try expect(fresh.askSchemeName("T", "M", "N", "OK") == "Typed" && fresh.confirmSchemeDeletion("X"), "default prompts")
            CoverageTests.answer(.alertSecondButtonReturn)
            try expect(fresh.askSchemeName("T", "M", "N", "OK") == nil && !fresh.confirmSchemeDeletion("X"), "cancelled")
            let alert = OptionsWindowController.deleteSchemeAlert(name: "X")
            try expect(alert.buttons.first?.title == "Delete" && alert.alertStyle == .critical, "delete alert")
            options.window?.close()
            fresh.window?.close()
        }

        testRunner("Square popup: under its view, closes on Esc and on a click elsewhere; dates keep a field's padding") {
            let window = NSWindow(contentRect: NSRect(x: 200, y: 400, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            let anchor = NSButton(title: ">>", target: nil, action: nil)
            anchor.frame = NSRect(x: 20, y: 100, width: 60, height: 21)
            window.contentView?.addSubview(anchor)
            let content = NSView(frame: NSRect(x: 0, y: 0, width: 120, height: 80))
            content.widthAnchor.constraint(equalToConstant: 120).isActive = true
            content.heightAnchor.constraint(equalToConstant: 80).isActive = true
            let popup = SquarePopup(content: content)
            popup.show(below: NSView())   // not in a window: nothing
            try expect(!popup.isShown, "no window, no popup")
            popup.show(below: anchor)
            let field = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
            try expect(popup.isShown && popup.panel.frame.maxY == field.minY - 1 && popup.panel.frame.minX == field.minX,
                       "right under: \(popup.panel.frame) \(field)")
            try expect(popup.panel.frame.size == NSSize(width: 120 + SquarePopup.padding * 2, height: 80 + SquarePopup.padding * 2), "fits its content")
            let esc = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: popup.panel.windowNumber,
                                       context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: KeyCode.escape)!
            NSApp.postEvent(esc, atStart: true)
            if let event = NSApp.nextEvent(matching: .keyDown, until: Date(timeIntervalSinceNow: 0.5), inMode: .default, dequeue: true) {
                NSApp.sendEvent(event)
            }
            try expect(!popup.isShown, "Esc closes it")
            popup.show(below: anchor)
            popup.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
            try expect(!popup.isShown, "a click elsewhere closes it")
            popup.close()
        }

        testRunner("Date entry: digits fill the parts and move on, separators stay, fresh parts are typed over") {
            func entry(_ text: String, _ parts: [DatePart] = [.dd, .mm, .yyyy], _ sep: String = ".") -> DateEntry {
                DateEntry(text: text, parts: parts, separator: sep)
            }
            var e = entry("03.03.2026")
            var r = e.replace(NSRange(location: 0, length: 0), with: "15", fresh: 0)
            try expect(e.text == "15.03.2026" && r.caret == 3 && r.fresh == 1, "day typed over, on to the month: \(e.text) \(r)")
            r = e.replace(NSRange(location: 3, length: 0), with: "7", fresh: 1)
            try expect(e.text == "15.7.2026" && r.caret == 5 && r.fresh == 2, "7 can only be July: \(e.text) \(r)")
            r = e.replace(NSRange(location: 5, length: 0), with: "20279", fresh: 2)
            try expect(e.text == "15.7.2027" && r.caret == 9 && r.fresh == nil, "the year full, more digits ignored: \(e.text)")
            // Typed with its separators: the "." after a full part is the one the caret already passed.
            var typedOver = entry("05.12.2026")
            r = typedOver.replace(NSRange(location: 0, length: 0), with: "15.12.3002x", fresh: 0)
            try expect(typedOver.text == "15.12.3002", "a whole date: \(typedOver.text)")
            typedOver = entry("05.12.2026")
            r = (caret: 0, fresh: 0)   // entering the field: the caret at the day, typed over
            for ch in "15.12.3002" { r = typedOver.replace(NSRange(location: r.caret, length: 0), with: String(ch), fresh: r.fresh) }
            try expect(typedOver.text == "15.12.3002" && r.caret == 10, "typed key by key, separators too: \(typedOver.text)")
            r = typedOver.replace(NSRange(location: 0, length: 0), with: "2026-3-5-7")
            try expect(typedOver.text == "20.2.6357", "four groups is no date: typed as keys, over the full day: \(typedOver.text)")
            r = e.replace(NSRange(location: 2, length: 1), with: "")
            try expect(e.text == "15.7.2027" && r.caret == 2, "a separator is never deleted")
            r = e.replace(NSRange(location: 0, length: 9), with: "")
            try expect(e.text == "..", "all digits deleted, the separators stay")
            r = e.replace(NSRange(location: 0, length: 0), with: "1")
            try expect(e.text == "1.." && r.caret == 1 && r.fresh == nil, "1 may become 1x: stays")
            r = e.replace(NSRange(location: 1, length: 0), with: "/")
            try expect(r.caret == 2 && r.fresh == 1, "a separator typed: the next part")
            r = e.replace(NSRange(location: 2, length: 0), with: "x12")
            try expect(e.text == "1.12." && r.caret == 5, "letters ignored, the month full: \(e.text)")
            e = entry("31.12.2026")
            r = e.replace(NSRange(location: 1, length: 0), with: "0")
            try expect(e.text == "30.12.2026" && r.caret == 3, "a full part types over: \(e.text) \(r)")
            r = e.replace(NSRange(location: 2, length: 0), with: "5")
            try expect(e.text == "30.5.2026" && r.caret == 5, "at a full part's end: into the next, afresh: \(e.text) \(r)")
            e = entry("1.1.2026", [.d, .m, .yyyy])
            r = e.replace(NSRange(location: 4, length: 0), with: "5", fresh: nil)
            try expect(e.text == "1.1.5026" && r.caret == 5, "a full year types over: \(e.text) \(r)")
            // Positions and steps.
            e = entry("03.12.2026")
            try expect(e.position(of: 2) == (0, 2) && e.position(of: 3) == (1, 0) && e.position(of: 99) == (2, 4) && e.start(of: 2) == 6, "positions")
            let cal = Calendar(identifier: .gregorian)
            let today = cal.date(from: DateComponents(year: 2026, month: 12, day: 5))!
            e.step(0, by: -1, today: today, calendar: cal); e.step(1, by: 1, today: today, calendar: cal); e.step(2, by: 1, today: today, calendar: cal)
            try expect(e.text == "02.01.2027", "stepped, the month wrapped: \(e.text)")
            e.step(0, by: -3, today: today, calendar: cal)
            try expect(e.text == "31.01.2027", "the day wrapped: \(e.text)")
            var empty = entry("..", [.d, .m, .yy])
            empty.step(0, by: 1, today: today, calendar: cal); empty.step(1, by: 1, today: today, calendar: cal); empty.step(2, by: 1, today: today, calendar: cal)
            try expect(empty.text == "6.1.27", "empty parts start from today: \(empty.text)")
            empty.step(5, by: 1)
            var years = entry("1.1.9999")
            years.step(2, by: 1, today: today, calendar: cal)
            try expect(years.text == "1.1.0001", "years wrap too: \(years.text)")
            // Dates.
            try expect(entry("03.02.2026").date(today: today, calendar: cal) == cal.date(from: DateComponents(year: 2026, month: 2, day: 3)), "a date")
            try expect(entry("03.02.42").date(today: today, calendar: cal) == cal.date(from: DateComponents(year: 2042, month: 2, day: 3)), "42 is 2042")
            for bad in ["31.02.2026", "03.02.202", "03..2026", "00.01.2026", "garbage", "03.02.", "01.01.0000"] {
                try expect(entry(bad).date(today: today, calendar: cal) == nil, "no date: \(bad)")
            }
            for (typed, full) in [(42, 2042), (46, 2046), (47, 1947), (98, 1998), (0, 2000), (2025, 2025)] {
                try expect(DateEntry.fullYear(typed, thisYear: 2026) == full, "\(typed) → \(full)")
            }
            try expect(DateEntry.fullYear(5, thisYear: 2090) == 2105 && DateEntry.fullYear(90, thisYear: 2005) == 1990, "the century both ways")
            let written = DateEntry(date: cal.date(from: DateComponents(year: 2025, month: 2, day: 3))!, parts: [.yy, .m, .d], separator: "", calendar: cal)
            try expect(written.text == "25.2.3", "written in the parts, an empty separator is \".\": \(written.text)")
            try expect(DateEntry(parts: [.dd], separator: "-").parts == DisplayFormats.standardParts
                       && DateEntry(parts: [.dd, .mm, .yy], separator: "-", segments: ["1"]).text == "--", "bad input: the defaults")
            try expect(DateEntry.isComplete("3", .dd) == false && DateEntry.isComplete("4", .d) && DateEntry.isComplete("1", .yy) == false, "complete")
        }

        testRunner("Date field: types like a text field in the field editor; Tab leaves it; a pasted date; the calendar icon") {
            let window = NSWindow(contentRect: NSRect(x: 200, y: 400, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            let field = DateField(formats: DisplayFormats(dateParts: [.dd, .mm, .yyyy]))
            field.frame = NSRect(x: 20, y: 100, width: field.intrinsicContentSize.width, height: 21)
            window.contentView?.addSubview(field)
            try expect(field.firstBaselineOffsetFromTop == SquareControls.fieldBaseline(for: field.textField.font)
                       && field.firstBaselineOffsetFromTop + field.lastBaselineOffsetFromBottom == SquareControls.boxHeight,
                       "one baseline, a text field's, in a form")
            let changed = ActionRecorder()
            field.target = changed
            field.action = #selector(ActionRecorder.fired(_:))
            let cal = Calendar.current
            field.dateValue = cal.date(from: DateComponents(year: 2026, month: 3, day: 3))!
            try expect(field.textField.stringValue == "03.03.2026" && field.intrinsicContentSize.width > 80, "shown in the format")
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(field.textField)
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            guard let editor = field.textField.currentEditor() as? NSTextView else { throw Fail(description: "no field editor") }
            try expect(editor.selectedRange == NSRange(location: 0, length: 0) && field.fresh?.segment == 0, "caret in the day, nothing selected")
            if window.isKeyWindow { try expect(field.isFocused, "focused") }
            for ch in "157" { editor.insertText(String(ch), replacementRange: editor.selectedRange) }
            try expect(editor.string == "15.7.2026" && editor.selectedRange.location == 5, "typed: \(editor.string)")
            // Tab and Shift-Tab are AppKit's (they move between fields), wherever the caret is.
            for at in [0, 3, 8] {
                editor.selectedRange = NSRange(location: at, length: 0)
                try expect(!field.control(field.textField, textView: editor, doCommandBy: #selector(NSResponder.insertTab(_:)))
                           && !field.control(field.textField, textView: editor, doCommandBy: #selector(NSResponder.insertBacktab(_:))), "Tab at \(at)")
            }
            editor.selectedRange = NSRange(location: 0, length: 0)
            try expect(field.control(field.textField, textView: editor, doCommandBy: #selector(NSResponder.moveUp(_:))) && editor.string == "16.7.2026", "↑")
            try expect(field.control(field.textField, textView: editor, doCommandBy: #selector(NSResponder.moveDown(_:))) && editor.string == "15.7.2026", "↓")
            try expect(!field.control(field.textField, textView: editor, doCommandBy: #selector(NSResponder.moveLeft(_:))), "other keys: AppKit's")
            try expect(cal.component(.month, from: field.dateValue) == 7, "the value while typing")
            // Pasting a whole date, over everything or at the caret: all three parts, as pasted.
            editor.selectedRange = NSRange(location: 0, length: (editor.string as NSString).length)
            editor.insertText("15.12.3002", replacementRange: editor.selectedRange)
            try expect(editor.string == "15.12.3002" && editor.selectedRange.location == 10, "pasted over all: \(editor.string)")
            editor.selectedRange = NSRange(location: 4, length: 0)
            editor.insertText("1/2/2030", replacementRange: editor.selectedRange)
            try expect(editor.string == "1.2.2030", "pasted at the caret: \(editor.string)")
            // Typing over all of it: into the first part, the rest kept.
            editor.selectedRange = NSRange(location: 0, length: (editor.string as NSString).length)
            editor.insertText("5", replacementRange: editor.selectedRange)
            try expect(editor.string == "5.2.2030" && field.fresh?.segment == 1, "over everything: the day, on to the month: \(editor.string)")
            field.placeCaretOnEntry()                       // nothing selected: left alone
            // Leaving: a whole date is written out and the target told; an unfinished one goes back.
            editor.string = "05.12.2026"
            window.makeFirstResponder(nil)
            try expect(field.textField.stringValue == "05.12.2026" && changed.count == 1, "kept, told: \(field.textField.stringValue) \(changed.count)")
            window.makeFirstResponder(field.textField)
            (field.textField.currentEditor() as? NSTextView)?.string = "05.12.20"
            (field.textField.currentEditor() as? NSTextView)?.string = "31.02.2026"
            window.makeFirstResponder(nil)
            try expect(field.textField.stringValue == "05.12.2026" && changed.count == 1, "no such day: back, not told")
            // A click on the box types in the field; the icon opens the calendar.
            let point = field.convert(NSPoint(x: 2, y: 10), to: nil)
            field.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                     context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            try expect(field.textField.currentEditor() != nil, "the box click went to the text")
            let dates = DateFieldCalendar()
            dates.attach(field)
            field.calendarButton.performClick(nil)
            let box = window.convertToScreen(field.convert(field.bounds, to: nil))
            try expect(dates.popup.isShown && dates.target === field && dates.popup.panel.frame.maxY == box.minY - 1,
                       "open right under the field: \(dates.popup.panel.frame) \(box)")
            let day = cal.date(from: DateComponents(year: 2026, month: 8, day: 9))!
            dates.calendar.dateValue = day
            dates.picked()
            try expect(field.dateValue == day && changed.count == 2 && dates.popup.isShown, "day set, target told, still open")
            dates.close()
            try expect(!dates.popup.isShown, "closed")
            // Disabled: no typing in the box, no calendar.
            field.isEnabled = false
            try expect(!field.textField.isEnabled && !field.calendarButton.isEnabled && !field.isEnabled, "disabled")
            window.makeFirstResponder(nil)
            field.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                     context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            field.openCalendar()
            dates.show(for: field)
            try expect(!dates.popup.isShown && field.textField.currentEditor() == nil, "a disabled field opens nothing")
            field.display()
            DateFieldCalendar().picked()   // no field yet: nothing
            field.action = nil
            field.sendAction()             // no action: nothing
            let formatter = DateEntryFormatter(field: field)
            try expect(formatter.string(for: "x") == "x" && formatter.string(for: 3) == nil, "the formatter passes text through")
            var out: AnyObject?
            try expect(formatter.getObjectValue(&out, for: "1.2.3", errorDescription: nil) && (out as? String) == "1.2.3", "and back")
        }

        testRunner("Debug palette: Always on top, remembered") {
            let saved = UserDefaults.standard.object(forKey: UIGallery.paletteOnTopKey)
            defer { UserDefaults.standard.set(saved, forKey: UIGallery.paletteOnTopKey) }
            let box = NSButton(checkboxWithTitle: "Always on top", target: nil, action: nil)
            box.state = .off
            UIGallery.shared.paletteOnTopToggled(box)
            try expect(!UIGallery.paletteOnTop, "off")
            box.state = .on
            UIGallery.shared.paletteOnTopToggled(box)
            try expect(UIGallery.paletteOnTop, "on")
            UserDefaults.standard.removeObject(forKey: UIGallery.paletteOnTopKey)
            try expect(UIGallery.paletteOnTop, "on unless turned off")
        }
    }

    static func unwrap<T>(_ value: T?) throws -> T {
        guard let value = value else { throw Fail(description: "missing") }
        return value
    }
}

/// Counts the actions a control sends it.
final class ActionRecorder: NSObject {
    private(set) var count = 0
    @objc func fired(_ sender: Any?) { count += 1 }
}
