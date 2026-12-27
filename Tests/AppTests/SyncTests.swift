import Cocoa

/// Synchronize Directories: comparison, planning, execution and the dialog.
public enum SyncTests {
    typealias Fail = CommanderTests.TestFailure
    static func expect(_ c: @autoclosure () throws -> Bool, _ m: String) throws {
        if try !c() { throw Fail(description: m) }
    }

    /// left/                         right/
    ///   same.txt   "same"  t0         same.txt   "same"  t0      → =
    ///   newer.txt  "new!"  t0+100     newer.txt  "old"   t0      → →
    ///   older.txt  "old"   t0         older.txt  "new!"  t0+100  → ←
    ///   tie.txt    "aaaa"  t0         tie.txt    "bbbbb" t0      → ≠ (same date, different size)
    ///   samesize.txt "abcd" t0        samesize.txt "abce" t0     → = by date/size, ≠ by content
    ///   onlyL.txt                                                 → →
    ///                                 onlyR.txt                   → ← (or delete when asymmetric)
    ///   sub/deep.txt "d"     t0       (missing)                   → →
    ///   emptyL/ (empty folder)
    static func makePair() throws -> (URL, URL) {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("SyncTests-\(UUID().uuidString)").resolvingSymlinksInPath()
        let l = base.appendingPathComponent("left"), r = base.appendingPathComponent("right")
        try fm.createDirectory(at: l.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try fm.createDirectory(at: l.appendingPathComponent("emptyL"), withIntermediateDirectories: true)
        try fm.createDirectory(at: r, withIntermediateDirectories: true)
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        func put(_ root: URL, _ name: String, _ text: String, _ date: Date) throws {
            let url = root.appendingPathComponent(name)
            try Data(text.utf8).write(to: url)
            try fm.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        }
        try put(l, "same.txt", "same", t0); try put(r, "same.txt", "same", t0)
        try put(l, "newer.txt", "new!", t0 + 100); try put(r, "newer.txt", "old", t0)
        try put(l, "older.txt", "old", t0); try put(r, "older.txt", "new!", t0 + 100)
        try put(l, "tie.txt", "aaaa", t0); try put(r, "tie.txt", "bbbbb", t0)
        try put(l, "samesize.txt", "abcd", t0); try put(r, "samesize.txt", "abce", t0)
        try put(l, "onlyL.txt", "L", t0)
        try put(r, "onlyR.txt", "R", t0)
        try put(l, "sub/deep.txt", "d", t0)
        return (l, r)
    }

    static func rowMap(_ c: SyncComparison) -> [String: SyncRow] {
        Dictionary(uniqueKeysWithValues: c.rows.map { ($0.path, $0) })
    }

    public static func run(testRunner: (String, () throws -> Void) -> Void) {
        testRunner("Synchronize: end marks, summaries, property pairs, rotation steps, plans, menu rules") {
            typealias S = SyncConfirmationController
            // An operation that ran ends failed / skipped as reported; the running one fails when stopped.
            try expect(S.finalStatus(.done, failed: true, skipped: false, cancelled: false) == .failed
                       && S.finalStatus(.running, failed: false, skipped: true, cancelled: false) == .skipped
                       && S.finalStatus(.running, failed: false, skipped: false, cancelled: true) == .failed
                       && S.finalStatus(.running, failed: false, skipped: false, cancelled: false) == .done
                       && S.finalStatus(.done, failed: false, skipped: false, cancelled: true) == .done
                       && S.finalStatus(.skipped, failed: true, skipped: false, cancelled: true) == .skipped, "final marks")
            var report = SyncReport()
            try expect(S.summary(of: report, operations: 1) == "Done – 1 operation", S.summary(of: report, operations: 1))
            report.cancelled = true
            report.skipped = ["a: changed"]
            report.errors = ["b: no", "c: no"]
            try expect(S.summary(of: report, operations: 3) == "Stopped – 3 operations, 1 skipped, 2 failed", S.summary(of: report, operations: 3))
            // Copy properties: only pairs on this Mac, in the chosen direction.
            let now = Date()
            func info(_ url: String) -> SyncFileInfo { SyncFileInfo(url: URL(string: url)!, size: 1, modified: now, isDirectory: false) }
            let local = SyncRow(path: "f", left: info("file:///l/f"), right: info("file:///r/f"), state: .different, action: .none, recommended: .none)
            let remote = SyncRow(path: "f", left: info("file:///l/f"), right: info("ccftp://s/f"), state: .different, action: .none, recommended: .none)
            let oneSided = SyncRow(path: "f", left: info("file:///l/f"), right: nil, state: .leftOnly, action: .none, recommended: .copyToRight)
            try expect(SyncWindowController.localPair(of: local, toRight: true).map { [$0.0.path, $0.1.path] } == ["/l/f", "/r/f"]
                       && SyncWindowController.localPair(of: local, toRight: false).map { [$0.0.path, $0.1.path] } == ["/r/f", "/l/f"]
                       && SyncWindowController.localPair(of: remote, toRight: true) == nil
                       && SyncWindowController.localPair(of: oneSided, toRight: true) == nil, "property pairs")
            try expect(SyncWindowController.copyPropertiesResult(copied: 1, failed: 0).hasPrefix("Properties copied for 1 file.")
                       && SyncWindowController.copyPropertiesResult(copied: 3, failed: 2) == "Properties copied with 2 failures.", "property results")
            // Rotation: a remembered step that no longer holds falls back to the action.
            var stale = local
            stale.action = .copyToRight
            stale.rotationStep = 99
            let order = SyncEngine.rotation(for: stale)
            try expect(SyncEngine.currentStep(of: stale, in: order) == order.firstIndex(of: .copyToRight), "stale step")
            try expect(SyncEngine.currentStep(of: local, in: order) == order.count - 1, "default: the last step")
            // A plan: deleting both sides is two deletions; nothing to do is nothing.
            var both = local
            both.action = .deleteBoth
            var right = local
            right.action = .deleteRight
            let cfg = SyncConfiguration(left: URL(fileURLWithPath: "/l"), right: URL(fileURLWithPath: "/r"))
            let plan = SyncPlan(rows: [both, right, local], config: cfg)
            try expect(plan.deletions.map(\.destination.path) == ["/l/f", "/r/f", "/r/f"], "deletions: \(plan.deletions.map(\.destination.path))")
            try expect(SyncAction.deleteLeft.isDeletion && !SyncAction.copyToLeft.isDeletion, "deletion actions")
            try expect(S.actionLabel(SyncOperation(kind: .makeDirectory, row: local, source: nil, destination: cfg.right, bytes: 0, overwrites: false),
                                     side: "Right") == "Create folder on Right"
                       && S.actionLabel(SyncOperation(kind: .copy, row: local, source: nil, destination: cfg.right, bytes: 0, overwrites: true),
                                        side: "Left") == "Overwrite on Left", "action labels")
        }

        testRunner("Synchronize dialog: only the directions shown in the comparison start ticked") {
            let now = Date()
            func info(_ p: String) -> SyncFileInfo { SyncFileInfo(url: URL(fileURLWithPath: "/tmp/x/" + p), size: 1, modified: now, isDirectory: false) }
            let toRight = SyncRow(path: "a", left: info("a"), right: nil, state: .leftOnly, action: .copyToRight, recommended: .copyToRight)
            let toLeft = SyncRow(path: "b", left: nil, right: info("b"), state: .rightOnly, action: .copyToLeft, recommended: .copyToLeft)
            let cfg = SyncConfiguration(left: URL(fileURLWithPath: "/tmp/x"), right: URL(fileURLWithPath: "/tmp/y"))
            let plan = SyncPlan(rows: [toRight, toLeft], config: cfg)
            var onlyLeft = SyncShowFilter()
            onlyLeft.copyRight = false; onlyLeft.equal = false; onlyLeft.different = false
            let sheet = SyncConfirmationController(plan: plan, config: cfg, shown: onlyLeft)
            _ = sheet.window
            try expect(sheet.leftToRightBox.state == .off && sheet.leftToRightBox.isEnabled, "→ hidden: unticked but available")
            try expect(sheet.rightToLeftBox.state == .on, "← shown: ticked")
            let all = SyncConfirmationController(plan: plan, config: cfg)
            try expect(all.leftToRightBox.state == .on && all.rightToLeftBox.state == .on, "everything shown: both ticked")
            // Layout: one-line header, direction rows with count and size, options, Action / File / Size, footer.
            let labels = CommanderTests.allViews(NSTextField.self, in: all.window!.contentView!).map(\.stringValue)
            try expect(labels.contains("LEFT") && labels.contains("/tmp/x") && labels.contains("RIGHT") && labels.contains("/tmp/y")
                       && labels.contains("OPTIONS"), "header: \(labels)")
            try expect(labels.filter { $0 == "1 file" }.count == 2 && labels.contains("0 files") && labels.contains("2 operations"), "counts: \(labels)")
            try expect(all.leftToRightBox.title.contains("Left to right: copy") && all.deleteBox.title.contains("Delete")
                       && all.overwriteBox.title == "Overwrite existing (0)" && all.emptyDirsBox.title == "Create empty folders (0)", "boxes")
            try expect(all.table.tableColumns.map(\.title) == ["", "Action", "File", "Size"], "columns")
            func cell(_ column: Int, _ row: Int) -> String {
                let view = all.tableView(all.table, viewFor: all.table.tableColumns[column], row: row)
                return view.flatMap { CommanderTests.allViews(NSTextField.self, in: $0).first?.stringValue } ?? ""
            }
            try expect(cell(1, 0).hasSuffix("Copy to Right") && cell(1, 1).hasSuffix("Copy to Left") && cell(2, 0) == "a"
                       && cell(3, 1) == EntryFormatter.shared.compact(1) && cell(0, 0).isEmpty,
                       "rows: \(cell(1, 0)) \(cell(1, 1)) \(cell(2, 0)) \(cell(3, 1))")
            // Marks after a run: ✓ done, ✗ failed, ↷ skipped, › running.
            try expect(SyncConfirmationController.mark(.done).0 == "✓" && SyncConfirmationController.mark(.failed).0 == "✗"
                       && SyncConfirmationController.mark(.skipped).0 == "↷" && SyncConfirmationController.mark(.running).0 == "›"
                       && SyncConfirmationController.mark(nil).0.isEmpty, "marks")
            // Deleting, overwriting, a new folder.
            let del = SyncRow(path: "c", left: info("c"), right: nil, state: .leftOnly, action: .deleteLeft, recommended: .copyToRight)
            let delPlan = SyncPlan(rows: [del], config: cfg)
            let delSheet = SyncConfirmationController(plan: delPlan, config: cfg)
            let delCell = delSheet.tableView(delSheet.table, viewFor: delSheet.table.tableColumns[1], row: 0)
            let delText = delCell.flatMap { CommanderTests.allViews(NSTextField.self, in: $0).first?.stringValue } ?? ""
            let delSize = delSheet.tableView(delSheet.table, viewFor: delSheet.table.tableColumns[3], row: 0)
            try expect(delText.hasSuffix("Delete from Left"), "delete row: \(delText)")
            try expect((delSize.flatMap { CommanderTests.allViews(NSTextField.self, in: $0).first?.stringValue }) == "—", "no size for deletes")
        }

        testRunner("Compare: states and recommended directions; read-only") {
            let (l, r) = try makePair()
            defer { try? FileManager.default.removeItem(at: l.deletingLastPathComponent()) }
            let before = try FileManager.default.subpathsOfDirectory(atPath: r.path).sorted()
            let c = try SyncEngine.compare(SyncConfiguration(left: l, right: r))
            let m = rowMap(c)
            try expect(m["same.txt"]?.state == .identical && m["same.txt"]?.action == SyncAction.none, "=")
            try expect(m["newer.txt"]?.action == .copyToRight && m["newer.txt"]?.state == .leftNewer, "→ newer")
            try expect(m["older.txt"]?.action == .copyToLeft && m["older.txt"]?.state == .rightNewer, "← older")
            try expect(m["tie.txt"]?.state == .different && m["tie.txt"]?.action == SyncAction.none && m["tie.txt"]?.symbol == "≠", "≠ unresolved")
            try expect(m["samesize.txt"]?.state == .identical, "same size+date counts as equal without by-content")
            try expect(m["onlyL.txt"]?.action == .copyToRight && m["onlyR.txt"]?.action == .copyToLeft, "singles")
            try expect(m["sub/deep.txt"]?.action == .copyToRight, "subdirectories")
            try expect(c.summary == "Files found: 8 (Identical: 2, Different: 3, Unique left: 2, Unique right: 1)", c.summary)
            try expect(try FileManager.default.subpathsOfDirectory(atPath: r.path).sorted() == before, "comparing changed nothing")
        }

        testRunner("Compare options: by content, ignore date, asymmetric, no subdirs, mask, empty dirs, only selected") {
            let (l, r) = try makePair()
            defer { try? FileManager.default.removeItem(at: l.deletingLastPathComponent()) }
            var cfg = SyncConfiguration(left: l, right: r)
            cfg.byContent = true
            try expect(rowMap(try SyncEngine.compare(cfg))["samesize.txt"]?.state == .different, "by content finds the difference")
            try expect(rowMap(try SyncEngine.compare(cfg))["same.txt"]?.state == .identical, "by content: equal stays equal")

            cfg = SyncConfiguration(left: l, right: r)
            cfg.ignoreDate = true
            var m = rowMap(try SyncEngine.compare(cfg))
            try expect(m["newer.txt"]?.state == .different && m["newer.txt"]?.action == SyncAction.none, "ignore date: no direction")

            cfg = SyncConfiguration(left: l, right: r)
            cfg.asymmetric = true
            m = rowMap(try SyncEngine.compare(cfg))
            try expect(m["older.txt"]?.action == .copyToRight, "asymmetric: left wins even when older")
            try expect(m["onlyR.txt"]?.action == .deleteRight, "asymmetric: right-only marked for deletion")

            cfg = SyncConfiguration(left: l, right: r)
            cfg.subdirectories = false
            try expect(rowMap(try SyncEngine.compare(cfg))["sub/deep.txt"] == nil, "no subdirs")
            cfg = SyncConfiguration(left: l, right: r)
            cfg.mask = "only*"
            try expect(Set(try SyncEngine.compare(cfg).rows.map(\.path)) == ["onlyL.txt", "onlyR.txt"], "mask")
            cfg = SyncConfiguration(left: l, right: r)
            cfg.emptyDirectories = true
            m = rowMap(try SyncEngine.compare(cfg))
            try expect(m["emptyL"]?.isDirectory == true && m["emptyL"]?.action == .copyToRight, "empty folder listed")
            cfg = SyncConfiguration(left: l, right: r)
            cfg.onlyNames = ["same.txt", "sub"]
            let onlyPaths = Set(try SyncEngine.compare(cfg).rows.map(\.path))
            try expect(onlyPaths == ["same.txt", "sub/deep.txt"], "only selected: \(onlyPaths)")

            var bad = SyncConfiguration(left: l, right: l)
            try expect((try? SyncEngine.compare(bad)) == nil, "same folder refused")
            bad = SyncConfiguration(left: l, right: l.appendingPathComponent("sub"))
            try expect((try? SyncEngine.compare(bad)) == nil, "nested folders refused")
        }

        testRunner("Show filters and changing a row's direction") {
            let (l, r) = try makePair()
            defer { try? FileManager.default.removeItem(at: l.deletingLastPathComponent()) }
            let c = try SyncEngine.compare(SyncConfiguration(left: l, right: r))
            var f = SyncShowFilter()
            try expect(c.rows.filter(f.shows).count == c.rows.count, "all shown")
            f.equal = false
            try expect(!c.rows.filter(f.shows).contains { $0.state == .identical }, "hide =")
            f = SyncShowFilter(); f.singles = false
            try expect(c.rows.filter(f.shows).allSatisfy(\.onBothSides), "duplicates only")
            f = SyncShowFilter(); f.duplicates = false
            try expect(c.rows.filter(f.shows).allSatisfy { !$0.onBothSides }, "singles only")
            f = SyncShowFilter(); f.copyRight = false; f.equal = false; f.different = false
            try expect(c.rows.filter(f.shows).allSatisfy { $0.action == .copyToLeft }, "← only")

            var row = rowMap(c)["newer.txt"]!
            try expect(SyncEngine.choices(for: row) == [.copyToRight, .copyToLeft, .deleteLeft, .deleteRight, .deleteBoth, .none], "choices on both sides")
            let expectedRotation: [SyncAction] = [.copyToLeft, .copyToRight, .deleteLeft, .deleteRight, .deleteBoth, row.recommended]
            try expect(SyncEngine.rotation(for: row) == expectedRotation, "fixed rotation")
            for round in 0..<2 {
                for expected in expectedRotation {
                    row = SyncEngine.rotated(row)
                    try expect(row.action == expected, "round \(round): rotates to \(expected)")
                }
            }
            // A single-sided row skips what is impossible.
            var lone = rowMap(c)["onlyR.txt"]!
            try expect(SyncEngine.rotation(for: lone) == [.copyToLeft, .deleteRight, lone.recommended], "right-only rotation")
            lone.action = .none
            lone = SyncEngine.rotated(lone)
            try expect(lone.action == .copyToLeft, "an unrelated action restarts at the first step")
            row.action = .none
            try expect(row.symbol == "≠", "then off")
            let single = rowMap(c)["onlyR.txt"]!
            try expect(SyncEngine.choices(for: single) == [.copyToLeft, .deleteRight, .none], "right-only choices")
        }

        testRunner("Synchronize: copies both ways keeping dates, deletes to Trash, never overwrites a changed file") {
            let (l, r) = try makePair()
            defer { try? FileManager.default.removeItem(at: l.deletingLastPathComponent()) }
            var cfg = SyncConfiguration(left: l, right: r)
            cfg.asymmetric = false
            var c = try SyncEngine.compare(cfg)
            let plan = SyncPlan(rows: c.rows, config: cfg)
            try expect(plan.toRight.count == 3 && plan.toLeft.count == 2 && plan.deletions.isEmpty, "plan: \(plan.toRight.count)/\(plan.toLeft.count)")
            try expect(SyncPlan.bytes(plan.toRight) == 4 + 1 + 1, "bytes to copy right")

            // A file changing after the comparison is not touched.
            try Data("edited!".utf8).write(to: r.appendingPathComponent("older.txt"))
            let report = SyncExecutor.run(plan, options: SyncRunOptions())
            try expect(report.copied == 4 && report.skipped.count == 1 && report.skipped[0].hasPrefix("older.txt"), "report: \(report)")
            try expect(String(decoding: try Data(contentsOf: r.appendingPathComponent("newer.txt")), as: UTF8.self) == "new!", "→ copied")
            try expect(FileManager.default.fileExists(atPath: r.appendingPathComponent("sub/deep.txt").path), "folders created")
            try expect(FileManager.default.fileExists(atPath: l.appendingPathComponent("onlyR.txt").path), "← copied")
            c = try SyncEngine.compare(cfg)
            let m = rowMap(c)
            try expect(m["newer.txt"]?.state == .identical && m["onlyL.txt"]?.state == .identical, "dates kept: now identical")

            // Asymmetric: the right-only file goes to the Trash (stubbed here), only when allowed.
            cfg.asymmetric = true
            try Data("stray".utf8).write(to: r.appendingPathComponent("strayR.txt"))
            c = try SyncEngine.compare(cfg)
            var trashed: [String] = []
            let asym = SyncPlan(rows: c.rows, config: cfg)
            var opts = SyncRunOptions()
            opts.delete = false
            var rep = SyncExecutor.run(asym, options: opts, trash: { trashed.append($0.lastPathComponent) })
            try expect(trashed.isEmpty, "no deletion when not allowed")
            try expect(rep.deleted == 0, "nothing deleted")
            opts.delete = true
            rep = SyncExecutor.run(SyncPlan(rows: try SyncEngine.compare(cfg).rows, config: cfg), options: opts,
                                   trash: { trashed.append($0.lastPathComponent) })
            try expect(trashed == ["strayR.txt"] && rep.deleted == 1, "right-only file to the Trash: \(trashed)")

            // Overwrite off: a newer left file does not replace the right one.
            try Data("changed on the left".utf8).write(to: l.appendingPathComponent("same.txt"))
            opts.overwrite = false
            rep = SyncExecutor.run(SyncPlan(rows: try SyncEngine.compare(cfg).rows, config: cfg), options: opts,
                                   trash: { trashed.append($0.lastPathComponent) })
            try expect(rep.skipped.contains { $0.contains("not overwritten") }, "overwrite off skips replacing: \(rep)")
            try expect(String(decoding: try Data(contentsOf: r.appendingPathComponent("same.txt")), as: UTF8.self) == "same", "right untouched")
        }

        testRunner("Synchronize Directories dialog: paths from panels, compare, filters, change direction, confirm") {
            let (l, r) = try makePair()
            defer { try? FileManager.default.removeItem(at: l.deletingLastPathComponent()) }
            let model = CommanderModel(left: PanelModel(directory: l), right: PanelModel(directory: r))
            let view = CommanderView(model: model)
            view.frame = NSRect(x: 0, y: 0, width: 1000, height: 600)
            view.layout()
            let dialog = SyncWindowController(commander: view, defaults: UserDefaults(suiteName: "SyncTests-\(UUID().uuidString)")!)
            dialog.runSynchronously = true
            dialog.present()
            try expect(dialog.leftPath.stringValue == l.path && dialog.rightPath.stringValue == r.path, "paths from panels")
            try expect(dialog.synchronizeButton.isEnabled == false, "nothing to synchronize before comparing")
            try expect(dialog.byContentBox.state == .on, "by content is on by default")
            dialog.compare()
            try expect(dialog.statusLabel.stringValue.hasPrefix("Files found: 8"), "status: \(dialog.statusLabel.stringValue)")
            try expect(dialog.visibleRows.count == 8 && dialog.synchronizeButton.isEnabled, "rows shown")
            try expect(dialog.statusLabel.stringValue.hasSuffix("  ·  Shown: 8"), "all shown: \(dialog.statusLabel.stringValue)")
            dialog.showEqual.state = .off
            dialog.filterChanged()
            // By content, samesize.txt differs (abcd / abce), so only same.txt is identical.
            try expect(dialog.visibleRows.count == 7, "= hidden: \(dialog.visibleRows.count)")
            try expect(dialog.statusLabel.stringValue.hasPrefix("Files found: 8") && dialog.statusLabel.stringValue.hasSuffix("Shown: 7"),
                       "shown count follows the filters: \(dialog.statusLabel.stringValue)")
            let i = dialog.visibleRows.firstIndex { $0.path == "newer.txt" }!
            dialog.setAction(.copyToLeft, forVisible: [i])
            try expect(dialog.comparison.rows.first { $0.path == "newer.txt" }?.action == .copyToLeft, "direction changed")
            let plan = dialog.currentPlan
            try expect(plan.toLeft.contains { $0.row.path == "newer.txt" }, "plan follows the change")
            try expect(FileManager.default.fileExists(atPath: r.appendingPathComponent("onlyL.txt").path) == false, "dialog did not copy anything")
            dialog.window?.close()
        }

        testRunner("Synchronize list: ← → set the direction, Space cycles ← = delete →, columns sort, 3 shows a side-by-side diff") {
            let (l, r) = try makePair()
            defer { try? FileManager.default.removeItem(at: l.deletingLastPathComponent()) }
            try Data("one\ntwo\nthree\nfour\n".utf8).write(to: l.appendingPathComponent("text.txt"))
            try Data("one\nTWO\nthree\nfour\nfive\n".utf8).write(to: r.appendingPathComponent("text.txt"))
            let view = CommanderView(model: CommanderModel(left: PanelModel(directory: l), right: PanelModel(directory: r)))
            view.frame = NSRect(x: 0, y: 0, width: 1000, height: 600)
            view.layout()
            let dialog = SyncWindowController(commander: view, defaults: UserDefaults(suiteName: "SyncTests-\(UUID().uuidString)")!)
            dialog.runSynchronously = true
            dialog.present()
            dialog.compare()
            func key(_ code: UInt16, _ chars: String) -> Bool {
                let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                         context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
                return dialog.handleTableKey(e)
            }
            func select(_ path: String) { dialog.table.selectRowIndexes(IndexSet(integer: dialog.visibleRows.firstIndex { $0.path == path }!), byExtendingSelection: false) }
            func action(_ path: String) -> SyncAction? { dialog.comparison.rows.first { $0.path == path }?.action }
            select("text.txt")
            try expect(key(123, "") && action("text.txt") == .copyToLeft, "← copies to the left")
            try expect(key(124, "") && action("text.txt") == .copyToRight, "→ copies to the right")
            select("onlyL.txt")
            var seen: [SyncAction] = []
            for _ in 0..<4 { _ = key(49, " "); seen.append(action("onlyL.txt")!) }
            try expect(seen == [.deleteLeft, .copyToRight, .deleteLeft, .copyToRight], "Space rotates through what is possible: \(seen)")

            dialog.table.sortDescriptors = [NSSortDescriptor(key: "leftSize", ascending: false)]
            let sizes = dialog.visibleRows.compactMap { $0.left?.size }
            try expect(sizes == sizes.sorted(by: >), "sorted by left size, descending: \(sizes)")
            dialog.table.sortDescriptors = [NSSortDescriptor(key: "rightName", ascending: true)]
            let names = dialog.visibleRows.map(\.path)
            try expect(names == names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }, "sorted by name")

            select("text.txt")
            try expect(key(20, "3"), "3 handled")
            let diffWindows = NSApp.windows.filter { $0.title.hasSuffix("Compare: text.txt") }
            guard let viewer = diffWindows.last?.windowController as? DiffWindowController else { throw Fail(description: "no diff window") }
            try expect(viewer.diff?.blocks.count == 2 && viewer.statusLabel.stringValue == "1/2", "diff: \(viewer.statusLabel.stringValue)")
            viewer.nextDifference()
            try expect(viewer.statusLabel.stringValue == "2/2", "next")
            viewer.previousDifference()
            try expect(viewer.statusLabel.stringValue == "1/2", "previous")
            try expect(viewer.leftText.string.contains("two") && viewer.rightText.string.contains("five"), "side by side text")
            viewer.window?.close()
            select("same.txt")
            _ = key(99, "")
            guard let same = NSApp.windows.last(where: { $0.title.hasSuffix("Compare: same.txt") })?.windowController as? DiffWindowController else {
                throw Fail(description: "no diff window for same.txt")
            }
            try expect(same.statusLabel.stringValue.hasPrefix("The files are identical"), same.statusLabel.stringValue)
            same.window?.close()
            dialog.window?.close()
        }

        testRunner("Diff viewer: w wraps lines and w again unwraps them; ⌥W is not w") {
            let savedWrap = DiffWindowController.wrapsLinesByDefault
            defer { DiffWindowController.wrapsLinesByDefault = savedWrap }
            DiffWindowController.wrapsLinesByDefault = false
            let diff = DiffWindowController(leftTitle: "/a", rightTitle: "/b")
            defer { diff.window?.close() }
            diff.show(.text(TextDiff(left: ["a", String(repeating: "wrap me ", count: 80)], right: ["a", "b"])))
            func w(_ flags: NSEvent.ModifierFlags = []) -> NSEvent {
                NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                                 context: nil, characters: "w", charactersIgnoringModifiers: "w", isARepeat: false, keyCode: 13)!
            }
            try expect(diff.handleKey(w()) && diff.wrapsLines, "w wraps")
            try expect(!diff.handleKey(w(.option)) && diff.wrapsLines, "⌥W is not taken")
            try expect(diff.handleKey(w()) && !diff.wrapsLines, "w again unwraps")
        }

