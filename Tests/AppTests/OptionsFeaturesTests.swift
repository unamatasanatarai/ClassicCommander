import Cocoa

/// Options → Formats, Language, FTP and Confirmations; Select → Show Same and Different Files and
/// Select New, Hide Same Files.
public enum OptionsFeaturesTests {
    struct Fail: Error, CustomStringConvertible { let description: String }

    static func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        if try !condition() { throw Fail(description: message) }
    }

    static func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("optfeat-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func file(_ name: String, size: Int64 = 1, modified: Date = Date(timeIntervalSince1970: 1_000_000), kind: FileEntry.Kind = .file) -> FileEntry {
        FileEntry(name: name, url: URL(fileURLWithPath: "/tmp/\(name)"), kind: kind, size: size, modified: modified, permissions: 0o644)
    }

    public static func run(testRunner: (String, () throws -> Void) -> Void) {
        testRunner("Formats: the three date places, clock and separators") {
            defer { EntryFormatter.shared = EntryFormatter(locale: .current) }
            let utc = TimeZone(identifier: "UTC")!
            let entry = FileEntry(name: "a", url: URL(fileURLWithPath: "/a"), kind: .file, size: 1,
                                  modified: Date(timeIntervalSince1970: 1_738_611_480), permissions: 0o644)   // 3.02.2025 19:38 UTC
            let standard = EntryFormatter(locale: Locale(identifier: "de_DE"), timeZone: utc)
            try expect(standard.date(entry) == "03.02.2025 19:38" && standard.date(entry, includeTime: false) == "03.02.2025", "DD.MM.YYYY by default")
            var f = DisplayFormats(dateParts: [.yyyy, .mm, .dd], twelveHourClock: true, dateSeparator: "-", timeSeparator: ".")
            try expect(EntryFormatter(locale: .current, timeZone: utc, formats: f).date(entry) == "2025-02-03 07.38 PM", "all of it")
            f = DisplayFormats(dateParts: [.m, .d, .yy], dateSeparator: "/")
            try expect(EntryFormatter(locale: .current, timeZone: utc, formats: f).date(entry, includeTime: false) == "2/3/25", "US, no zeros")
            f = DisplayFormats(dateParts: [.d, .m, .yyyy], dateSeparator: " ")
            try expect(EntryFormatter(locale: .current, timeZone: utc, formats: f).date(entry, includeTime: false) == "3 2 2025", "space")
            try expect(DisplayFormats(dateParts: [.dd, .d, .yy]).dateParts == DisplayFormats.standardParts
                       && DisplayFormats(dateParts: [.dd]).dateParts == DisplayFormats.standardParts, "two days or too few: the default")
            // Picking a part where another place has its kind swaps the two places.
            f = .standard
            f.setPart(.yyyy, at: 0)
            try expect(f.dateParts == [.yyyy, .mm, .dd], "year first: \(f.dateParts)")
            f.setPart(.m, at: 1)
            try expect(f.dateParts == [.yyyy, .m, .dd], "same kind in place: \(f.dateParts)")
            f.setPart(.d, at: 1)
            try expect(f.dateParts == [.yyyy, .d, .m], "day into the month's place: \(f.dateParts)")
            f.setPart(.yy, at: 5)
            try expect(f.dateParts == [.yyyy, .d, .m], "no such place")
            try expect(DatePart.allCases.map(\.label) == ["YYYY (2025)", "YY (25)", "MM (02)", "M (2)", "DD (03)", "D (3)"], "part names")
            let none = EntryFormatter(locale: Locale(identifier: "de_DE"), formats: DisplayFormats(thousandsSeparator: "", decimalSeparator: "."))
            try expect(none.grouped(1_234_567) == "1234567" && none.compact(90_522) == "88.4 k", "no grouping, dot decimal")
            // The decimal separator is a period unless Options says otherwise, whatever the locale.
            let comma = EntryFormatter(locale: Locale(identifier: "pl_PL"), formats: .standard)
            try expect(comma.compact(90_522) == "88.4 k", "period by default: \(comma.compact(90_522))")
            let chosen = EntryFormatter(locale: Locale(identifier: "en_US"), formats: DisplayFormats(decimalSeparator: ","))
            try expect(chosen.compact(90_522) == "88,4 k", "the comma when chosen: \(chosen.compact(90_522))")
            let german = EntryFormatter(locale: Locale(identifier: "de_DE"), formats: .standard)
            try expect(german.grouped(1_234_567) == "1.234.567" && german.compact(90_522) == "88,4 k",
                       "period thousands keep the comma: \(german.compact(90_522))")
            try expect(DisplayFormats.defaultDecimalSeparator(thousands: " ") == "." && DisplayFormats.defaultDecimalSeparator(thousands: ".") == ",",
                       "the default follows the thousands")
            let pl = FormatsOptionsPage(formats: .standard, locale: Locale(identifier: "pl_PL"))
            try expect(pl.decimals.popup.itemTitles == [",", ". <default>"], "Polish: the period is the default: \(pl.decimals.popup.itemTitles)")
            let space = EntryFormatter(locale: Locale(identifier: "en_US"), formats: DisplayFormats(thousandsSeparator: " "))
            try expect(space.grouped(1_234_567) == "1 234 567", "space grouping")
            try expect(DisplayFormats.separatorLabel("") == "None" && DisplayFormats.separatorLabel(" ") == "Space"
                       && DisplayFormats.separatorLabel("\u{a0}") == "Space" && DisplayFormats.separatorLabel(".") == ".", "separator names")
            // Saved files: the parts round trip; the old century and order become parts; unknown separators the default.
            let round = try JSONDecoder().decode(DisplayFormats.self, from: JSONEncoder().encode(DisplayFormats(dateParts: [.m, .yyyy, .d])))
            try expect(round.dateParts == [.m, .yyyy, .d], "round trip")
            let old = #"{"showCentury":true,"dateOrder":"yearMonthDay","dateSeparator":"x","timeSeparator":".","thousandsSeparator":"","decimalSeparator":","}"#
            let decoded = try JSONDecoder().decode(DisplayFormats.self, from: Data(old.utf8))
            try expect(decoded.dateParts == [.yyyy, .mm, .dd] && decoded.dateSeparator == nil && decoded.timeSeparator == "."
                       && decoded.thousandsSeparator == "" && decoded.decimalSeparator == "," && !decoded.twelveHourClock, "decoded: \(decoded)")
            for (order, parts) in [("monthDayYear", [DatePart.mm, .dd, .yy]), ("standard", [.dd, .mm, .yy])] {
                let d = try JSONDecoder().decode(DisplayFormats.self, from: Data(#"{"dateOrder":"\#(order)"}"#.utf8))
                try expect(d.dateParts == parts, "\(order): \(d.dateParts)")
            }
            let bad = try JSONDecoder().decode(DisplayFormats.self, from: Data(#"{"dateParts":["yy","yy","dd"]}"#.utf8))
            try expect(bad.dateParts == DisplayFormats.standardParts, "a broken list: the default")
            let empty = try JSONDecoder().decode(DisplayFormats.self, from: Data("{}".utf8))
            try expect(empty == .standard, "empty file: the defaults")
            // The panels' Date column grows with the format.
            let narrow = PanelView.fullDateWidth
            EntryFormatter.shared = EntryFormatter(locale: .current, formats: DisplayFormats(dateParts: [.dd, .mm, .yyyy], twelveHourClock: true))
            try expect(PanelView.fullDateWidth > narrow && PanelView.dateWidth(includeTime: true) == PanelView.fullDateWidth, "wider date column")
            // The settings carry them, and the commander puts them into the shared formatter.
            let display = try JSONDecoder().decode(DisplayOptions.self, from: JSONEncoder().encode(DisplayOptions.standard))
            try expect(display.formats == .standard && display.language == .english, "display options round trip")
            let dir = try tempDir()
            defer { try? FileManager.default.removeItem(at: dir) }
            let commander = CommandLineTests.makeCommander(left: dir, right: dir)
            var settings = commander.settings
            settings.display.formats = DisplayFormats(dateParts: [.yyyy, .mm, .dd])
            commander.settings = settings
            try expect(EntryFormatter.shared.formats.dateParts.first == .yyyy, "the commander applied the formats")
        }

        testRunner("Formats page: places, clock and separators change the formats; the default separator is marked") {
            let page = FormatsOptionsPage(formats: .standard, locale: Locale(identifier: "de_DE"))
            var got: DisplayFormats?
            page.onChange = { got = $0 }
            try expect(page.dateSeparators.popup.itemTitles == [". <default>", "-", "/", "Space"]
                       && page.timeSeparators.popup.itemTitles == [": <default>", "."]
                       && page.thousands.popup.itemTitles == [". <default>", ",", "Space", "'", "None"]
                       && page.decimals.popup.itemTitles == [", <default>", "."],
                       "marked defaults: \(page.thousands.popup.itemTitles) \(page.decimals.popup.itemTitles)")
            try expect(page.partPopups.map(\.indexOfSelectedItem) == [4, 2, 0], "DD MM YYYY")
            page.partPopups[0].selectItem(at: 0)            // YYYY in the first place
            page.changed(page.partPopups[0])
            try expect(got?.dateParts == [.yyyy, .mm, .dd] && page.partPopups.map(\.indexOfSelectedItem) == [0, 2, 4], "swapped, shown")
            page.clockCheckbox.state = .on
            page.dateSeparators.popup.selectItem(at: 1)     // "-"
            page.thousands.popup.selectItem(at: 4)          // None
            page.decimals.popup.selectItem(at: 1)           // "."
            page.changed(page.clockCheckbox)
            try expect(got == DisplayFormats(dateParts: [.yyyy, .mm, .dd], twelveHourClock: true, dateSeparator: "-",
                                             thousandsSeparator: "", decimalSeparator: "."), "formats: \(String(describing: got))")
            try expect(page.sample.stringValue.hasPrefix("2025-02-03") && page.sample.stringValue.contains("1234567"), "sample: \(page.sample.stringValue)")
            page.decimals.popup.selectItem(at: 0)           // ", <default>": German thousands are periods
            page.changed(nil)
            try expect(got?.decimalSeparator == nil, "the marked one is the default")
            page.formats = .standard
            try expect(page.thousands.popup.indexOfSelectedItem == 0 && page.partPopups[0].indexOfSelectedItem == 4, "synced back")
            // A default not among the offered ones comes first; a no-break space is the Space choice.
            let swiss = SeparatorChoice([".", ","], standard: "’")
            try expect(swiss.popup.itemTitles == ["’ <default>", ".", ","] && swiss.value == nil, "added: \(swiss.popup.itemTitles)")
            let polish = SeparatorChoice([".", " "], standard: "\u{a0}")
            try expect(polish.popup.itemTitles == [".", "Space <default>"], "space: \(polish.popup.itemTitles)")
            swiss.select(",")
            try expect(swiss.value == ",", "chosen")
            L10n.language = .polish
            defer { L10n.language = .english }
            try expect(L10n.tr(". <default>") == ". <domyślne>" && L10n.tr("Space <default>") == "Spacja <domyślne>", "translated mark")
        }

        testRunner("Language: Polish translations, English fallback, the Translator switches views and menus back and forth") {
            defer { L10n.language = .english }
            try expect(AppLanguage.english.label == "English" && AppLanguage.polish.label == "Polski", "names")
            try expect(L10n.tr("Cancel") == "Cancel", "English is the source")
            L10n.language = .polish
            try expect(L10n.tr("Cancel") == "Anuluj" && L10n.tr("Find Files…") == "Szukaj plików…" && L10n.tr("Date:") == "Data:", "exact and with … or :")
            try expect(L10n.tr("Not a known text") == "Not a known text" && L10n.tr("Nothing:") == "Nothing:", "missing: English")
            try expect(L10n.tr("Cancel", in: .english) == "Cancel", "asked for English")
            // Views: labels, buttons, pop-ups, segments, placeholders; tables and marked controls stay.
            let root = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
            let label = NSTextField(labelWithString: "Formats")
            let button = NSButton(title: "Cancel", target: nil, action: nil)
            let colourful = NSButton(title: "Cancel", target: nil, action: nil)
            colourful.attributedTitle = NSAttributedString(string: "Cancel", attributes: [.foregroundColor: NSColor.systemGreen])
            let popup = NSPopUpButton()
            popup.addItems(withTitles: ["<default>", "."])
            let segments = NSSegmentedControl(labels: ["Left panel", "Right panel"], trackingMode: .selectOne, target: nil, action: nil)
            let field = NSTextField(string: "Cancel")   // typed text: never translated
            field.placeholderString = "Search settings"
            let table = NSTableView()
            let tableLabel = NSTextField(labelWithString: "Files")
            table.addSubview(tableLabel)
            let kept = NSPopUpButton()
            kept.addItems(withTitles: ["Files"])
            kept.identifier = Translator.keepAsIs
            for v in [label, button, colourful, popup, segments, field, table, kept] as [NSView] { root.addSubview(v) }
            Translator.translate(root)
            try expect(label.stringValue == "Formaty" && button.title == "Anuluj" && popup.itemTitles == ["<domyślne>", "."]
                       && segments.label(forSegment: 1) == "Prawy panel" && field.placeholderString == "Szukaj ustawień"
                       && field.stringValue == "Cancel",
                       "translated: \(label.stringValue) \(button.title) \(popup.itemTitles) \(segments.label(forSegment: 1) ?? "") \(field.placeholderString ?? "") \(field.stringValue)")
            try expect(tableLabel.stringValue == "Files" && kept.itemTitles == ["Files"], "data left alone")
            if colourful.cell is SquareButtonCell {
                try expect(colourful.title == "Cancel", "a title in its own colour keeps its attributed title")
            }
            label.stringValue = "Panels"                // the code changes a text: the new English
            Translator.translate(root)
            try expect(label.stringValue == "Panele", "new text translated")
            L10n.language = .english
            Translator.translate(root)
            try expect(label.stringValue == "Panels" && button.title == "Cancel" && segments.label(forSegment: 0) == "Left panel", "back to English")
            // Menus, with their submenus.
            let menu = NSMenu(title: "Select")
            let item = menu.addItem(withTitle: "Invert Selection", action: nil, keyEquivalent: "")
            let sub = NSMenu(title: "Window")
            sub.addItem(withTitle: "Minimize", action: nil, keyEquivalent: "")
            menu.addItem(.separator())
            menu.addItem(withTitle: "Window", action: nil, keyEquivalent: "").submenu = sub
            L10n.language = .polish
            Translator.translate(menu)
            try expect(menu.title == "Zaznacz" && item.title == "Odwróć zaznaczenie" && sub.items[0].title == "Minimalizuj", "menus")
            let window = NSWindow(contentRect: root.frame, styleMask: [.titled], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.contentView = root
            Translator.translate(window)
            try expect(label.stringValue == "Panele", "a window's views")
            // Esc still finds the translated Cancel.
            try expect(Modal.escapeButton(in: [NSButton(title: "OK", target: nil, action: nil), button]) === button, "Anuluj is Cancel")
            // The function key bar names its buttons in the language.
            try expect(FunctionKeyBar().title(for: .copy).hasSuffix("Kopiuj"), "function keys")
            // The Options page list names its pages in the language, keeping the selection.
            let list = PageList(pages: ["General", "Formats"])
            list.frame = NSRect(x: 0, y: 0, width: 160, height: 100)
            list.select(1)
            func names() -> [String] {
                guard let table = list.documentView as? NSTableView else { return [] }
                return (0..<table.numberOfRows).compactMap {
                    (table.view(atColumn: 0, row: $0, makeIfNecessary: true)?.subviews.first as? NSTextField)?.stringValue
                }
            }
            Translator.translate(list)
            try expect(names() == ["Ogólne", "Formaty"], "page list in Polish: \(names())")
            L10n.language = .english
            Translator.translate(list)
            try expect(names() == ["General", "Formats"] && (list.documentView as? NSTableView)?.selectedRow == 1,
                       "page list back in English, selection kept: \(names())")
        }

        testRunner("Confirmations: which deletes and overwrites are asked about, and what the question names") {
            typealias P = ConfirmationPolicy
            let plain = P.Facts(name: "a.txt"), full = P.Facts(name: "media", isNonEmptyFolder: true)
            let locked = P.Facts(name: "lock", isReadOnly: true), dot = P.Facts(name: ".env", isHidden: true)
            var o = ConfirmationOptions()
            try expect(P.deleteNotes([plain], permanently: false, options: o) == [], "asked, nothing to point out")
            try expect(P.deleteNotes([full, locked, dot], permanently: true, options: o)
                       == ["Not empty: “media”", "Read-only: “lock”", "Hidden: “.env”"], "every kind named")
            o.moveToTrash = false
            try expect(P.deleteNotes([plain], permanently: false, options: o) == nil, "Trash question off: not asked")
            try expect(P.deleteNotes([plain, full], permanently: false, options: o) == ["Not empty: “media”"], "still asked for a full folder")
            try expect(P.deleteNotes([plain], permanently: true, options: o) == [], "permanent deletes asked separately")
            o.deletePermanently = false
            o.deleteNonEmptyFolders = false
            o.readOnlyFiles = false
            o.hiddenFiles = false
            try expect(P.deleteNotes([full, locked, dot], permanently: true, options: o) == nil, "everything off: never asked")
            let many = (1...5).map { P.Facts(name: "f\($0)", isHidden: true) }
            try expect(P.note("Hidden", many) == "Hidden: “f1”, “f2”, “f3” and 2 more", "long lists shortened")
            // Overwrite.
            o = ConfirmationOptions()
            try expect(P.asksBeforeOverwrite(nil, options: o), "on: always")
            o.overwriteFiles = false
            try expect(!P.asksBeforeOverwrite(nil, options: o) && !P.asksBeforeOverwrite(plain, options: o), "off: replaced")
            try expect(P.asksBeforeOverwrite(locked, options: o) && P.asksBeforeOverwrite(dot, options: o), "read-only and hidden still asked")
            o.readOnlyFiles = false
            o.hiddenFiles = false
            try expect(!P.asksBeforeOverwrite(locked, options: o) && !P.asksBeforeOverwrite(dot, options: o), "all off")
            // Saved settings: missing keys are on.
            let decoded = try JSONDecoder().decode(ConfirmationOptions.self, from: Data(#"{"overwriteFiles":false}"#.utf8))
            try expect(!decoded.overwriteFiles && decoded.moveToTrash && decoded.dragAndDrop, "decoded")
            let operation = try JSONDecoder().decode(OperationOptions.self, from: Data("{}".utf8))
            try expect(operation.confirmations == .standard, "operation options without confirmations")
            // Facts from the disk and from a server.
            let dir = try tempDir()
            defer {
                try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: dir.appendingPathComponent("ro").path)
                try? FileManager.default.removeItem(at: dir)
            }
            let folder = dir.appendingPathComponent("full", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data().write(to: folder.appendingPathComponent("x"))
            try FileManager.default.createDirectory(at: dir.appendingPathComponent("empty"), withIntermediateDirectories: true)
            try Data().write(to: dir.appendingPathComponent(".hidden"))
            try Data().write(to: dir.appendingPathComponent("ro"))
            try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: dir.appendingPathComponent("ro").path)
            try expect(P.facts(atLocal: folder).isNonEmptyFolder && !P.facts(atLocal: dir.appendingPathComponent("empty")).isNonEmptyFolder, "folders")
            try expect(P.facts(atLocal: dir.appendingPathComponent(".hidden")).isHidden, "dot file hidden")
            try expect(P.facts(atLocal: dir.appendingPathComponent("ro")).isReadOnly, "read-only")
            try expect(!P.facts(atLocal: dir.appendingPathComponent("missing")).isReadOnly, "missing: nothing")
            let local = FileEntry(name: "full", url: folder, kind: .directory, size: nil, modified: nil, permissions: 0o755)
            try expect(P.facts(for: local) == P.Facts(name: "full", isNonEmptyFolder: true), "entry on this Mac")
            let remote = FileEntry(name: ".cfg", url: URL(string: "ftp://h/.cfg")!, kind: .directory, size: nil, modified: nil, permissions: nil)
            try expect(P.facts(for: remote) == P.Facts(name: ".cfg", isNonEmptyFolder: true, isHidden: true), "entry on a server")
        }

        testRunner("Confirmations in use: delete without asking, overwrite without asking, drop without the dialog") {
            let dir = try tempDir()
            defer { try? FileManager.default.removeItem(at: dir) }
            let left = dir.appendingPathComponent("l", isDirectory: true), right = dir.appendingPathComponent("r", isDirectory: true)
            for d in [left, right] { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
            try Data("1".utf8).write(to: left.appendingPathComponent("a.txt"))
            let commander = CommandLineTests.makeCommander(left: left, right: right)
            let prompts = StubPrompts()
            commander.fileCommands.prompts = prompts
            commander.fileCommands.runInBackground = false
            var trashed: [URL] = []
            commander.fileCommands.trash = { urls in trashed = urls; var r = OperationReport(); r.done = urls.count; return r }
            commander.reloadPanels()
            commander.leftView.model.focus(name: "a.txt", visibleRows: 10)
            var settings = commander.settings
            settings.operation.confirmations.moveToTrash = false
            commander.settings = settings
            prompts.confirmAnswer = false
            commander.fileCommands.delete()
            try expect(trashed.map(\.lastPathComponent) == ["a.txt"], "not asked, moved to the Trash")
            settings.operation.confirmations = .standard
            commander.settings = settings
            trashed = []
            commander.leftView.model.focus(name: "a.txt", visibleRows: 10)
            commander.fileCommands.delete()
            try expect(trashed.isEmpty && prompts.lastMessage.hasPrefix("Move “a.txt” to the Trash?"), "asked and refused")
            // Overwrite: replaced without asking when off; the question otherwise.
            let conflict = TransferConflict(source: .local(left.appendingPathComponent("a.txt")), target: .local(right.appendingPathComponent("a.txt")),
                                            sourceSize: 1, sourceDate: nil, targetSize: 1, targetDate: nil)
            prompts.conflict = .skip
            try expect(commander.fileCommands.resolveConflict(conflict) == .skip && prompts.conflicts.count == 1, "asked")
            settings.operation.confirmations.overwriteFiles = false
            commander.settings = settings
            try expect(commander.fileCommands.resolveConflict(conflict) == .replace && prompts.conflicts.count == 1, "replaced at once")
            try expect(FileCommands.targetFacts(.local(right.appendingPathComponent("a.txt")))?.name == "a.txt", "local target facts")
            // Drag and drop off: the Copy dialog is skipped, the drop's folder taken as it is.
            settings.operation.confirmations.dragAndDrop = false
            commander.settings = settings
            prompts.answer = "/nowhere-asked"
            let entry = commander.leftView.model.allEntries.first { $0.name == "a.txt" }!
            commander.fileCommands.drop(PanelDrop(entries: [entry], source: commander.leftView, target: commander.rightView,
                                                  folder: right, folderRow: nil, move: false))
            try expect(prompts.lastDefault.isEmpty, "the Copy dialog was not shown")
            // The stand-in prompts pass every other question on.
            let given = TargetAsGiven(prompts)
            prompts.answer = "typed"
            try expect(given.askText(title: "", message: "", defaultValue: "", okTitle: "") == "typed", "text passed on")
            prompts.confirmAnswer = true
            try expect(given.confirm(title: "", message: "m", okTitle: ""), "confirm passed on")
            try expect(given.askUnpack(archiveName: "a.zip", defaultTarget: "/t")?.target == "/t", "unpack passed on")
            try expect(given.resolveConflict(conflict) == .skip, "conflict passed on")
            given.showProblems(title: "", report: { var r = OperationReport(); r.errors = ["x"]; return r }())
            try expect(prompts.problems.contains("x"), "problems passed on")
            try expect(given.askTransfer(TransferQuestion(verb: "Copy", message: "", defaultTarget: "/d/", count: { _, _ in TransferStats() }))?.target == "/d/",
                       "target as given")
        }

        testRunner("FTP options: retries, ports, address, stall limit, log, defaults for new connections, resuming") {
            defer { FTPOptions.current = .standard }
            var o = FTPOptions()
            try expect(o.curlArguments == ["--speed-limit", "1", "--speed-time", "90", "--retry", "2", "--retry-delay", "5"], "defaults")
            o.retries = 0
            try expect(!o.curlArguments.contains("--retry"), "no retries")
            try expect(o.activePortArgument == "-", "this Mac's address")
            o.limitPorts = true
            o.portRangeStart = 11000
            o.portRangeEnd = 10000
            try expect(o.activePortArgument == ":10000-11000", "range, in order")
            o.useExternalAddress = true
            o.externalAddress = " 203.0.113.7 "
            try expect(o.activePortArgument == "203.0.113.7:10000-11000", "address and range")
            o.limitPorts = false
            o.externalAddress = "bad host; rm"
            try expect(o.activePortArgument == "-", "an unsafe address is not used")
            try expect(FTPOptions.validAddress("home.example.org") != nil && FTPOptions.validAddress("") == nil
                       && FTPOptions.validAddress("a\nb") == nil, "addresses")
            let clamped = try JSONDecoder().decode(FTPOptions.self, from: Data(#"{"retries":99,"stallSeconds":1,"portRangeStart":5}"#.utf8))
            try expect(clamped.retries == 20 && clamped.stallSeconds == 5 && clamped.portRangeStart == 1024 && clamped.passiveByDefault, "clamped")
            // The client uses them.
            var profile = FTPProfile()
            profile.host = "h"
            profile.passive = false
            let client = FTPClient(profile: profile, password: "secret")
            var active = FTPOptions()
            active.limitPorts = true
            client.optionsOverride = active
            let args = client.baseArguments().args
            try expect(args.contains(":10000-11000") && args.contains("--retry"), "client arguments: \(args)")
            // New connections start with the defaults.
            FTPOptions.current.passiveByDefault = false
            FTPOptions.current.defaultTransferMode = .automatic
            let fresh = FTPProfile()
            try expect(!fresh.passive && fresh.transferMode == .automatic, "new connection defaults")
            // The log: one line per call, only when on, never the password.
            let dir = try tempDir()
            defer { try? FileManager.default.removeItem(at: dir) }
            var logging = FTPOptions()
            logging.logPath = dir.appendingPathComponent("sub/ftp.log").path
            logging.log(host: "h:21", command: "LIST", outcome: "OK")
            try expect(!FileManager.default.fileExists(atPath: logging.logURL.path), "off: no file")
            logging.writeLog = true
            logging.log(host: "h:21", command: "LIST /", outcome: "OK")
            logging.log(host: "h:21", command: "RETR a", outcome: "failed (7)")
            let text = try String(contentsOf: logging.logURL, encoding: .utf8)
            try expect(text.components(separatedBy: "\n").count == 3 && text.contains("h:21  RETR a  →  failed (7)"), "log: \(text)")
            // Stalled transfers are resumed, a few times, only for stalls and drops.
            var calls: [Bool] = []
            try TransferManager.resumingWhenStalled(first: false, cancel: nil) { resume in
                calls.append(resume)
                if calls.count < 3 { throw FTPError.timeout }
            }
            try expect(calls == [false, true, true], "resumed: \(calls)")
            calls = []
            var off = FTPOptions()
            off.resumeStalled = false
            do {
                try TransferManager.resumingWhenStalled(first: false, cancel: nil, options: off) { _ in calls.append(true); throw FTPError.connectionLost }
                throw Fail(description: "should fail")
            } catch FTPError.connectionLost {}
            try expect(calls.count == 1, "off: once")
            calls = []
            do {
                try TransferManager.resumingWhenStalled(first: true, cancel: nil) { _ in calls.append(true); throw FTPError.connectionLost }
            } catch FTPError.connectionLost {}
            try expect(calls.count == TransferManager.maxResumes + 1, "gives up")
            do {
                try TransferManager.resumingWhenStalled(first: false, cancel: nil) { _ in throw FTPError.authentication }
            } catch FTPError.authentication {}
            try expect(NewConnectionPlace.newTab.label.contains("tab") && NewConnectionPlace.activePanel.label.contains("active"), "places")
        }

        testRunner("FTP page and Confirmations page: controls change the options") {
            let page = FTPOptionsPage(options: .standard)
            var got: FTPOptions?
            page.onChange = { got = $0 }
            page.retries.stepper.integerValue = 4
            page.retries.stepped()
            page.delay.stepper.integerValue = 9
            page.delay.stepped()
            try expect(got?.retries == 4 && got?.retryDelay == 9 && page.retries.integerValue == 4, "steppers")
            page.modePopup.selectItem(at: 1)
            page.placePopup.selectItem(at: 1)
            page.passiveCheckbox.state = .off
            page.portsCheckbox.state = .on
            page.addressCheckbox.state = .on
            page.addressField.stringValue = "bad host"
            page.resumeCheckbox.state = .off
            page.logCheckbox.state = .on
            page.log.stringValue = "  "
            page.changed(nil)
            try expect(got?.defaultTransferMode == .text && got?.openConnectionsIn == .newTab && got?.passiveByDefault == false
                       && got?.limitPorts == true && got?.resumeStalled == false && got?.writeLog == true
                       && got?.logPath == FTPOptions.standard.logPath, "options: \(String(describing: got))")
            try expect(!page.status.isHidden && page.portStartField.isEnabled && !page.stallField.isEnabled, "bad address shown, fields enabled")
            Modal.answerPanel = { _ in [URL(fileURLWithPath: "/tmp/x.log")] }
            defer { Modal.answerPanel = nil }
            page.chooseLog()
            try expect(got?.logPath == "/tmp/x.log", ">> chose the log file")
            Modal.answerPanel = { _ in [] }
            page.chooseLog()
            try expect(got?.logPath == "/tmp/x.log", "cancelled: unchanged")

            let confirm = ConfirmationsOptionsPage(options: .standard)
            var options: ConfirmationOptions?
            confirm.onChange = { options = $0 }
            confirm.boxes[3].0.state = .off
            confirm.changed()
            try expect(options?.overwriteFiles == false && options?.moveToTrash == true, "overwrite off")
        }

        testRunner("Options: hints name a command's keys, and say nothing of keys the user unbound") {
            let suite = "OptFeat-\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let store = SettingsStore(defaults: defaults)
            let options = OptionsWindowController(store: store)
            defer { options.window?.close() }
            let bound = options.autoRefreshRadios.first?.title ?? ""
            try expect(bound.hasPrefix("Off (press "), "the refresh keys named: \(bound)")
            var unbound = store.settings
            unbound.keys = KeyBindings([:])
            store.save(unbound)
            let none = options.autoRefreshRadios.first?.title ?? ""
            try expect(none == "Off (manual refresh only)", "no keys, no shortcut named: \(none)")
        }

        testRunner("Options: the new pages, the language choice, saved and exported") {
            defer { L10n.language = .english }
            let suite = "OptFeat-\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let store = SettingsStore(defaults: defaults)
            let options = OptionsWindowController(store: store)
            defer { options.window?.close() }
            for title in ["Formats", "Confirmations", "FTP"] {
                guard let index = options.pageIndex(for: title) else { throw Fail(description: "no page \(title)") }
                options.showPage(index)
                try expect(options.visiblePageTitle == title, "shows \(title)")
            }
            options.formatsPage.onChange?(DisplayFormats(dateParts: [.yyyy, .mm, .dd]))
            options.confirmationsPage.onChange?({ var c = ConfirmationOptions(); c.dragAndDrop = false; return c }())
            var ftp = FTPOptions()
            ftp.retries = 7
            options.ftpPage.onChange?(ftp)
            options.languagePopup.selectItem(at: 1)
            options.languageChosen()
            try expect(store.display.formats.dateParts.first == .yyyy && !store.settings.operation.confirmations.dragAndDrop
                       && store.settings.ftp.retries == 7 && store.display.language == .polish, "saved live")
            let reloaded = SettingsStore(defaults: defaults)
            try expect(reloaded.settings.ftp.retries == 7, "FTP options saved")
            let exported = try SettingsFile.importing(SettingsFile.export(store.settings), onto: .standard)
            try expect(exported.ftp.retries == 7 && exported.display.language == .polish, "exported and imported")
            // The app applies the language and the FTP options when the settings change.
            let app = AppDelegate(settings: store, windowAutosaveName: "")
            app.activatesApp = false
            let savedMenu = NSApp.mainMenu
            defer { NSApp.mainMenu = savedMenu }
            app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
            defer { app.commanderView?.window?.close() }
            try expect(L10n.language == .polish && FTPOptions.current.retries == 7, "launched in Polish")
            try expect(NSApp.mainMenu?.items.compactMap(\.submenu).contains { $0.title == "Zaznacz" } == true, "menus in Polish")
            var english = store.settings
            english.display.language = .english
            store.save(english)
            try expect(L10n.language == .english && NSApp.mainMenu?.items.compactMap(\.submenu).contains { $0.title == "Select" } == true,
                       "switched back at once")
            FTPOptions.current = .standard
            // The Select menu ticks the comparison.
            guard let commander = app.commanderView,
                  let select = NSApp.mainMenu?.items.compactMap(\.submenu).first(where: { $0.title == "Select" }),
                  let show = select.items.first(where: { ($0.representedObject as? String) == CommandAction.compareShowStatus.rawValue })
            else { throw Fail(description: "no Show Same and Different Files item") }
            commander.perform(.compareShowStatus)
            _ = app.validateMenuItem(show)
            try expect(show.state == .on, "ticked")
            commander.perform(.compareShowStatus)
            _ = app.validateMenuItem(show)
            try expect(show.state == .off, "unticked")
            let window = NSApp.windowsMenu
            app.menuNeedsUpdate(window ?? NSMenu())
        }

        testRunner("Compare: same, newer, older and only-here in both panels, kept up to date; select new, hide same") {
            let old = Date(timeIntervalSince1970: 1_000_000), new = Date(timeIntervalSince1970: 2_000_000)
            let left = [FileEntry.parent(of: URL(fileURLWithPath: "/x/l")), file("same"), file("newer", modified: new), file("older", modified: old),
                        file("size", size: 2), file("onlyL"), file("kind"), file("dir", kind: .directory)]
            let right = [file("same"), file("newer", modified: old), file("older", modified: new), file("size", size: 3),
                         file("onlyR"), file("kind", kind: .directory), file("dir", kind: .directory)]
            let s = PanelComparison.statuses(left: left, right: right)
            try expect(s.left == ["same": .same, "newer": .newer, "older": .older, "size": .newer, "onlyL": .onlyHere, "kind": .newer, "dir": .same],
                       "left: \(s.left)")
            try expect(s.right == ["same": .same, "newer": .older, "older": .newer, "size": .newer, "onlyR": .onlyHere, "kind": .newer, "dir": .same],
                       "right: \(s.right)")
            try expect(PanelComparison.summary(s) == "2 same · 4 different · 1 only left · 1 only right", PanelComparison.summary(s))
            for status in [PanelComparison.Status.same, .newer, .older, .onlyHere] {
                try expect(PanelView.comparisonColour(status) != .clear, "a colour for \(status)")
            }
            // In the panels.
            let dir = try tempDir()
            defer { try? FileManager.default.removeItem(at: dir) }
            let l = dir.appendingPathComponent("l", isDirectory: true), r = dir.appendingPathComponent("r", isDirectory: true)
            for d in [l, r] { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
            try Data("a".utf8).write(to: l.appendingPathComponent("both.txt"))
            try Data("a".utf8).write(to: r.appendingPathComponent("both.txt"))
            try Data("b".utf8).write(to: l.appendingPathComponent("left.txt"))
            let commander = CommandLineTests.makeCommander(left: l, right: r)
            commander.toggleComparison()
            try expect(commander.showsComparison && commander.leftView.comparison?["left.txt"] == .onlyHere
                       && commander.rightView.comparison?["both.txt"] == .same, "marked")
            try Data("c".utf8).write(to: r.appendingPathComponent("right.txt"))
            commander.reloadPanels()
            let rep = commander.rightView.bitmapImageRepForCachingDisplay(in: commander.rightView.bounds)!
            commander.rightView.cacheDisplay(in: commander.rightView.bounds, to: rep)   // drawing brings it up to date
            try expect(commander.rightView.comparison?["right.txt"] == .onlyHere, "updated after a reload")
            commander.toggleComparison()
            try expect(commander.leftView.comparison == nil && !commander.showsComparison, "off")
            commander.updateComparison()
            try expect(commander.leftView.comparison == nil, "nothing while off")
            commander.perform(.compareHideSame)
            try expect(commander.leftView.model.marked == ["left.txt"] && commander.leftView.model.showsMarkedOnly
                       && commander.rightView.model.marked == ["right.txt"], "new selected, the same hidden")
            try FileManager.default.removeItem(at: l.appendingPathComponent("left.txt"))
            try FileManager.default.removeItem(at: r.appendingPathComponent("right.txt"))
            commander.reloadPanels()
            commander.selectNewHideSame()
            try expect(commander.leftView.model.marked.isEmpty, "identical folders")
        }

        testRunner("Formats: the status line follows a new decimal separator at once") {
            let saved = EntryFormatter.shared
            defer { EntryFormatter.shared = saved }
            let dir = try tempDir()
            defer { try? FileManager.default.removeItem(at: dir) }
            try Data(count: 1536).write(to: dir.appendingPathComponent("a.bin"))   // 1,5 KB
            let commander = CommandLineTests.makeCommander(left: dir, right: dir)
            var settings = commander.settings
            for decimal in [",", "."] {
                settings.display.formats.decimalSeparator = decimal
                commander.settings = settings
                let text = commander.leftView.cachedSummary()
                try expect(text.hasSuffix("1\(decimal)5 KB"), "decimal \(decimal): \(text)")
            }
        }

        testRunner("Active button: windows forget it when they close") {
            AppWindows.styleButtonsWhenShown()
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let ok = NSButton(title: "OK", target: nil, action: nil)
            ok.keyEquivalent = "\r"
            let other = NSButton(title: "Other", target: nil, action: nil)
            other.frame = NSRect(x: 100, y: 0, width: 80, height: 30)
            window.contentView?.addSubview(ok)
            window.contentView?.addSubview(other)
            // Tab: the button it lands on becomes active (after AppKit moved the focus).
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                         characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: KeyCode.tab)!
            window.makeFirstResponder(other)
            _ = AppWindows.handleDialogKey(event, in: window)
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            try expect(ActiveButton.isActive(other) && !ActiveButton.isActive(NSButton()), "followed the focus (\(String(describing: window.firstResponder))); a button in no window never is")
            window.close()
            try expect(ActiveButton.isActive(ok), "closed: back to the main action")
            ActiveButton.reset(in: window)
        }

        testRunner("Active button: never two outlines; an alert opening on Cancel's focus moves it to the active button") {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { ActiveButton.reset(in: window); window.close() }
            let trash = NSButton(title: "Move to Trash", target: nil, action: nil)
            trash.keyEquivalent = "\r"
            let cancel = NSButton(title: "Cancel", target: nil, action: nil)
            cancel.frame = NSRect(x: 150, y: 0, width: 100, height: 30)
            for b in [trash, cancel] { window.contentView?.addSubview(b) }
            window.makeFirstResponder(cancel)
            if let cell = cancel.cell as? SquareButtonCell {
                // Focused but not active: drawn without the accent, whether or not the window is key.
                try expect(!cell.showsFocusOutline(in: cancel) && cell.activeOutline(in: cancel) == nil, "focus alone is no outline")
            }
            ActiveButton.focusActive(in: window)
            try expect(window.firstResponder === trash && ActiveButton.isActive(trash), "focus moved to the active button")
            ActiveButton.focusActive(in: window)   // already there: nothing to do
            try expect(window.firstResponder === trash, "stays")
            // A window with no active button at all still shows the focus of a push button.
            let plain = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 60), styleMask: [.titled], backing: .buffered, defer: false)
            plain.isReleasedWhenClosed = false
            defer { plain.close() }
            let lone = NSButton(title: "Go", target: nil, action: nil)
            plain.contentView?.addSubview(lone)
            plain.makeKeyAndOrderFront(nil)
            plain.makeFirstResponder(lone)
            if let cell = lone.cell as? SquareButtonCell, SquareControls.hasFocus(lone) {
                try expect(cell.showsFocusOutline(in: lone), "no active button: the focus shows")
            }
        }
    }
}
