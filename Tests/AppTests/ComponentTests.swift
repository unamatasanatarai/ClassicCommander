import AppKit

/// The form-controls library (`Sources/App/Presentation/Components`): every module does what it
/// promises, and no window builds those controls by hand (the guard at the end).
public enum ComponentTests {
    struct Fail: Error, CustomStringConvertible { let description: String }

    static func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        if try !condition() { throw Fail(description: message) }
    }

    /// Records the actions the modules send.
    final class Receiver: NSObject {
        var senders: [Any?] = []
        @objc func fired(_ sender: Any?) { senders.append(sender) }
    }

    /// `view` laid out alone in an offscreen window, `x` points in (a half point: where a form's
    /// columns often put a control, and where a box drawn at a view's edge got cut off).
    static func laidOut(_ view: NSView, x: CGFloat = 10) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let host = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: x),
            view.topAnchor.constraint(equalTo: host.topAnchor, constant: 10),
        ])
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        return window
    }

    /// `view` drawn as on screen (in its window), and its points-to-pixels scale.
    static func pixels(_ view: NSView) throws -> (NSBitmapImageRep, CGFloat) {
        view.window?.contentView?.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw Fail(description: "no bitmap") }
        view.cacheDisplay(in: view.bounds, to: rep)
        return (rep, CGFloat(rep.pixelsWide) / view.bounds.width)
    }

    /// The colour at a point of `view` (bottom-left origin, as the view's own coordinates when not flipped).
    static func colour(_ rep: NSBitmapImageRep, _ scale: CGFloat, x: CGFloat, y: CGFloat, height: CGFloat) -> NSColor {
        let px = Int(x * scale), py = Int((height - y) * scale)
        return rep.colorAt(x: min(max(px, 0), rep.pixelsWide - 1), y: min(max(py, 0), rep.pixelsHigh - 1))?
            .usingColorSpace(.deviceRGB) ?? .clear
    }

    /// Every view of `type` under `root`.
    static func allViews<T: NSView>(_ type: T.Type, in root: NSView) -> [T] {
        ((root as? T).map { [$0] } ?? []) + root.subviews.flatMap { allViews(type, in: $0) }
    }

    /// A drawn border line: opaque and darker than the white box it surrounds.
    static func isLine(_ c: NSColor) -> Bool { c.alphaComponent > 0.5 && c.brightnessComponent < 0.9 }

    public static func run(testRunner: (String, () throws -> Void) -> Void) {
        runComposites(testRunner)
        runSingles(testRunner)
        runLists(testRunner)
        runButtonRow(testRunner)
        runAlertDetails(testRunner)
        runColumnsInView(testRunner)
        runSquareDrawing(testRunner)
        runGuard(testRunner)
    }

    // MARK: - Composites

    static func runComposites(_ testRunner: (String, () throws -> Void) -> Void) {
        testRunner("Library: a number field's arrows and its text stay one number") {
            let receiver = Receiver()
            let number = NumberField(range: 0...10, value: 3, target: receiver, action: #selector(Receiver.fired(_:)))
            try expect(number.stringValue == "3" && number.stepper.integerValue == 3, "starts at 3: \(number.stringValue)")
            number.stepper.integerValue = 4
            number.stepped()
            try expect(number.integerValue == 4 && receiver.senders.count == 1 && receiver.senders[0] as? NumberField === number,
                       "an arrow sets the field and sends the action: \(number.stringValue)")
            number.field.stringValue = "7"
            number.typed()
            try expect(number.stepper.integerValue == 7, "typing moves the arrows: \(number.stepper.integerValue)")
            number.field.stringValue = "8"
            number.edited()
            try expect(number.stepper.integerValue == 8 && receiver.senders.count == 2, "Return moves the arrows and sends")
            number.stringValue = "2"
            try expect(number.stepper.integerValue == 2, "text set in code moves the arrows")
            number.isEnabled = false
            try expect(!number.field.isEnabled && !number.stepper.isEnabled && !number.isEnabled, "disabled together")
            try expect(number.keyViews.count == 2 && number.keyViews[0] === number.field && number.keyViews[1] === number.stepper, "Tab: field, arrows")
            try expect(number.stepper.minValue == 0 && number.stepper.maxValue == 10 && !number.stepper.valueWraps, "arrows in range")
            try expect((number.field.formatter as? NumberFormatter)?.maximum == 10, "typing limited to the range")
        }

        testRunner("Library: a number field with free typing shows whole and decimal numbers plainly") {
            let free = NumberField(range: 0...100, limitsTyping: false)
            try expect(free.field.formatter == nil, "no formatter")
            free.doubleValue = 12
            try expect(free.stringValue == "12", "whole: \(free.stringValue)")
            free.doubleValue = 1.5
            try expect(free.stringValue == "1.5", "decimal: \(free.stringValue)")
            let decimal = NumberField(range: 0...10, step: 0.5, decimals: 1)
            try expect((decimal.field.formatter as? NumberFormatter)?.allowsFloats == true && decimal.stepper.increment == 0.5, "decimals")
            let noAction = NumberField(range: 0...1)
            noAction.stepped()   // nothing to send to: nothing happens
        }

        testRunner("Library: a number field's arrows sit against its field, its text on the row's baseline") {
            let number = NumberField(range: 0...99, value: 5)
            let window = laidOut(number)
            defer { window.close() }
            func box(_ v: NSView) -> NSRect { v.alignmentRect(forFrame: v.frame) }   // what layout places
            let field = box(number.field), arrows = box(number.stepper)
            try expect(abs(arrows.minX - (field.maxX - 1)) < 0.5, "arrows one pixel into the field's border: \(field) \(arrows)")
            try expect(field.width == UI.Width.number, "default width: \(field.width)")
            try expect(number.firstBaselineOffsetFromTop == number.field.firstBaselineOffsetFromTop
                       && number.lastBaselineOffsetFromBottom == number.field.lastBaselineOffsetFromBottom, "baselines are the field's")
            let wide = NumberField(range: 0...99, width: 120, stretches: true)
            let wideWindow = laidOut(wide)
            defer { wideWindow.close() }
            try expect(wide.field.frame.width >= 120, "at least the given width: \(wide.field.frame.width)")
        }

        testRunner("Library: a number field's arrows are drawn whole: no border line cut off") {
            NSApp.appearance = NSAppearance(named: .aqua)
            defer { NSApp.appearance = nil }
            let number = NumberField(range: 0...9, value: 6)
            let window = laidOut(number, x: 10.5)
            defer { window.close() }
            let (rep, scale) = try pixels(number)
            let arrows = number.convert(number.stepper.alignmentRect(forFrame: number.stepper.frame), from: number)
            let h = number.bounds.height
            // Each edge of the arrows' box has its line, within 2 points of where layout put the edge:
            // top and bottom across the middle of the arrows, the right one a little above the middle.
            func lineNear(_ name: String, _ points: [NSPoint]) throws {
                let found = points.contains { isLine(colour(rep, scale, x: $0.x, y: $0.y, height: h)) }
                try expect(found, "\(name) line of the arrows' box missing near \(points.first.map { "\($0)" } ?? "")")
            }
            let steps = stride(from: -2.0, through: 2.0, by: 0.5).map { CGFloat($0) }
            try lineNear("top", steps.map { NSPoint(x: arrows.midX, y: arrows.maxY + $0) })
            try lineNear("bottom", steps.map { NSPoint(x: arrows.midX, y: arrows.minY + $0) })
            try lineNear("right", steps.map { NSPoint(x: arrows.maxX + $0, y: arrows.midY + 3) })
            let field = number.field.alignmentRect(forFrame: number.field.frame)
            // The arrows' top and bottom lines on the field's: level with them, not a point above.
            for (name, inside, outside) in [("top", field.maxY - 0.5, field.maxY + 0.5), ("bottom", field.minY + 0.5, field.minY - 0.5)] {
                try expect(isLine(colour(rep, scale, x: arrows.midX, y: inside, height: h))
                           && !isLine(colour(rep, scale, x: arrows.midX, y: outside, height: h)),
                           "the arrows' \(name) line is not level with the field's")
            }
            let seen = number.alignmentRect(forFrame: number.frame).size
            try expect(abs(seen.width - (arrows.maxX - field.minX)) < 0.5 && abs(seen.height - field.height) < 0.5,
                       "layout sees the field and arrows only, not the room around them: \(seen), field \(field), arrows \(arrows)")
        }

        testRunner("Library: a picker field's >> is drawn whole: its right border line not cut off") {
            // In the window where it was cut off: the Command Browser, the picker stretched to the form's edge.
            NSApp.appearance = NSAppearance(named: .aqua)
            defer { NSApp.appearance = nil }
            let browser = CommandBrowserWindowController(commands: [], onCommandsChange: { _ in }, onExecuteCommand: { _ in })
            let window = browser.window!
            defer { window.close() }
            AppWindows.styleButtons(in: window)
            let host = window.contentView!
            guard let picker = allViews(PickerField.self, in: host).first else { throw Fail(description: "no picker field") }
            let (rep, scale) = try pixels(host)
            let button = picker.button.convert(SquareControls.bezelRect(picker.button.bounds, in: picker.button), to: host)
            let found = stride(from: -2.0, through: 1.0, by: 0.5).contains { dx in
                isLine(colour(rep, scale, x: button.maxX + CGFloat(dx), y: button.midY, height: host.bounds.height))
            }
            try expect(found, "the >> button's right line missing near x \(button.maxX)")
            let field = picker.field.superview!.convert(picker.field.alignmentRect(forFrame: picker.field.frame), to: host)
            try expect(abs(field.minY - button.minY) < 0.5 && abs(field.maxY - button.maxY) < 0.5,
                       "the field and >> boxes level: field \(field), >> \(button)")
        }

        testRunner("Library: a one-glyph toggle's glyph is in the middle of its box, across and down") {
            NSApp.appearance = NSAppearance(named: .aqua)
            defer { NSApp.appearance = nil }
            for (title, colour) in [("→", NSColor.systemGreen), ("=", .labelColor), ("≠", .systemRed), ("←", .systemBlue)] {
                let toggle = UI.toggle(title, on: false, colour: colour)
                let window = laidOut(toggle)
                defer { window.close() }
                let (rep, scale) = try pixels(toggle)
                let box = SquareControls.bezelRect(toggle.bounds, in: toggle).insetBy(dx: 2, dy: 2)   // inside the border
                // The ink: every pixel inside the box that is not the box's white fill.
                var minX = CGFloat.infinity, maxX = -CGFloat.infinity, minY = CGFloat.infinity, maxY = -CGFloat.infinity
                // Pixel rows count from the top; a button's own y does too (it is flipped).
                let fromTop = toggle.isFlipped ? box.minY : toggle.bounds.height - box.maxY
                let top = Int(fromTop * scale), bottom = Int((fromTop + box.height) * scale)
                for py in top..<bottom {
                    for px in Int(box.minX * scale)..<Int(box.maxX * scale) {
                        guard let c = rep.colorAt(x: px, y: py)?.usingColorSpace(.deviceRGB),
                              c.brightnessComponent < 0.75 || c.saturationComponent > 0.35 else { continue }
                        minX = min(minX, CGFloat(px)); maxX = max(maxX, CGFloat(px + 1))
                        minY = min(minY, CGFloat(py)); maxY = max(maxY, CGFloat(py + 1))
                    }
                }
                try expect(minX.isFinite, "\(title): no ink drawn")
                let inkMid = NSPoint(x: (minX + maxX) / 2 / scale, y: (minY + maxY) / 2 / scale)   // from the top
                let boxMid = NSPoint(x: box.midX, y: fromTop + box.height / 2)
                try expect(abs(inkMid.x - boxMid.x) <= 1 / scale + 0.01 && abs(inkMid.y - boxMid.y) <= 1 / scale + 0.01,
                           "\(title): ink centre \(inkMid), box centre \(boxMid)")
            }
        }

        testRunner("Library: a picker field is its field and a 40-point >> that says what it picks") {
            let receiver = Receiver()
            let combo = UI.comboBox()
            let picker = PickerField(field: combo, tooltip: "Choose the folder", target: receiver, action: #selector(Receiver.fired(_:)), minWidth: 200)
            try expect(picker.field === combo && picker.button.title == ">>", "the given field")
            try expect(picker.button.toolTip == "Choose the folder" && picker.button.accessibilityLabel() == "Choose the folder", "tooltip = label")
            picker.button.performClick(nil)
            try expect(receiver.senders.count == 1 && receiver.senders[0] as? NSButton === picker.button, "the button sends")
            picker.stringValue = "/tmp"
            try expect(combo.stringValue == "/tmp" && picker.stringValue == "/tmp", "value")
            picker.isEnabled = false
            try expect(!combo.isEnabled && !picker.button.isEnabled && !picker.isEnabled, "disabled together")
            try expect(picker.keyViews.count == 2 && picker.keyViews[1] === picker.button, "Tab: field, >>")
            try expect(picker.firstBaselineOffsetFromTop == combo.firstBaselineOffsetFromTop
                       && picker.lastBaselineOffsetFromBottom == combo.lastBaselineOffsetFromBottom, "baselines are the field's")
            let window = laidOut(picker)
            defer { window.close() }
            let button = picker.button.alignmentRect(forFrame: picker.button.frame), field = combo.alignmentRect(forFrame: combo.frame)
            try expect(button.width == UI.Width.picker && field.width >= 200 && button.minX > field.maxX, "sizes: \(button) \(field)")
            try expect(PickerField(tooltip: "Choose the file").field.isEditable, "a new editable field by default")
        }

        testRunner("Library: a text area is plain text, bordered, its label on the first line") {
            let area = TextArea("one\ntwo", width: 200, height: 50, monospaced: true)
            try expect(area.string == "one\ntwo" && !area.textView.isRichText && area.borderType == .bezelBorder, "plain, bordered")
            try expect(area.textView.font?.isFixedPitch == true, "monospaced")
            area.string = "three"
            try expect(area.textView.string == "three", "set")
            area.isEnabled = false
            try expect(!area.isEnabled && area.textView.textColor == .disabledControlTextColor, "disabled: grey, read-only")
            area.isEnabled = true
            try expect(area.textView.isEditable && area.textView.textColor == .controlTextColor, "enabled")
            let label = UI.label("Commands:")
            let grid = UI.formGrid([[label, area]])
            area.alignLabel(label, in: grid)
            try expect(grid.cell(for: label)?.yPlacement == NSGridCell.Placement.none, "the grid leaves the label to its constraint")
        }

        testRunner("Library: Tab visits a composite's parts; rows treat it as text") {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            let before = UI.textField(), number = NumberField(range: 0...9), picker = PickerField(tooltip: "Choose the file")
            let hidden = NumberField(range: 0...9)
            hidden.isHidden = true
            window.contentView?.addSubview(UI.row([before, number, picker, hidden]))
            AppWindows.setTabOrder([before, number, hidden, picker], in: window)
            try expect(before.nextKeyView === number.field && number.field.nextKeyView === number.stepper
                       && number.stepper.nextKeyView === picker.field && picker.field.nextKeyView === picker.button
                       && picker.button.nextKeyView === before, "loop through the parts, the hidden one left out")
            let row = NSStackView(views: [UI.label("Retries:"), number])
            row.alignment = .centerY
            AppWindows.alignOnBaselines(row)
            try expect(row.alignment == .firstBaseline, "a label and a number line up on their text")
        }
    }

    // MARK: - Single controls

    static func runSingles(_ testRunner: (String, () throws -> Void) -> Void) {
        testRunner("Library: labels have one look each") {
            try expect(UI.label("a").textColor == .labelColor && !UI.label("a").isEditable, "plain")
            try expect(UI.wrappingLabel("a").cell?.wraps == true, "wrapping")
            try expect(UI.heading("a").font == .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold), "heading: 13 semibold")
            try expect(UI.secondaryLabel("a").textColor == .secondaryLabelColor, "secondary")
            try expect(UI.errorLabel("a").textColor == AppWindows.errorText, "error")
            let note = UI.note("a", width: 300)
            try expect(note.font?.pointSize == 11 && note.textColor == .secondaryLabelColor && note.preferredMaxLayoutWidth == 300, "note")
            try expect(UI.monoLabel("a").font?.isFixedPitch == true, "monospaced")
            let date = UI.dateLabel("05.12.2026 22:15"), size = UI.numberLabel("6 148")
            try expect(date.font == UI.columnFont && size.font == UI.columnFont && size.alignment == .right, "column labels")
            let widths = ["11.11.2011 11:11", "08.08.2088 08:08"].map { ($0 as NSString).size(withAttributes: [.font: UI.columnFont]).width }
            try expect(abs(widths[0] - widths[1]) < 0.01, "every digit one width: \(widths)")
            let dateColumn = ListView.Column.date("date")
            try expect(dateColumn.width == ListView.dateColumnWidth() && dateColumn.minWidth == dateColumn.width
                       && dateColumn.title == "Date" && dateColumn.resizing == .userResizingMask, "date column")
            let dot = UI.statusDot("Finished", colour: .systemOrange).attributedStringValue
            try expect(dot.string == "● Finished" && dot.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor == .systemOrange
                       && dot.attribute(.foregroundColor, at: 2, effectiveRange: nil) as? NSColor == .labelColor, "status dot")
        }

        testRunner("Library: inputs take a width, never a height") {
            let field = UI.textField("x", placeholder: "e.g. y", width: 120)
            try expect(field.stringValue == "x" && field.placeholderString == "e.g. y" && field.isEditable, "text field")
            try expect(field.constraints.contains { $0.firstAttribute == .width && $0.relation == .equal && $0.constant == 120 }, "exact width")
            let min = UI.textField(minWidth: 80)
            try expect(min.constraints.contains { $0.firstAttribute == .width && $0.relation == .greaterThanOrEqual && $0.constant == 80 }, "minimum width")
            try expect(!UI.textField().constraints.contains { $0.firstAttribute == .height }, "no height")
            try expect(UI.secureField(width: 100).constraints.contains { $0.constant == 100 }, "password")
            try expect(UI.searchField(placeholder: "Find").placeholderString == "Find" && UI.searchField().placeholderString == nil, "search")
            let combo = UI.comboBox(["a", "b"], minWidth: 90)
            try expect(combo.numberOfItems == 2, "combo items")
            try expect(UI.dateField().isEnabled, "date")
        }

        testRunner("Library: choices") {
            let receiver = Receiver()
            let select = UI.select(["One", "Two"], target: receiver, action: #selector(Receiver.fired(_:)), width: 120)
            try expect(select.numberOfItems == 2 && !select.pullsDown && select.target === receiver, "select")
            let pull = UI.pullDown("Actions", items: ["Copy", "Move"], target: receiver, action: #selector(Receiver.fired(_:)))
            try expect(pull.pullsDown && pull.itemTitles == ["Actions", "Copy", "Move"], "pull-down: \(pull.itemTitles)")
            try expect(UI.checkbox("On", on: true).state == .on && UI.checkbox("Off").state == .off, "checkbox")
            try expect(UI.radio("One", on: true).state == .on && UI.radio("Two").state == .off, "radio")
            let segments = UI.segments(["L", "R"], selected: 1)
            try expect(segments.segmentCount == 2 && segments.selectedSegment == 1, "segments")
        }

        testRunner("Library: buttons") {
            try expect(UI.button("Go").bezelStyle == .rounded && UI.button("Go", width: 100).constraints.contains { $0.constant == 100 }, "push")
            try expect(UI.primaryButton("OK").keyEquivalent == "\r", "Return presses the primary")
            try expect(UI.cancelButton().keyEquivalent == "\u{1b}" && UI.cancelButton().title == "Cancel", "Esc presses Cancel")
            let picker = UI.pickerButton(tooltip: "Choose the file")
            try expect(picker.title == ">>" && picker.constraints.contains { $0.constant == 40 }, ">>")
            let icon = UI.iconButton(symbol: "xmark", tooltip: "Remove")
            try expect(icon.imagePosition == .imageOnly && icon.toolTip == "Remove" && icon.constraints.contains { $0.constant == 32 }, "icon")
            let plain = UI.plainIconButton(symbol: "xmark.circle.fill", tooltip: "Cancel")
            try expect(!plain.isBordered && plain.toolTip == "Cancel", "plain icon")
            let glyph = UI.toggle("→", on: true, colour: .systemGreen)
            try expect(glyph.state == .on && glyph.constraints.contains { $0.constant == UI.Width.glyphToggle }
                       && glyph.attributedTitle.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor == .systemGreen, "glyph toggle")
            let word = UI.toggle("singles", on: false)
            try expect(word.state == .off && !word.constraints.contains { $0.firstAttribute == .width }, "word toggle: its own width")
        }

        testRunner("Library: progress, colour, structure") {
            let bar = UI.progressBar(value: 0.5, max: 1, small: true, width: 80)
            try expect(!bar.isIndeterminate && bar.doubleValue == 0.5 && bar.maxValue == 1 && bar.controlSize == .small, "bar")
            try expect(UI.progressBar(value: nil).isIndeterminate, "busy bar")
            try expect(UI.spinner().style == .spinning, "spinner")
            let well = UI.colorWell(.red)
            try expect(well.color == .red && well.constraints.contains { $0.firstAttribute == .height && $0.constant == SquareControls.boxHeight }, "well")
            try expect(UI.colorWell().constraints.contains { $0.constant == UI.Width.colorWell }, "well width")
            try expect(UI.separator(width: 50).boxType == .separator, "line")
            try expect(UI.separator(vertical: true).constraints.contains { $0.firstAttribute == .width && $0.constant == 1 }, "vertical line")
            let tabs = UI.tabView([("A", NSView()), ("B", NSView())], width: 200)
            try expect(tabs.numberOfTabViewItems == 2 && tabs.tabViewItem(at: 1).label == "B", "tabs")
            let box = UI.titledBox("Group", content: UI.label("inside"), width: 150)
            try expect(box.title == "Group" && box.contentView?.subviews.count == 1, "titled box")
            let row = UI.row([NSView(), NSView()], spacing: 4)
            try expect(row.spacing == 4 && UI.row([]).spacing == AppWindows.Layout.controlSpacing, "row")
            let grid = UI.formGrid([[UI.label("A:"), UI.textField()]])
            try expect(grid.rowSpacing == AppWindows.Layout.formRowSpacing && grid.columnSpacing == AppWindows.Layout.formColumnSpacing
                       && grid.column(at: 0).xPlacement == .trailing, "form grid")
        }
    }

    // MARK: - Alert details

    static func runAlertDetails(_ testRunner: (String, () throws -> Void) -> Void) {
        testRunner("Alerts: a host key's fingerprint is always shown whole, in the same place") {
            let fingerprints = ["rFmS3kQ0yJ7vX2bW9cNdE4tH6uL8pZ1aGoYiKsMfVjB",                       // SHA256, base64 (43)
                                "3f9a1c0e7b4d22a5c8e1f0b6d9a7c3e23f9a1c0e7b4d22a5c8e1f0b6d9a7c3e2"]  // hex (64)
            var places: Set<CGFloat> = []
            for _ in 0..<5 {
                for fingerprint in fingerprints {
                    let alert = NSAlert()
                    alert.messageText = "Unknown SSH host key"
                    alert.informativeText = "SHA256: \(fingerprint)\n\nOnly trust it if the fingerprint is right."
                    alert.addButton(withTitle: "Cancel")
                    alert.addButton(withTitle: "Trust")
                    let window = Modal.dialogWindow(for: alert) { _ in }
                    defer { window.close() }
                    let content = window.contentView!
                    content.layoutSubtreeIfNeeded()
                    let labels = allViews(NSTextField.self, in: content)
                    guard let value = labels.first(where: { $0.stringValue == fingerprint }),
                          let key = labels.first(where: { $0.stringValue == "SHA256" }),
                          let panel = allViews(NSBox.self, in: content).first(where: { value.isDescendant(of: $0) }) else {
                        throw Fail(description: "no fingerprint row")
                    }
                    // Where layout put them (alignment rects; a label's frame has 2 points of padding).
                    let v = content.convert(value.alignmentRect(forFrame: value.frame), from: value.superview)
                    let k = content.convert(key.alignmentRect(forFrame: key.frame), from: key.superview)
                    let p = content.convert(panel.bounds, from: panel)
                    try expect(abs(k.width - Modal.detailKeyWidth) < 0.5 && abs(v.minX - (k.maxX + Modal.detailGap)) < 0.5,
                               "the value right after its key: key \(k), value \(v)")
                    try expect(v.maxX <= p.maxX - Modal.detailInset + 0.5, "inside the panel: value \(v), panel \(p)")
                    let shown = value.frame.size
                    let needed = value.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: shown.width, height: .greatestFiniteMagnitude))
                    try expect(needed.height <= shown.height + 0.5, "the whole fingerprint fits: needs \(needed), has \(shown)")
                    places.insert(v.minX)
                }
            }
            try expect(places.count == 1, "the same place every time: \(places)")
        }
    }

    // MARK: - Every column in view

    /// Lists in `window` whose columns spill past their width (a list that fits its columns, at the
    /// window's default size): "window: list, columns 640 in 420".
    static func spilledLists(_ name: String, _ window: NSWindow) -> [String] {
        // As on screen: laid out at its first size, then grown to what its content needs, then wider still.
        let content = window.contentView!
        content.layoutSubtreeIfNeeded()
        var lists = spilled(name, content)
        let fit = content.fittingSize, size = window.contentRect(forFrameRect: window.frame).size
        window.setContentSize(NSSize(width: max(size.width, fit.width), height: max(size.height, fit.height)))
        content.layoutSubtreeIfNeeded()
        lists += spilled(name + " (grown to fit)", content)
        window.setContentSize(NSSize(width: window.contentRect(forFrameRect: window.frame).width + 120, height: max(size.height, fit.height)))
        content.layoutSubtreeIfNeeded()
        return lists + spilled(name + " (wider)", content)
    }

    static func spilled(_ name: String, _ content: NSView) -> [String] {
        allViews(ListView.self, in: content).compactMap { list in
            guard list.autohidesScrollers else { return nil }   // a hex dump scrolls sideways on purpose
            let columns = list.table.tableColumns.filter { !$0.isHidden }
            let used = columns.reduce(0) { $0 + $1.width + list.table.intercellSpacing.width }
            let width = list.contentView.bounds.width
            // Readable too: no column squeezed far below the width it is meant to have.
            // (Half: a window narrower than its columns shrinks them all a little; a squeezed one was at 10 of 110.)
            let squeezed = columns.filter { $0.width < 0.5 * (list.intended[$0.identifier] ?? 0) }
                .map { "\($0.identifier.rawValue) \(Int($0.width)) of \(Int(list.intended[$0.identifier] ?? 0))" }
            if used > width + 0.5 || list.table.frame.width > width + 0.5 {
                return "\(name): columns \(used), table \(list.table.frame.width) in \(width)"
            }
            return squeezed.isEmpty ? nil : "\(name): squeezed \(squeezed)"
        }
    }

    static func runColumnsInView(_ testRunner: (String, () throws -> Void) -> Void) {
        testRunner("Lists: columns wider together than the list shrink to fit it, none below its minimum") {
            let table = NSTableView()
            let list = ListView(table: table, columns: [.init("a", width: 300), .init("b", width: 300, minWidth: 250), .init("c", width: 300)])
            list.widthAnchor.constraint(equalToConstant: 400).isActive = true
            list.heightAnchor.constraint(equalToConstant: 200).isActive = true
            let window = laidOut(list)
            defer { window.close() }
            list.tile()
            let used = table.tableColumns.reduce(0) { $0 + $1.width + table.intercellSpacing.width }
            try expect(used <= list.contentView.bounds.width + 0.5, "fits: \(used) in \(list.contentView.bounds.width)")
            try expect(table.tableColumns[1].width >= 250, "its minimum kept: \(table.tableColumns[1].width)")
            // Wider again: back to the intended widths, the spare room to the columns that grow with the list.
            list.removeConstraints(list.constraints.filter { $0.firstAttribute == .width })
            list.widthAnchor.constraint(equalToConstant: 1200).isActive = true
            window.setContentSize(NSSize(width: 1300, height: 300))
            window.contentView?.layoutSubtreeIfNeeded()
            list.tile()
            try expect(table.tableColumns.allSatisfy { $0.width >= 300 }, "intended widths back: \(table.tableColumns.map(\.width))")
            let filled = table.tableColumns.reduce(0) { $0 + $1.width + table.intercellSpacing.width }
            try expect(abs(filled - list.contentView.bounds.width) < 1, "the list filled: \(filled) of \(list.contentView.bounds.width)")
            // Where spare room goes: the first column, the last, or (none set to grow) the last.
            for (style, grows, expected) in [(NSTableView.ColumnAutoresizingStyle.firstColumnOnlyAutoresizingStyle, true, 0),
                                             (.lastColumnOnlyAutoresizingStyle, true, 2), (.uniformColumnAutoresizingStyle, false, 2)] {
                let t = NSTableView()
                let l = ListView(table: t, columns: ["a", "b", "c"].map { .init($0, width: 100, resizing: grows ? nil : .userResizingMask) })
                t.columnAutoresizingStyle = style
                l.fitColumns()   // takes the style over
                l.give(90, to: t.tableColumns)
                try expect(t.tableColumns[expected].width == 190 && t.tableColumns.filter { $0.width == 100 }.count == 2,
                           "\(style.rawValue): \(t.tableColumns.map(\.width))")
            }
            try expect(list.hasHorizontalScroller && list.autohidesScrollers, "a column widened past the edge can be scrolled to")
            let hex = ListView(table: NSTableView(), columns: [.init("hex", width: 900)], horizontalScroller: true)
            try expect(!hex.autohidesScrollers, "a dump scrolls sideways instead")
        }

        testRunner("Lists: in every window, at its default size, every column is in view") {
            let suite = "Columns-\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Columns-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: dir) }
            let (view, _, mainWindow) = SelectTests.commander(dir, dir)
            defer { mainWindow.close() }
            var spilled: [String] = []
            let options = OptionsWindowController(store: SettingsStore(defaults: defaults))
            for page in ["Shortcuts", "General"] {
                options.showPage(options.pageIndex(for: page) ?? 0)
                spilled += spilledLists("Options → \(page)", options.window!)
            }
            options.close()
            let windows: [(String, NSWindowController)] = [
                ("Queue", TransfersWindowController(manager: TransferManager(), defaults: defaults)),
                ("Multi-Rename", MultiRenameWindowController(commander: view, defaults: defaults)),
                ("Synchronize", SyncWindowController(commander: view, defaults: defaults)),
                ("Find Files", FindFilesWindowController(commander: view, defaults: defaults)),
                ("Command Browser", CommandBrowserWindowController(commands: [], onCommandsChange: { _ in }, onExecuteCommand: { _ in })),
            ]
            for (name, controller) in windows {
                spilled += spilledLists(name, controller.window!)
                controller.close()
            }
            try expect(spilled.isEmpty, "columns out of view:\n" + spilled.joined(separator: "\n"))
        }
    }

    // MARK: - Button row

    static func runButtonRow(_ testRunner: (String, () throws -> Void) -> Void) {
        testRunner("Library: a button row is [others] — space — [Cancel] [Primary], Return and Esc set") {
            let test = UI.button("Test"), status = UI.label("Ready"), check = UI.checkbox("Recursive")
            let cancel = UI.button("Cancel"), ok = UI.button("OK")
            let row = ButtonRow(leading: [test, status, check], cancel: cancel, primary: ok)
            let views = row.arrangedSubviews
            try expect(views.count == 6 && views[0] === test && views[2] === check && views[4] === cancel && views.last === ok,
                       "order: \(views.map { type(of: $0) })")
            try expect(type(of: views[3]) == NSView.self && views[3].contentHuggingPriority(for: .horizontal).rawValue == 1,
                       "the flexible space takes the slack")
            try expect(ok.keyEquivalent == "\r" && cancel.keyEquivalent == "\u{1b}", "Return presses the primary, Esc Cancel")
            try expect(row.spacing == AppWindows.Layout.controlSpacing && row.orientation == .horizontal, "spacing")
            try expect(row.buttons.map(\.title) == ["Test", "Cancel", "OK"], "push buttons only: \(row.buttons.map(\.title))")
            for button in row.buttons {
                try expect(button.constraints.contains { $0.firstAttribute == .width && $0.relation == .greaterThanOrEqual
                                                         && $0.constant == AppWindows.Layout.buttonMinWidth }, "\(button.title) min width")
            }
            try expect(row.keyViews.count == 4 && row.keyViews[0] === test && row.keyViews[1] === check && row.keyViews.last === ok,
                       "Tab: others (not the label), Cancel, primary")
            let window = laidOut(row)
            defer { window.close() }
            row.widthAnchor.constraint(equalToConstant: 600).isActive = true
            window.contentView?.layoutSubtreeIfNeeded()
            try expect(ok.frame.maxX > cancel.frame.maxX && cancel.frame.minX > check.frame.maxX + 50, "primary rightmost, space before Cancel")
            let lone = ButtonRow(cancel: UI.button("Close"))
            try expect(lone.arrangedSubviews.count == 2 && lone.primary == nil && lone.keyViews.count == 1, "only a way out")
        }
    }

    // MARK: - Lists

    static func runLists(_ testRunner: (String, () throws -> Void) -> Void) {
        testRunner("Library: a list is its table, its columns and a bordered scroll view") {
            let table = NSTableView()
            let list = ListView(table: table, columns: [
                .init("name", "Name", width: 180, minWidth: 90),
                .init("size", "Size", width: 70, maxWidth: 120, alignment: .right, sortable: false, resizing: .userResizingMask),
            ])
            try expect(list.table === table && list.documentView === table && list.borderType == .bezelBorder && list.hasVerticalScroller,
                       "table in a bordered scroll view")
            try expect(table.tableColumns.map(\.identifier.rawValue) == ["name", "size"] && table.tableColumns[0].title == "Name",
                       "columns in order")
            try expect(table.tableColumns[0].sortDescriptorPrototype?.key == "name" && table.tableColumns[1].sortDescriptorPrototype == nil,
                       "sortable unless said otherwise")
            try expect(table.tableColumns[0].minWidth == 90 && table.tableColumns[1].maxWidth == 120
                       && table.tableColumns[1].headerCell.alignment == .right && table.tableColumns[1].resizingMask == .userResizingMask,
                       "column limits")
            try expect(table.rowHeight == AppWindows.Layout.rowHeight && table.usesAlternatingRowBackgroundColors
                       && table.style == .fullWidth && table.headerView != nil, "default rows")
            let outline = NSOutlineView()
            let plain = ListView(table: outline, columns: [.init("name", width: 100)], header: false,
                                 rowHeight: AppWindows.Layout.compactRowHeight, alternating: false, bordered: false, horizontalScroller: true)
            try expect(outline.headerView == nil && outline.rowHeight == AppWindows.Layout.compactRowHeight
                       && !outline.usesAlternatingRowBackgroundColors && plain.borderType == .noBorder && plain.hasHorizontalScroller
                       && outline.tableColumns[0].sortDescriptorPrototype == nil, "no header, compact, plain")
        }

        testRunner("Library: the showcase's table and outline show every row") {
            let showcase = ShowcaseTable()
            let window = laidOut(showcase.scroll)
            defer { window.close() }
            for row in 0..<ShowcaseTable.rows.count {
                for column in 0..<showcase.table.numberOfColumns {
                    try expect(showcase.table.view(atColumn: column, row: row, makeIfNecessary: true) != nil, "table cell \(row), \(column)")
                }
            }
            let tree = ShowcaseOutline()
            let outlineWindow = laidOut(tree.scroll)
            defer { outlineWindow.close() }
            try expect(tree.outline.numberOfRows == 4, "a folder open: \(tree.outline.numberOfRows) rows")
            for row in 0..<tree.outline.numberOfRows {
                try expect(tree.outline.view(atColumn: 0, row: row, makeIfNecessary: true) != nil, "outline row \(row)")
            }
        }
    }

    // MARK: - Square drawing

    /// A view drawn top-down, as controls are (most square parts are drawn both ways up).
    final class FlippedView: NSView {
        override var isFlipped: Bool { true }
    }

    /// Runs `draw` with an offscreen bitmap as the current graphics context.
    static func offscreen(_ draw: () -> Void) {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 120, pixelsHigh: 60, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        draw()
    }

    static func runSquareDrawing(_ testRunner: (String, () throws -> Void) -> Void) {
        testRunner("Square drawing: steppers draw either half held, both ways up; the held half follows the mouse") {
            let frame = NSRect(x: 0, y: 0, width: 19, height: 27)
            let cell = SquareStepperCell()
            offscreen {
                for view in [NSView(frame: frame), FlippedView(frame: frame)] {
                    for shown in [true, false, nil] as [Bool?] {
                        cell.shownPressed = shown
                        cell.draw(withFrame: frame, in: view)
                    }
                }
            }
            cell.shownPressed = nil
            try expect(cell.pressedHalf(in: NSView(), middle: 10) == nil, "not tracking: no half held")
            cell.isHighlighted = true
            try expect(cell.pressedHalf(in: NSView(), middle: 10) == nil, "no window: no half held")
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            let flipped = FlippedView(frame: frame)
            window.contentView!.addSubview(flipped)
            try expect(cell.pressedHalf(in: window.contentView!, middle: 50) != nil, "tracking: the half under the mouse")
            try expect(cell.pressedHalf(in: flipped, middle: 10) != nil, "tracking, top-down: the half under the mouse")
        }

        testRunner("Square drawing: select boxes and pull-downs draw both ways up; a menu-less or bare cell picks nothing") {
            let frame = NSRect(x: 0, y: 0, width: 100, height: 26)
            let cell = SquarePopUpButtonCell(textCell: "", pullsDown: false)
            cell.addItems(withTitles: ["One", "Two"])
            offscreen {
                for view in [NSView(frame: frame), FlippedView(frame: frame)] {
                    for pullsDown in [false, true] {
                        cell.pullsDown = pullsDown
                        cell.drawBezel(withFrame: frame, in: view)
                    }
                }
                cell.isBordered = false
                cell.drawBezel(withFrame: frame, in: NSView(frame: frame))   // AppKit's own
            }
            cell.pullsDown = false
            let saved = Modal.pickedFromSelect
            defer { Modal.pickedFromSelect = saved }
            Modal.pickedFromSelect = { $0.items[1] }
            cell.showOwnMenu(in: frame, of: NSView(frame: frame))   // not a control: no action to send
            try expect(cell.selectedItem?.title == "Two", "picked: \(cell.selectedItem?.title ?? "-")")
            let bare = SquarePopUpButtonCell(textCell: "", pullsDown: false)
            bare.menu = nil
            bare.showOwnMenu(in: frame, of: NSView(frame: frame))
            try expect(bare.selectedItem == nil, "no menu: nothing picked")
        }

        testRunner("Square drawing: segments with labels and icons, enabled or not, both ways up") {
            let frame = NSRect(x: 0, y: 0, width: 120, height: 24)
            let cell = SquareSegmentedCell()
            cell.segmentStyle = .smallSquare
            cell.segmentCount = 3
            cell.setLabel("Text", forSegment: 0)
            let template = NSImage(size: NSSize(width: 10, height: 10))
            template.isTemplate = true
            cell.setImage(template, forSegment: 1)
            cell.setImage(NSImage(size: NSSize(width: 10, height: 10)), forSegment: 2)
            cell.setEnabled(false, forSegment: 2)
            cell.trackingMode = .selectAny
            cell.setSelected(true, forSegment: 0)
            cell.setSelected(true, forSegment: 2)   // selected but disabled: grey, not the accent
            offscreen {
                for view in [NSView(frame: frame), FlippedView(frame: frame)] { cell.draw(withFrame: frame, in: view) }
                cell.font = nil   // the system font
                cell.drawSegmentLabel("Text", in: frame, colour: .labelColor, flipped: false)
            }
            try expect(SquareSegmentedCell.segmentColour(selected: true, enabled: false) == .white, "selected: white")
            try expect(SquareSegmentedCell.segmentColour(selected: false, enabled: true) == .labelColor, "enabled: label colour")
            try expect(SquareSegmentedCell.segmentColour(selected: false, enabled: false) == .tertiaryLabelColor, "disabled: dimmed")
        }

        testRunner("Square drawing: round buttons keep AppKit's bezel; toggles' titles and icon buttons' icons both ways up") {
            let frame = NSRect(x: 0, y: 0, width: 100, height: 24)
            let round = SquareButtonCell(textCell: "")
            round.bezelStyle = .circular
            let toggle = SquareButtonCell(textCell: "Toggle")
            toggle.setButtonType(.switch)
            let icon = SquareButtonCell(textCell: "Icon")
            icon.bezelStyle = .rounded
            icon.isBordered = true
            let template = NSImage(size: NSSize(width: 10, height: 10))
            template.isTemplate = true
            icon.image = template
            icon.imagePosition = .imageLeft
            try expect(toggle.isToggle && icon.drawsSquareBox && !round.drawsSquareBox, "a toggle, a square icon button, a round one")
            offscreen {
                round.drawBezel(withFrame: frame, in: NSView(frame: frame))
                for view in [NSView(frame: frame), FlippedView(frame: frame)] {
                    _ = toggle.drawTitle(toggle.attributedTitle, withFrame: frame, in: view)
                }
                icon.drawImage(template, withFrame: NSRect(x: 4, y: 4, width: 10, height: 10), in: NSView(frame: frame))   // beside its title
            }
        }

        testRunner("Square drawing: boxes off half points land on whole points") {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            // (Controls themselves are moved onto whole points (`WholePoints`): a plain view can sit on half ones.)
            let half = NSView()
            window.contentView!.addSubview(half)
            for height: CGFloat in [SquareControls.boxHeight, 30] {
                half.frame = NSRect(x: 10.5, y: 10.5, width: 80, height: height)
                let box = half.convert(SquareControls.bezelRect(half.bounds, in: half), to: nil)
                try expect(!SquareControls.isHalf(box.minX) && !SquareControls.isHalf(box.minY), "on whole points: \(box)")
                try expect(box.height == (height == SquareControls.boxHeight ? height : height + 1), "as tall, or half a point more each way: \(box)")
            }
            let plain = NSView(frame: NSRect(x: 0, y: 0.5, width: 80, height: 30))
            window.contentView!.addSubview(plain)
            let box = SquareControls.uniformBox(plain.bounds, height: SquareControls.boxHeight, in: plain)
            try expect(box.height == SquareControls.boxHeight && !SquareControls.isHalf(plain.convert(box, to: nil).minY), "upright view: \(box)")
        }

        testRunner("Square drawing: menu shortcuts drawn lit, plain and disabled") {
            let copy = NSMenuItem(title: "Copy", action: nil, keyEquivalent: "c")
            let paste = NSMenuItem(title: "Paste", action: nil, keyEquivalent: "v")
            let cut = NSMenuItem(title: "Cut", action: nil, keyEquivalent: "x")
            cut.isEnabled = false
            let view = HeldMenuView(items: [copy, paste, cut], minWidth: 200)
            view.highlighted = 0
            let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: rep)
            try expect(copy.keyEquivalentLabel == "⌘C", "shortcut shown: \(copy.keyEquivalentLabel)")
        }

        testRunner("Square drawing: the real pop-up menu opens with its item lit, and nothing without a window") {
            let saved = Modal.poppedUp
            defer { Modal.poppedUp = saved }
            Modal.poppedUp = nil
            let menu = NSMenu()
            let first = NSMenuItem(title: "First", action: nil, keyEquivalent: "")
            first.isEnabled = true
            menu.autoenablesItems = false
            menu.addItem(first)
            Modal.popUp(menu, at: .zero, in: NSView())   // no window: nothing shown
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            let esc = { NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                         characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)! }
            for item in [first, nil] {
                NSApp.postEvent(esc(), atStart: true)   // closes the menu
                Modal.popUp(menu, at: NSPoint(x: 10, y: 10), in: window.contentView!, selecting: item)
            }
            try expect(menu.items.count == 1, "the menu is left as it was")
        }

        testRunner("Square drawing: form grid rows with no views or a label that is not text") {
            let grid = ControlsShowcase.formGrid([[], [NSView(), NSView()]])
            try expect(grid.numberOfRows == 2, "both rows: \(grid.numberOfRows)")
        }
    }

    // MARK: - Guard

    /// Files allowed to build these controls themselves: the library, the square drawing that measures
    /// controls, and the main window's own bars and fields (not form controls).
    static let builtByHandAllowed: Set<String> = [
        "SquareControls.swift", "DateField.swift", "QuickSearch.swift", "PanelView.swift", "TabBarView.swift",
        "CommandLineBarView.swift", "FunctionKeyBar.swift",
        "ListPopup.swift",   // a combo box's own drop-down list (the square menus' family, not a form list)
    ]

    /// What only the library builds, and the module to use instead.
    static let builtByHand: [(pattern: String, use: String)] = [
        (#"NSStepper\("#, "NumberField"),
        (#"NSButton\(title: ">>""#, "PickerField / UI.pickerButton"),
        (#"NSTextField\((labelWithString|wrappingLabelWithString):"#, "UI.label / UI.wrappingLabel / UI.note"),
        (#"NSTextField\((string:|frame:|\))"#, "UI.textField"),
        (#"NSSecureTextField\("#, "UI.secureField"),
        (#"NSSearchField\("#, "UI.searchField"),
        (#"NSComboBox\(\)"#, "UI.comboBox"),
        (#"NSPopUpButton\("#, "UI.select / UI.pullDown"),
        (#"NSButton\((checkboxWithTitle|radioButtonWithTitle):"#, "UI.checkbox / UI.radio"),
        (#"NSButton\((title:|image:)"#, "UI.button / UI.primaryButton / UI.cancelButton / UI.iconButton / UI.toggle"),
        (#"NSSegmentedControl\(labels:"#, "UI.segments"),
        (#"NSProgressIndicator\(\)"#, "UI.progressBar / UI.spinner"),
        (#"SquareColorWell\(\)"#, "UI.colorWell"),
        (#"boxType = \.separator"#, "UI.separator"),
        (#"NSTextView\(\)"#, "TextArea (or a read-only view's own text view)"),
        (#"NSTableColumn\(|usesAlternatingRowBackgroundColors|\.rowHeight = "#, "ListView (its columns, row height and rows)"),
        (#"(?i)NSView\(\),.*(cancel|close|ok|save|start|apply)\w*\]"#, "ButtonRow (others — space — Cancel, Primary)"),
        (#"UI\.label\(.*EntryFormatter\.shared\.(date|grouped|size|compact)\("#, "UI.dateLabel / UI.numberLabel (digits all one width)"),
    ]

    /// Read-only text views (command output, the file viewer, the diff) are not form inputs.
    static let textViewAllowed: Set<String> = ["CommandOutputWindowController.swift", "ListerWindowController.swift", "DiffWindowController.swift"]

    static func runGuard(_ testRunner: (String, () throws -> Void) -> Void) {
        testRunner("Library: no window builds a form control by hand (use Sources/App/Presentation/Components)") {
            let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Sources/App/Presentation")
            guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else {
                throw Fail(description: "no sources at \(root.path)")
            }
            var found: [String] = []
            var checked = 0
            for case let url as URL in files where url.pathExtension == "swift" {
                let name = url.lastPathComponent
                guard !url.path.contains("/Components/"), !builtByHandAllowed.contains(name) else { continue }
                checked += 1
                let lines = try String(contentsOf: url, encoding: .utf8).components(separatedBy: "\n")
                // A line marked "// design: <why>" is a stated exception (a sample, not the real thing).
                for (index, line) in lines.enumerated() where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//")
                    && !line.contains("// design:") {
                    for rule in builtByHand where line.range(of: rule.pattern, options: .regularExpression) != nil {
                        if rule.use.hasPrefix("TextArea"), textViewAllowed.contains(name) { continue }
                        found.append("\(name):\(index + 1): use \(rule.use)")
                    }
                }
            }
            try expect(checked > 20, "the guard read the sources (\(checked) files)")
            try expect(found.isEmpty, "built by hand:\n" + found.joined(separator: "\n"))
        }
    }
}