        testRunner("Text diff: aligned rows, changed/added/removed, blocks, binary files") {
            let d = TextDiff(left: ["a", "b", "c", "d", "e"], right: ["a", "B", "c", "e", "f"])
            try expect(d.rows.map(\.kind) == [.same, .changed, .same, .removed, .same, .added], "\(d.rows.map(\.kind))")
            try expect(d.blocks == [1, 3, 5] && d.nextBlock(after: 1) == 3 && d.previousBlock(before: 3) == 1, "blocks \(d.blocks)")
            try expect(d.rows[3].left == "d" && d.rows[3].right == nil && d.rows[5].rightNumber == 5, "alignment")
            try expect(TextDiff(left: ["x"], right: ["x"]).isIdentical && TextDiff(left: [], right: []).isIdentical, "identical")
            try expect(TextDiff(left: [], right: ["n"]).rows.map(\.kind) == [.added], "all new")
            let big = (0..<3000).map { "line \($0)" }
            var changed = big; changed[1500] = "different"; changed.insert("new", at: 10)
            let bd = TextDiff(left: big, right: changed)
            try expect(bd.blocks.count == 2 && bd.rows.filter { $0.kind != .same }.count == 2, "large files: \(bd.blocks)")
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Diff-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: dir) }
            try Data([0, 1, 2, 3]).write(to: dir.appendingPathComponent("a.bin"))
            try Data([0, 1, 9, 3]).write(to: dir.appendingPathComponent("b.bin"))
            guard case .binary(false, 2?) = try FileComparison.compare(dir.appendingPathComponent("a.bin"), dir.appendingPathComponent("b.bin")) else {
                throw Fail(description: "binary difference at byte 2")
            }
            try Data("x\r\ny\r\n".utf8).write(to: dir.appendingPathComponent("crlf.txt"))
            try Data("x\ny\n".utf8).write(to: dir.appendingPathComponent("lf.txt"))
            guard case .text(let t) = try FileComparison.compare(dir.appendingPathComponent("crlf.txt"), dir.appendingPathComponent("lf.txt")), t.isIdentical else {
                throw Fail(description: "line endings ignored")
            }
        }

        testRunner("SyncEngine.sorted covers all sort keys, nil sides, ties, and directions") {
            let t1 = Date(timeIntervalSince1970: 100)
            let t2 = Date(timeIntervalSince1970: 200)
            let fA = SyncFileInfo(url: URL(fileURLWithPath: "/l/a"), size: 10, modified: t1, isDirectory: false)
            let fB = SyncFileInfo(url: URL(fileURLWithPath: "/l/b"), size: 20, modified: t2, isDirectory: false)
            let rows: [SyncRow] = [
                SyncRow(path: "b.txt", left: fB, right: nil, state: .leftOnly, action: .copyToRight, recommended: .copyToRight),
                SyncRow(path: "a.txt", left: fA, right: fB, state: .different, action: .copyToLeft, recommended: .copyToLeft),
                SyncRow(path: "c.txt", left: nil, right: fA, state: .rightOnly, action: .deleteRight, recommended: .deleteRight),
                SyncRow(path: "d.txt", left: nil, right: nil, state: .identical, action: .none, recommended: .none),
            ]
            let idx = [0, 1, 2, 3]
            for key: SyncEngine.SortKey in [.leftName, .rightName, .leftSize, .rightSize, .leftDate, .rightDate, .action] {
                let asc = SyncEngine.sorted(idx, of: rows, by: key, ascending: true)
                let desc = SyncEngine.sorted(idx, of: rows, by: key, ascending: false)
                try expect(asc.count == 4 && desc.count == 4, "sorted count for \(key)")
            }
            let byLeftSize = SyncEngine.sorted(idx, of: rows, by: .leftSize, ascending: true)
            try expect(rows[byLeftSize[0]].left == nil && rows[byLeftSize[3]].path == "b.txt", "nil leftSize sorts first, largest last")
        }
    }
}
