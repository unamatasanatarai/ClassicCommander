import AppKit

/// Every alert, prompt and dialog keeps the same margin around its buttons, and no extra space.
public enum DialogMarginTests {
    typealias Fail = CommanderTests.TestFailure

    /// Space between the outermost push buttons and the window's bottom and right edges.
    static func buttonGaps(_ window: NSWindow) -> (bottom: CGFloat, right: CGFloat) {
        let content = window.contentView!
        content.layoutSubtreeIfNeeded()
        let rects = CommanderTests.allViews(NSButton.self, in: content)
            .filter { $0.bezelStyle == .rounded && !$0.isHidden }
            .map { content.convert($0.alignmentRect(forFrame: $0.frame), from: $0.superview) }
        return (rects.map(\.minY).min() ?? -1, content.bounds.width - (rects.map(\.maxX).max() ?? 0))
    }

    public static func run(testRunner: (String, () throws -> Void) -> Void) {
        testRunner("Dialogs: Synchronize grows only taller, into its list; the progress bar is as wide as the list") {
            let base = FileManager.default.temporaryDirectory.appendingPathComponent("SyncLayout-\(UUID().uuidString)")
            let l = base.appendingPathComponent("L"), r = base.appendingPathComponent("R")
            for d in [l, r] { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
            defer { try? FileManager.default.removeItem(at: base) }
            try Data("a".utf8).write(to: l.appendingPathComponent("a.txt"))
            let cfg = SyncConfiguration(left: l, right: r)
            let plan = SyncPlan(rows: try SyncEngine.compare(cfg).rows, config: cfg)
            let sheet = SyncConfirmationController(plan: plan, config: cfg)
            let window = sheet.window!
            guard window.minSize.width == window.maxSize.width, abs(window.minSize.width - window.frame.width) < 0.5 else {
                throw Fail(description: "width not fixed: \(window.minSize) … \(window.maxSize), frame \(window.frame.size)")
            }
            let content = window.contentView!
            let scroll = sheet.table.enclosingScrollView!
            func layout(height: CGFloat) -> (list: NSRect, button: NSRect) {
                window.setContentSize(NSSize(width: content.bounds.width, height: height))
                content.layoutSubtreeIfNeeded()
                return (content.convert(scroll.frame, from: scroll.superview),
                        content.convert(sheet.startButton.frame, from: sheet.startButton.superview))
            }
            let h = content.bounds.height
            let short = layout(height: h), tall = layout(height: h + 200)
            guard abs(tall.list.height - short.list.height - 200) < 0.5, abs(tall.button.minY - short.button.minY) < 0.5 else {
                throw Fail(description: "list \(short.list) → \(tall.list), button \(short.button) → \(tall.button)")
            }
            sheet.runSynchronously = true
            sheet.start()
            content.layoutSubtreeIfNeeded()
            let list = content.convert(scroll.frame, from: scroll.superview)
            let bar = content.convert(sheet.progress.frame, from: sheet.progress.superview)
            guard !sheet.progress.isHidden, abs(bar.minX - list.minX) < 0.5, abs(bar.maxX - list.maxX) < 0.5 else {
                throw Fail(description: "progress \(bar) vs list \(list)")
            }
            sheet.close()
        }

        testRunner("Dialogs: the Color page keeps its colour wells at the start when the window widens") {
            let suite = "ColorGrid-\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let options = OptionsWindowController(store: SettingsStore(defaults: defaults))
            options.showPage(options.pageIndex(for: "Appearance") ?? 5)
            let window = options.window!
            let content = window.contentView!
            guard let grid = CommanderTests.allViews(NSColorWell.self, in: content).first?.superview else {
                throw Fail(description: "no colour wells")
            }
            func frame(width: CGFloat) -> NSRect {
                window.setContentSize(NSSize(width: width, height: content.bounds.height))
                content.layoutSubtreeIfNeeded()
                return content.convert(grid.frame, from: grid.superview)
            }
            let narrow = frame(width: window.contentRect(forFrameRect: NSRect(origin: .zero, size: window.minSize)).width)
            let wide = frame(width: narrow.maxX + 600)
            guard narrow == wide else { throw Fail(description: "wells moved: \(narrow) → \(wide)") }
            options.close()
        }
        testRunner("Dialogs: every Options page fits above the buttons at the smallest window size") {
            let suite = "OptionsFit-\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let options = OptionsWindowController(store: SettingsStore(defaults: defaults))
            let window = options.window!
            let content = window.contentView!
            window.setContentSize(window.contentRect(forFrameRect: NSRect(origin: .zero, size: window.minSize)).size)
            let ok = try CommanderTests.findView(NSButton.self, in: content, where: { $0.title == "OK" })
            for title in ["General", "Panels", "Selection & Mouse", "Quick Search", "Operations", "Appearance"] {
                options.showPage(options.pageIndex(for: title) ?? -1)
                content.layoutSubtreeIfNeeded()
                guard let page = content.subviews.first(where: {
                    $0 is NSStackView && !$0.isHidden && $0.subviews.count > 2 && $0 !== ok.superview   // not the Apply/Cancel/OK row
                }) else {
                    throw Fail(description: "no page for \(title)")
                }
                let frame = page.frame, okFrame = content.convert(ok.frame, from: ok.superview)
                guard frame.minY >= okFrame.maxY + AppWindows.Layout.sectionSpacing,
                      frame.height >= page.fittingSize.height - 1,
                      frame.maxY <= content.bounds.maxY else {
                    throw Fail(description: "\(title) does not fit: page \(frame) fitting \(page.fittingSize), OK \(okFrame)")
                }
            }
            // The Shortcuts table grows with the window: no empty band under its buttons.
            options.showPage(options.pageIndex(for: "Shortcuts") ?? -1)
            func shortcutsBottom(height: CGFloat) -> (page: NSRect, ok: NSRect) {
                window.setContentSize(NSSize(width: content.bounds.width, height: height))
                content.layoutSubtreeIfNeeded()
                return (options.shortcutsPage.frame, content.convert(ok.frame, from: ok.superview))
            }
            let short = shortcutsBottom(height: content.bounds.height), tall = shortcutsBottom(height: content.bounds.height + 300)
            guard abs(tall.page.height - short.page.height - 300) < 1,
                  tall.page.minY - tall.ok.maxY < AppWindows.Layout.sectionSpacing * 3 else {
                throw Fail(description: "Shortcuts page does not fill: \(short.page) → \(tall.page), OK \(tall.ok)")
            }
            options.close()
        }
        testRunner("Dialogs: widening Find Files widens its inputs; labels and small controls stay put") {
            let dir = FileManager.default.temporaryDirectory
            let view = CommanderView(model: CommanderModel(left: PanelModel(directory: dir), right: PanelModel(directory: dir)))
            let suite = "FindFilesResize-\(UUID().uuidString)"
            defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
            let dialog = FindFilesWindowController(commander: view, defaults: UserDefaults(suiteName: suite)!)
            let window = dialog.window!
            let content = window.contentView!
            func frames(_ views: [NSView], width: CGFloat) -> [NSRect] {
                window.setContentSize(NSSize(width: width, height: 580))
                content.layoutSubtreeIfNeeded()
                return views.map { content.convert($0.frame, from: $0.superview) }
            }
            dialog.tabs.selectTabViewItem(at: 0)
            let narrow = frames([dialog.searchFor, dialog.findTextField, dialog.regexBox], width: 760)
            let wide = frames([dialog.searchFor, dialog.findTextField, dialog.regexBox], width: 1060)
            for i in 0..<2 {
                guard abs(wide[i].minX - narrow[i].minX) < 0.5, abs(wide[i].width - narrow[i].width - 300) < 0.5 else {
                    throw Fail(description: "General input \(i): \(narrow[i]) → \(wide[i]), expected same x and 300 wider")
                }
            }
            guard narrow[2] == wide[2] else { throw Fail(description: "General label moved: \(narrow[2]) → \(wide[2])") }
            dialog.tabs.selectTabViewItem(at: 1)
            let advNarrow = frames([dialog.notOlderUnit, dialog.olderUnit], width: 760)
            let advWide = frames([dialog.notOlderUnit, dialog.olderUnit], width: 1060)
            guard advNarrow == advWide else {
                throw Fail(description: "Advanced unit popups moved: \(advNarrow) → \(advWide)")
            }
            dialog.close()
        }
        testRunner("Dialogs: Multi-Rename keeps every control inside the margin at its smallest size") {
            let dir = FileManager.default.temporaryDirectory
            let view = CommanderView(model: CommanderModel(left: PanelModel(directory: dir), right: PanelModel(directory: dir)))
            let suite = "MultiRenameMargin-\(UUID().uuidString)"
            defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
            let tool = MultiRenameWindowController(commander: view, defaults: UserDefaults(suiteName: suite)!)
            let window = tool.window!
            window.setContentSize(window.contentMinSize.width > 0 ? window.contentMinSize
                                  : window.contentRect(forFrameRect: NSRect(origin: .zero, size: window.minSize)).size)
            let content = window.contentView!
            content.layoutSubtreeIfNeeded()
            let m = AppWindows.Layout.margin
            let outside = CommanderTests.allViews(NSControl.self, in: content)
                .filter { !$0.isHidden && $0.enclosingScrollView == nil && !($0 is NSScroller) }
                .map { ($0, content.convert($0.alignmentRect(forFrame: $0.frame), from: $0.superview)) }
                .filter { $0.1.minX < m - 0.5 || $0.1.maxX > content.bounds.width - m + 0.5 }
            guard outside.isEmpty else {
                throw Fail(description: "width \(content.bounds.width): " + outside.map { "\(type(of: $0.0)) \($0.1)" }.joined(separator: "; "))
            }
            // The counter's rows sit evenly, one under the other, in one column of equal width.
            let counter = [tool.startNumber, tool.stepNumber, tool.digitsNumber].map {
                content.convert($0.alignmentRect(forFrame: $0.frame), from: $0.superview)
            }
            let gaps = [counter[0].midY - counter[1].midY, counter[1].midY - counter[2].midY]
            guard abs(gaps[0] - gaps[1]) < 3, gaps[0] < 40,
                  Set(counter.map { Int($0.minX) }).count == 1, Set(counter.map { Int($0.width) }).count == 1 else {
                throw Fail(description: "counter rows: \(counter)")
            }
            // Each arrow pair sits beside its number field, not over it.
            for (field, stepper) in [tool.startNumber, tool.stepNumber, tool.digitsNumber].map({ ($0.field, $0.stepper) }) {
                let f = content.convert(field.alignmentRect(forFrame: field.frame), from: field.superview)
                let s = content.convert(stepper.alignmentRect(forFrame: stepper.frame), from: stepper.superview)
                guard s.width >= 10, s.minX >= f.maxX - 1.5, f.width >= 60 else {
                    throw Fail(description: "stepper \(s) over field \(f)")
                }
            }
            tool.close()
        }
        testRunner("Dialogs: Esc presses Cancel wherever it is, the only button of an acknowledgement, nothing else") {
            func pressed(_ titles: [String], by press: (NSWindow) -> Void) -> NSApplication.ModalResponse? {
                let a = NSAlert()
                a.messageText = "Trust?"
                for t in titles { a.addButton(withTitle: t) }
                var response: NSApplication.ModalResponse?
                let window = Modal.dialogWindow(for: a) { response = $0 }
                press(window)
                return response
            }
            let esc = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                       context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                       isARepeat: false, keyCode: KeyCode.escape)!
            let viaKey: (NSWindow) -> Void = { $0.keyDown(with: esc) }
            let viaField: (NSWindow) -> Void = { $0.cancelOperation(nil) }
            // Cancel first (the safe default, Return): Esc still presses it.
            guard pressed(["Cancel", "Trust"], by: viaKey) == .alertFirstButtonReturn,
                  pressed(["Cancel", "Trust"], by: viaField) == .alertFirstButtonReturn,
                  pressed(["Delete", "Cancel"], by: viaKey) == .alertSecondButtonReturn,
                  pressed(["OK"], by: viaKey) == .alertFirstButtonReturn,
                  pressed(["Keep", "Replace"], by: viaKey) == nil else {
                throw Fail(description: "Esc pressed the wrong button")
            }
        }
        testRunner("Dialogs: delete confirmations open on Cancel; the buttons stay where they are") {
            func buttons(_ alert: NSAlert) -> [NSButton] {
                var found: [NSButton] = []
                func walk(_ v: NSView) {
                    if let b = v as? NSButton, !b.title.isEmpty { found.append(b) }
                    v.subviews.forEach(walk)
                }
                if let root = Modal.dialogWindow(for: alert, onButton: { _ in }).contentView { walk(root) }
                return found.sorted { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX }
            }
            let alerts = [
                AlertPrompts.confirmAlert(title: "Delete", message: "Move 4 files to the Trash?", okTitle: "Move to Trash"),
                AlertPrompts.confirmAlert(title: "Delete permanently", message: "Permanently delete 4 files?", okTitle: "Delete Permanently"),
                OptionsWindowController.deleteSchemeAlert(name: "X"),
                FTPConnectionManagerController.deleteAlert(folder: nil, profileName: "P"),
            ]
            for alert in alerts {
                let row = buttons(alert)
                guard row.map(\.title) == ["Cancel", alert.buttons[0].title],
                      row.first?.keyEquivalent == "\r", row.last?.keyEquivalent == "" else {
                    throw Fail(description: "\(alert.messageText): \(row.map { ($0.title, $0.keyEquivalent) })")
                }
            }
            // Without a Cancel there is nothing safe to open on: the first button keeps Return.
            let keep = NSAlert()
            keep.addButton(withTitle: "Keep")
            keep.addButton(withTitle: "Replace")
            Modal.defaultToCancel(keep)
            guard keep.buttons[0].keyEquivalent == "\r" else { throw Fail(description: "no-Cancel alert changed") }
        }
        testRunner("Dialogs: the same margin under and beside the buttons everywhere") {
            func alert(_ title: String, _ info: String, field: Bool = false, style: NSAlert.Style = .informational) -> NSWindow {
                let a = NSAlert()
                a.alertStyle = style
                a.messageText = title
                a.informativeText = info
                a.addButton(withTitle: "OK")
                a.addButton(withTitle: "Cancel")
                if field {
                    let f = NSTextField(string: "")
                    f.frame = NSRect(x: 0, y: 0, width: 400, height: 24)
                    a.accessoryView = f
                }
                return Modal.dialogWindow(for: a) { _ in }
            }
            let entry = FileEntry(name: "superman.mp4", url: URL(fileURLWithPath: "/Movies/superman.mp4"), kind: .file,
                                  size: 2_785_283_877, modified: Date(), permissions: 0o644)
            let conflict = TransferConflict(source: .local(URL(fileURLWithPath: "/a/x")), target: .local(URL(fileURLWithPath: "/b/x")),
                                            sourceSize: 1, sourceDate: Date(), targetSize: 1, targetDate: nil)
            var sftp = FTPProfile()
            sftp.host = "h"
            sftp.connectionProtocol = .sftp
            let windows: [(String, NSWindow)] = [
                ("prompt", alert("New Folder", "Create in ~/Documents/Projects", field: true)),
                ("alert", alert("Move 4 files to the Trash?", "You can restore them from the Trash later.")),
                ("two-line alert", alert("Delete 4 files permanently?", "They will be removed immediately and can't be recovered.", style: .critical)),
                ("move", TransferDialogController(question: FileCommands.question(verb: "Move", items: [entry], target: "/x/"), sizeFormat: .readable).window!),
                ("conflict", ConflictDialogController(conflict: conflict, sizeFormat: .readable).window!),
                ("permissions", ChmodDialogController(targets: [entry]) { _ in }.window!),
                ("connection", FTPProfileEditorController(profile: sftp, password: nil, folders: [], isNew: true).window!),
                ("ftp connection", FTPProfileEditorController(profile: FTPProfile(), password: nil, folders: [], isNew: true).window!),
            ]
            let m = AppWindows.Layout.margin
            for (name, window) in windows {
                let gaps = buttonGaps(window)
                guard abs(gaps.bottom - m) < 0.5, abs(gaps.right - m) < 0.5 else {
                    throw Fail(description: "\(name): \(gaps), expected \(m)")
                }
            }
        }
    }
}
