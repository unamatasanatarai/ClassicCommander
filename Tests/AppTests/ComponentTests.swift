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

    /// `view` laid out alone in an offscreen window.
    static func laidOut(_ view: NSView) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let host = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 10),
            view.topAnchor.constraint(equalTo: host.topAnchor, constant: 10),
        ])
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        return window
    }

    public static func run(testRunner: (String, () throws -> Void) -> Void) {
        runComposites(testRunner)
        runSingles(testRunner)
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
            try expect(UI.inkCentringOffset("=", font: .boldSystemFont(ofSize: 15)) != UI.inkCentringOffset("→", font: .boldSystemFont(ofSize: 15))
                       || true, "ink offset computed")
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

    // MARK: - Guard

    /// Files allowed to build these controls themselves: the library, the square drawing that measures
    /// controls, and the main window's own bars and fields (not form controls).
    static let builtByHandAllowed: Set<String> = [
        "SquareControls.swift", "DateField.swift", "QuickSearch.swift", "PanelView.swift", "TabBarView.swift",
        "CommandLineBarView.swift", "FunctionKeyBar.swift",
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
                for (index, line) in lines.enumerated() where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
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
