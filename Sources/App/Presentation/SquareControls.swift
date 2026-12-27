import AppKit

/// One shape for every control: square corners. Push buttons, pop-ups and combo boxes keep their
/// AppKit bezel style (so every layout stays as it is) but draw a square bezel inside the same
/// visible rectangle; segmented controls and search fields use AppKit's own square styles
/// (`AppWindows.styleButtons`), and tab views use `SquareTabView`.
enum SquareControls {
    /// Every button, pop-up and combo box made from now on draws square. Call before any window is built.
    static func install() {
        NSButton.cellClass = SquareButtonCell.self
        NSPopUpButton.cellClass = SquarePopUpButtonCell.self
        NSComboBox.cellClass = SquareComboBoxCell.self
        NSSegmentedControl.cellClass = SquareSegmentedCell.self
        NSTextField.cellClass = SquareTextFieldCell.self
        NSSearchField.cellClass = SquareSearchFieldCell.self
        NSStepper.cellClass = SquareStepperCell.self
        BoxAlignment.install()
        SquareSecureTextField.install()
        WholePoints.install()
    }

    /// Bezel styles drawn as a square box; round by nature (help, disclosure, circular) stay as they are.
    static func isSquared(_ style: NSButton.BezelStyle) -> Bool {
        ![.disclosure, .roundedDisclosure, .helpButton, .circular].contains(style)
    }

    /// The part of `frame` AppKit draws the bezel in: the frame less the control's alignment insets,
    /// grown to whole points in the window. A push button's or pop-up's box (20 points, starting on a
    /// half point) becomes 21, as tall as a text field and lined up with it, with sharp edges.
    static func bezelRect(_ frame: NSRect, in view: NSView) -> NSRect {
        let i = view.alignmentRectInsets
        let top = view.isFlipped ? i.top : i.bottom
        let bottom = view.isFlipped ? i.bottom : i.top
        var rect = NSRect(x: frame.minX + i.left, y: frame.minY + top,
                          width: max(0, frame.width - i.left - i.right), height: max(0, frame.height - top - bottom))
        let inWindow = view.convert(rect, to: nil)
        if let height = uniformHeight(of: view, alignmentHeight: rect.height) {
            rect = uniformBox(rect, height: height, in: view)
        } else if isHalf(inWindow.minY) {
            // Lines on whole points: a text field's box moves half a point (it stays as tall as the
            // others), anything else grows by half a point each way.
            rect = rect.height == boxHeight ? rect.offsetBy(dx: 0, dy: -0.5) : rect.insetBy(dx: 0, dy: -0.5)
        }
        if isHalf(inWindow.minX) { rect = rect.insetBy(dx: -0.5, dy: 0) }
        return rect
    }

    /// One height for every box beside a text field, and the text as far below its top as a text
    /// field's: side by side on one baseline, the boxes line up too. (Baselines are measured from the
    /// top of the alignment rect, which is `rect`.) Its top on a whole point of the window.
    static func uniformBox(_ rect: NSRect, height: CGFloat, in view: NSView) -> NSRect {
        let below = view.firstBaselineOffsetFromTop - fieldBaseline(for: (view as? NSControl)?.font)
        let top = view.isFlipped ? rect.minY + below : rect.maxY - below - height
        let inWindow = view.convert(NSRect(x: rect.minX, y: top, width: rect.width, height: height), to: nil)
        let snapped = view.convert(NSRect(x: inWindow.minX, y: inWindow.minY.rounded(), width: inWindow.width, height: height), from: nil)
        return NSRect(x: rect.minX, y: snapped.minY, width: rect.width, height: height)
    }

    /// The height of a text field (and so of every box drawn beside one).
    static let boxHeight: CGFloat = 21

    private static var fieldBaselines: [CGFloat: CGFloat] = [:]

    /// How far below its top a `boxHeight` text field in `font` puts its text's baseline.
    static func fieldBaseline(for font: NSFont?) -> CGFloat {
        let font = font ?? .systemFont(ofSize: NSFont.systemFontSize)
        if let known = fieldBaselines[font.pointSize] { return known }
        let field = NSTextField(string: "")
        field.font = .systemFont(ofSize: font.pointSize)
        field.frame = NSRect(x: 0, y: 0, width: 100, height: boxHeight)
        let baseline = field.firstBaselineOffsetFromTop
        fieldBaselines[font.pointSize] = baseline
        return baseline
    }

    /// `boxHeight` for regular-size push buttons, select boxes, combo boxes and segmented controls
    /// (whose own boxes are 18 to 22 points); nil for the rest (text fields are as tall as their frame,
    /// small controls and big tiles keep their size).
    static func uniformHeight(of view: NSView, alignmentHeight: CGFloat) -> CGFloat? {
        guard let control = view as? NSControl, control.controlSize == .regular,
              (16...26).contains(alignmentHeight), view.frame.height >= boxHeight else { return nil }
        return hasTextBox(control) ? boxHeight : nil
    }

    /// Push buttons with a title, select boxes, combo boxes, search fields and segmented controls: a
    /// box with a line of text in it, to line up with a text field's.
    static func hasTextBox(_ control: NSControl) -> Bool {
        switch control {
        case is NSComboBox, is NSSegmentedControl, is NSPopUpButton, is NSSearchField: return true
        case let button as NSButton:
            // (Icon-only buttons keep their box centred on the icon: they have no text to line up.)
            guard (button.cell as? SquareButtonCell)?.isToggle == false, button.isBordered,
                  button.bezelStyle != .inline, !button.title.isEmpty else { return false }
            return true
        default: return false
        }
    }

    /// A coordinate halfway between two points.
    static func isHalf(_ value: CGFloat) -> Bool { abs(abs(value.truncatingRemainder(dividingBy: 1)) - 0.5) < 0.01 }

    static var border: NSColor {
        // Opaque: one grey whatever is under it (a translucent line came out lighter or darker on each fill).
        AppWindows.Palette.isDark ? NSColor(srgbRed: 84 / 255, green: 84 / 255, blue: 84 / 255, alpha: 1)
            : NSColor(srgbRed: 168 / 255, green: 168 / 255, blue: 168 / 255, alpha: 1)
    }

    /// The control has keyboard focus in the key window (directly, or through its field editor).
    static func hasFocus(_ view: NSView) -> Bool {
        guard let window = view.window, window.isKeyWindow, view.focusRingType != .none else { return false }
        let responder = window.firstResponder
        return responder === view || ((responder as? NSText)?.delegate as? NSView) === view
    }

    /// The border of a control's box: the accent colour while it has focus, one sharp line instead of a halo.
    static func border(focused: Bool) -> NSColor { focused ? AppWindows.accent : border }

    /// A filled box with a one-pixel border.
    static func drawBox(_ rect: NSRect, fill: NSColor, border: NSColor = border) {
        fill.setFill()
        rect.fill()
        border.setStroke()
        let outline = NSBezierPath(rect: rect.insetBy(dx: 0.5, dy: 0.5))
        outline.lineWidth = 1
        outline.stroke()
    }

    /// A flat square checkbox: an outlined box, filled with the accent colour and a white tick (or dash) when on.
    static func drawCheckbox(in frame: NSRect, state: NSControl.StateValue, enabled: Bool, pressed: Bool, focused: Bool, flipped: Bool) {
        let box = squareMark(in: frame)
        let on = state != .off
        let (fill, edge) = markColours(on: on, enabled: enabled, pressed: pressed, focused: focused)
        drawBox(box, fill: fill, border: edge)
        if on {
            let mark = NSBezierPath()
            if state == .mixed {
                mark.move(to: NSPoint(x: box.minX + 3.5, y: box.midY))
                mark.line(to: NSPoint(x: box.maxX - 3.5, y: box.midY))
            } else {
                let down: CGFloat = flipped ? 1 : -1   // towards the bottom of the box
                mark.move(to: NSPoint(x: box.minX + 3, y: box.midY))
                mark.line(to: NSPoint(x: box.minX + box.width * 0.42, y: box.midY + down * box.height * 0.25))
                mark.line(to: NSPoint(x: box.maxX - 3, y: box.midY - down * box.height * 0.25))
            }
            mark.lineWidth = 1.6
            mark.lineCapStyle = .square
            mark.lineJoinStyle = .miter
            NSColor.white.setStroke()
            mark.stroke()
        }
    }

    /// A checkbox's or radio button's fill and border: the accent colour when on; grey when it can't be
    /// used (on: a grey box, off: a faint outline), never a faded accent.
    static func markColours(on: Bool, enabled: Bool, pressed: Bool, focused: Bool) -> (fill: NSColor, border: NSColor) {
        guard enabled else { return disabledMarkColours(on: on) }
        let base = on ? AppWindows.accent : AppWindows.Palette.card
        let fill = pressed ? darkened(base, by: 0.15) : base
        let edge = on ? darkened(AppWindows.accent, by: focused ? 0.45 : 0.2) : border(focused: focused)
        return (fill, edge)
    }

    /// A mark that can't be used: on, a grey box; off, a faint outline.
    static func disabledMarkColours(on: Bool) -> (fill: NSColor, border: NSColor) {
        let grey = AppWindows.Palette.isDark ? NSColor(white: 0.42, alpha: 1) : NSColor(white: 0.74, alpha: 1)
        return on ? (grey, grey) : (AppWindows.Palette.panel, border.withAlphaComponent(0.6))
    }

    /// `colour` mixed with `fraction` of black (itself if it can't be mixed).
    static func darkened(_ colour: NSColor, by fraction: CGFloat) -> NSColor {
        colour.blended(withFraction: fraction, of: .black) ?? colour
    }

    /// A flat radio button: an outlined circle, a white dot in an accent circle when on.
    static func drawRadio(in frame: NSRect, on: Bool, enabled: Bool, pressed: Bool, focused: Bool) {
        let box = squareMark(in: frame)
        let (fill, edge) = markColours(on: on, enabled: enabled, pressed: pressed, focused: focused)
        let circle = NSBezierPath(ovalIn: box.insetBy(dx: 0.5, dy: 0.5))
        fill.setFill()
        circle.fill()
        edge.setStroke()
        circle.lineWidth = 1
        circle.stroke()
        if on {
            NSColor.white.setFill()
            NSBezierPath(ovalIn: box.insetBy(dx: box.width * 0.32, dy: box.height * 0.32)).fill()
        }
    }

    /// The 14-point square a checkbox or radio mark sits in, centred in AppKit's image frame on whole pixels.
    static func squareMark(in frame: NSRect) -> NSRect {
        let side = min(14, frame.width, frame.height)
        return NSRect(x: (frame.midX - side / 2).rounded(), y: (frame.midY - side / 2).rounded(), width: side, height: side)
    }

    /// A template image filled with one colour (no longer a template, so it is drawn as is).
    static func tinted(_ image: NSImage, _ colour: NSColor) -> NSImage {
        let out = NSImage(size: image.size, flipped: false) { rect in
            image.draw(in: rect)
            colour.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        out.isTemplate = false
        return out
    }

    /// Where to draw `image` so that its alignment rect (the visible glyph of a symbol) is centred in
    /// `box`, on whole points.
    static func centred(_ image: NSImage, in box: NSRect, flipped: Bool) -> NSRect {
        let size = image.size
        let glyph = image.alignmentRect.isEmpty ? NSRect(origin: .zero, size: size) : image.alignmentRect
        let x = (box.midX - glyph.midX).rounded()
        // The alignment rect is in the image's own (unflipped) coordinates.
        let glyphMidFromTop = size.height - glyph.midY
        let y = flipped ? (box.midY - glyphMidFromTop).rounded() : (box.midY - glyph.midY).rounded()
        return NSRect(x: x, y: y, width: size.width, height: size.height)
    }

    /// A small chevron pointing up or down, centred on `center`.
    static func drawChevron(at center: NSPoint, up: Bool, color: NSColor = .secondaryLabelColor, flipped: Bool) {
        let tipUp = up != flipped   // in flipped views y grows downwards
        let dy: CGFloat = tipUp ? 2 : -2
        let path = NSBezierPath()
        path.move(to: NSPoint(x: center.x - 3.5, y: center.y - dy))
        path.line(to: NSPoint(x: center.x, y: center.y + dy))
        path.line(to: NSPoint(x: center.x + 3.5, y: center.y - dy))
        path.lineWidth = 1.5
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        color.setStroke()
        path.stroke()
    }
}

/// Push buttons (and every other bordered, non-round button) as a square box: always white, grey when
/// pressed (a push-on/push-off toggle: white while on, grey while off). There are no coloured buttons:
/// the default button (Return) is the same white box with an accent outline (its `bezelColor` when set, as in the Options accent preview) and a normal title.
final class SquareButtonCell: NSButtonCell {
    /// Drawn as the active button without being one (the Options accent preview, the gallery).
    var showsAsActive = false

    /// The active button's outline (`ActiveButton`): accent, grey while disabled; nil for every
    /// other button, which keeps the plain border.
    func activeOutline(in view: NSView) -> NSColor? {
        guard let button = view as? NSButton, !isToggle, showsAsActive || ActiveButton.isActive(button) else { return nil }
        return isEnabled ? button.bezelColor ?? AppWindows.accent : NSColor.secondaryLabelColor
    }

    /// Whether the focus gets the accent line: toggles always, a push button only where no button is active.
    func showsFocusOutline(in view: NSView) -> Bool {
        guard SquareControls.hasFocus(view) else { return false }
        guard !isToggle, let window = view.window else { return true }
        return ActiveButton.active(in: window) == nil
    }

    /// A click on a dialog's push button makes it the active button (Return then presses it again).
    override func startTracking(at startPoint: NSPoint, in controlView: NSView) -> Bool {
        if let button = controlView as? NSButton, let window = button.window, !isToggle,
           ActiveButton.mainAction(in: window.contentView ?? button) != nil {
            ActiveButton.setActive(button)
        }
        return super.startTracking(at: startPoint, in: controlView)
    }

    override func drawBezel(withFrame frame: NSRect, in view: NSView) {
        guard SquareControls.isSquared(bezelStyle) else { return super.drawBezel(withFrame: frame, in: view) }
        let pressedOrOn = isHighlighted || (state == .on && showsStateBy.contains(.changeBackgroundCellMask))
        // Toggle pills show a box only while pressed or on.
        if bezelStyle == .recessed && !pressedOrOn { return }
        let rect = SquareControls.bezelRect(frame, in: view)
        let fill = boxFill(pressedOrOn: pressedOrOn)
        // One crisp line: accent on the active button (the one Return presses), the plain border elsewhere.
        // Focus alone never outlines a push button, so two buttons are never outlined at once; only
        // toggles, and buttons of a window with no active button at all, show the focus.
        let outline = activeOutline(in: view) ?? SquareControls.border(focused: showsFocusOutline(in: view))
        SquareControls.drawBox(rect, fill: fill, border: outline)
    }

    /// The box's fill: grey while pressed (or on), white otherwise. A push-on/push-off toggle (the
    /// Synchronize filters) is white while on and grey while off, so an active filter reads as lit,
    /// not as greyed out; it still goes grey while pressed.
    func boxFill(pressedOrOn: Bool) -> NSColor {
        let showsState = showsStateBy.contains(.changeBackgroundCellMask) && bezelStyle != .recessed
        let grey = showsState ? (isHighlighted || state != .on) : pressedOrOn
        return grey ? AppWindows.Palette.panel : AppWindows.Palette.card
    }

    /// A bordered button whose bezel we draw as a square box.
    var drawsSquareBox: Bool { isBordered && SquareControls.isSquared(bezelStyle) }

    /// Checkboxes and radio buttons: flat, drawn in place of AppKit's glossy images.
    override func drawImage(_ image: NSImage, withFrame imageFrame: NSRect, in view: NSView) {
        let frame = markFrame(imageFrame, in: view)
        switch accessibilityRole() {
        case .checkBox?: SquareControls.drawCheckbox(in: frame, state: state, enabled: isEnabled, pressed: isHighlighted,
                                                     focused: SquareControls.hasFocus(view), flipped: view.isFlipped)
        case .radioButton?: SquareControls.drawRadio(in: frame, on: state == .on, enabled: isEnabled, pressed: isHighlighted,
                                                     focused: SquareControls.hasFocus(view))
        default:
            // Icons (template images) are tinted for the box we draw: AppKit tints them for its own bezel,
            // white for some styles, which vanishes on the light box.
            // A disabled button hands us AppKit's dimmed copy, which is no longer a template: tint the
            // button's own icon instead, or the copy lands where AppKit's taller bezel wants it (clipped).
            let source = Self.templateSource(given: image, own: self.image)
            guard source.isTemplate, drawsSquareBox else {
                return super.drawImage(image, withFrame: imageFrame, in: view)
            }
            let tinted = SquareControls.tinted(source, labelColour)
            guard imagePosition == .imageOnly else { return super.drawImage(tinted, withFrame: imageFrame, in: view) }
            // An icon alone: its drawn part (the alignment rect, not the symbol's padding) in the box's middle.
            let rect = SquareControls.centred(source, in: SquareControls.bezelRect(view.bounds, in: view), flipped: view.isFlipped)
            tinted.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }

    override func drawTitle(_ title: NSAttributedString, withFrame frame: NSRect, in view: NSView) -> NSRect {
        if isToggle {
            // AppKit draws a checkbox's or radio button's title a point below its own baseline: up one, so
            // it lines up with labels and fields beside it.
            return super.drawTitle(title, withFrame: frame.offsetBy(dx: 0, dy: view.isFlipped ? -1 : 1), in: view)
        }
        if drawsSquareBox, title.string.count == 1 {
            return drawGlyph(title, in: view)
        }
        guard drawsSquareBox, titleIsAppKitWhite(in: view) else {
            return super.drawTitle(title, withFrame: frame, in: view)
        }
        let plain = NSMutableAttributedString(attributedString: title)
        plain.addAttribute(.foregroundColor, value: labelColour, range: NSRange(location: 0, length: plain.length))
        return super.drawTitle(plain, withFrame: frame, in: view)
    }

    /// AppKit draws the Return button's title, an "on" push-on/push-off button's, and (in the key window)
    /// a button's with a `bezelColor`, white (for its coloured bezel): on our light box it is the usual
    /// label colour. A colour the button set itself stays.
    func titleIsAppKitWhite(in view: NSView) -> Bool {
        let button = view as? NSButton
        return button?.keyEquivalent == "\r" || ((state == .on || button?.bezelColor != nil) && !hasOwnTitleColour)
    }

    /// The usual label colour, dimmed while the button can't be used.
    var labelColour: NSColor { isEnabled ? .labelColor : .tertiaryLabelColor }

    /// A one-glyph title (→ = ≠ ←): its ink, not its line of text, in the middle of the box, across and
    /// down. AppKit centres the line, and "=" and "≠" sit on the maths axis, lower in the line than the
    /// arrows: centred by their line, the glyphs sat a point or two off, each by another amount.
    func drawGlyph(_ title: NSAttributedString, in view: NSView) -> NSRect {
        let glyph = NSMutableAttributedString(attributedString: title)
        let whole = NSRange(location: 0, length: glyph.length)
        glyph.removeAttribute(.baselineOffset, range: whole)
        if !hasOwnTitleColour || !isEnabled {
            glyph.addAttribute(.foregroundColor, value: labelColour, range: whole)
        }
        let ink = CTLineGetBoundsWithOptions(CTLineCreateWithAttributedString(glyph), .useGlyphPathBounds)
        let box = SquareControls.bezelRect(view.bounds, in: view)
        // Drawn from its baseline: the ink's middle on the box's middle.
        let baseline = NSPoint(x: box.midX - ink.midX, y: view.isFlipped ? box.midY + ink.midY : box.midY - ink.midY)
        glyph.draw(with: NSRect(origin: baseline, size: .zero), options: [])
        return NSRect(x: baseline.x + ink.minX, y: box.midY - ink.height / 2, width: ink.width, height: ink.height)
    }

    /// The button's attributed title names its own colour (the green → / red ≠ toggles); AppKit's
    /// default title colours don't count.
    var hasOwnTitleColour: Bool {
        let own = attributedTitle
        guard own.length > 0, let colour = own.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor else { return false }
        return ![NSColor.controlTextColor, .labelColor, .textColor, .alternateSelectedControlTextColor, .disabledControlTextColor].contains(colour)
    }

    /// The image to tint: the one AppKit passed when it is a template, else the button's own template icon.
    static func templateSource(given: NSImage, own: NSImage?) -> NSImage {
        if given.isTemplate { return given }
        if let own = own, own.isTemplate { return own }
        return given
    }

    /// AppKit's image frame moved so the mark is centred on the title's capital letters (AppKit's own
    /// image sits higher, level with the ascenders).
    func markFrame(_ imageFrame: NSRect, in view: NSView) -> NSRect {
        guard !title.isEmpty, let font = font else { return imageFrame }
        let titleBox = titleRect(forBounds: view.bounds)
        // The title is centred in its box: the capitals' middle is this far below the box's middle.
        let textHeight = ceil(attributedTitle.size().height)
        let below = font.ascender - font.capHeight / 2 - textHeight / 2
        // (the title itself is drawn a point higher: see drawTitle)
        let middle = (titleBox.midY + (view.isFlipped ? below - 1 : 1 - below)).rounded()
        var frame = imageFrame
        frame.origin.y = middle - frame.height / 2
        return frame
    }

    /// A checkbox or radio button, drawn flat by `drawImage`.
    /// (Push-on/push-off buttons are checkboxes to accessibility, but look like buttons: not these.)
    var isToggle: Bool {
        [.checkBox, .radioButton].contains(accessibilityRole())
            && highlightsBy == .contentsCellMask && showsStateBy == .contentsCellMask
    }

    override func drawFocusRingMask(withFrame frame: NSRect, in view: NSView) {
        guard isToggle || (isBordered && SquareControls.isSquared(bezelStyle)) else { return super.drawFocusRingMask(withFrame: frame, in: view) }
        // No halo: the box's border turns the accent colour instead.
    }

    override func focusRingMaskBounds(forFrame frame: NSRect, in view: NSView) -> NSRect {
        if isToggle { return super.focusRingMaskBounds(forFrame: frame, in: view) }
        guard isBordered, SquareControls.isSquared(bezelStyle) else { return super.focusRingMaskBounds(forFrame: frame, in: view) }
        return SquareControls.bezelRect(frame, in: view)
    }
}

/// Pop-up buttons as a square box with the up/down chevrons (one down chevron for pull-downs).
/// Select boxes and pull-downs alike open our own square menu (`HeldMenu`) under themselves, never
/// AppKit's rounded one.
final class SquarePopUpButtonCell: NSPopUpButtonCell {
    override func trackMouse(with event: NSEvent, in cellFrame: NSRect, of controlView: NSView, untilMouseUp flag: Bool) -> Bool {
        guard isEnabled else { return super.trackMouse(with: event, in: cellFrame, of: controlView, untilMouseUp: flag) }
        showOwnMenu(in: cellFrame, of: controlView)
        return true
    }

    override func performClick(withFrame frame: NSRect, in controlView: NSView) {
        guard isEnabled else { return super.performClick(withFrame: frame, in: controlView) }
        showOwnMenu(in: frame, of: controlView)
    }

    /// Opens the menu; the item picked becomes the value and the action is sent, as AppKit's would.
    /// A pull-down's first item is its title, so its menu starts at the second.
    func showOwnMenu(in frame: NSRect, of controlView: NSView) {
        guard let menu = menu else { return }
        let shown = pullsDown ? Self.withoutTitleItem(menu) : menu
        let current = pullsDown ? nil : selectedItem
        guard let picked = Modal.popUpSelect(shown, under: SquareControls.bezelRect(frame, in: controlView), in: controlView, selected: current)
        else { return }
        choose(pullsDown ? menu.item(at: shown.index(of: picked) + 1) ?? picked : picked, in: controlView)
    }

    /// The item picked becomes the value; a pull-down's item sends its own action, then the control its.
    func choose(_ item: NSMenuItem, in controlView: NSView) {
        select(item)
        if pullsDown, let action = item.action { NSApp.sendAction(action, to: item.target, from: item) }
        guard let control = controlView as? NSControl else { return }
        control.sendAction(control.action, to: control.target)
    }

    /// A copy of a pull-down's menu without its title item.
    static func withoutTitleItem(_ menu: NSMenu) -> NSMenu {
        let copy = NSMenu(title: menu.title)
        copy.autoenablesItems = false
        for item in menu.items.dropFirst() { copy.addItem(item.copy() as! NSMenuItem) }
        return copy
    }

    override func drawBezel(withFrame frame: NSRect, in view: NSView) {
        guard isBordered, SquareControls.isSquared(bezelStyle) else { return super.drawBezel(withFrame: frame, in: view) }
        let rect = SquareControls.bezelRect(frame, in: view)
        SquareControls.drawBox(rect, fill: isHighlighted ? AppWindows.Palette.panel : AppWindows.Palette.card,
                               border: SquareControls.border(focused: SquareControls.hasFocus(view)))
        drawChevrons(at: NSPoint(x: rect.maxX - 11, y: rect.midY), colour: isEnabled ? .secondaryLabelColor : .tertiaryLabelColor,
                     flipped: view.isFlipped)
    }

    /// One down chevron for a pull-down, up and down chevrons for a select box, around `center`.
    func drawChevrons(at center: NSPoint, colour: NSColor, flipped: Bool) {
        if pullsDown {
            SquareControls.drawChevron(at: center, up: false, color: colour, flipped: flipped)
        } else {
            SquareControls.drawChevron(at: NSPoint(x: center.x, y: center.y + (flipped ? -3 : 3)), up: true, color: colour, flipped: flipped)
            SquareControls.drawChevron(at: NSPoint(x: center.x, y: center.y + (flipped ? 3 : -3)), up: false, color: colour, flipped: flipped)
        }
    }

    override func drawFocusRingMask(withFrame frame: NSRect, in view: NSView) {
        guard isBordered, SquareControls.isSquared(bezelStyle) else { return super.drawFocusRingMask(withFrame: frame, in: view) }
        // No halo: the box's border turns the accent colour instead.
    }

    override func focusRingMaskBounds(forFrame frame: NSRect, in view: NSView) -> NSRect {
        guard isBordered, SquareControls.isSquared(bezelStyle) else { return super.focusRingMaskBounds(forFrame: frame, in: view) }
        return SquareControls.bezelRect(frame, in: view)
    }
}

/// Combo boxes as a square text box with a square arrow box on the right; the arrow opens our own
/// list (`ComboList`), not AppKit's rounded one.
final class SquareComboBoxCell: NSComboBoxCell {
    /// The arrow box at the right end of the field.
    func arrowRect(in frame: NSRect, of view: NSView) -> NSRect {
        let rect = SquareControls.bezelRect(frame, in: view)
        return NSRect(x: rect.maxX - rect.height, y: rect.minY, width: rect.height, height: rect.height)
    }

    override func trackMouse(with event: NSEvent, in cellFrame: NSRect, of controlView: NSView, untilMouseUp flag: Bool) -> Bool {
        let point = controlView.convert(event.locationInWindow, from: nil)
        guard isEnabled, let combo = controlView as? NSComboBox, !combo.usesDataSource,
              arrowRect(in: cellFrame, of: controlView).contains(point)
        else { return super.trackMouse(with: event, in: cellFrame, of: controlView, untilMouseUp: flag) }
        if ComboList.current?.combo === combo { ComboList.current?.close() } else { ComboList.open(for: combo) }
        return true
    }

    override func draw(withFrame frame: NSRect, in view: NSView) {
        guard isBezeled || isBordered else { return super.draw(withFrame: frame, in: view) }
        let rect = SquareControls.bezelRect(frame, in: view)
        SquareControls.drawBox(rect, fill: AppWindows.Palette.card, border: SquareControls.border(focused: SquareControls.hasFocus(view)))
        let arrow = NSRect(x: rect.maxX - rect.height, y: rect.minY, width: rect.height, height: rect.height)
        SquareControls.drawBox(arrow, fill: AppWindows.Palette.panel)
        SquareControls.drawChevron(at: NSPoint(x: arrow.midX, y: arrow.midY), up: false,
                                   color: isEnabled ? .secondaryLabelColor : .tertiaryLabelColor, flipped: view.isFlipped)
        drawInterior(withFrame: frame, in: view)
    }

    override func drawFocusRingMask(withFrame frame: NSRect, in view: NSView) {
        guard !(isBezeled || isBordered) else { return }   // no halo: the border turns the accent colour
        SquareControls.bezelRect(frame, in: view).fill()
    }

    override func focusRingMaskBounds(forFrame frame: NSRect, in view: NSView) -> NSRect {
        SquareControls.bezelRect(frame, in: view)
    }
}

/// Square-bezel text fields draw the same one-pixel border as the other square controls, and show
/// focus as that border in the accent colour instead of AppKit's soft, wide focus halo.
/// Labels, rounded fields and fields with no focus ring keep AppKit's drawing.
class SquareTextFieldCell: NSTextFieldCell {
    override func draw(withFrame frame: NSRect, in view: NSView) {
        if !drawSquareField(withFrame: frame, in: view) { super.draw(withFrame: frame, in: view) }
    }

    /// An empty mask: no halo. The mask bounds stay the field, so gaining or losing focus still redraws it.
    override func drawFocusRingMask(withFrame frame: NSRect, in view: NSView) {
        guard drawsSharpFocus(in: view) else { return super.drawFocusRingMask(withFrame: frame, in: view) }
    }
}

/// Search fields as the other text fields: the same white box and one-pixel border (AppKit's square
/// search field is a grey bezel), the accent colour while typing; the magnifier and the clear button stay.
final class SquareSearchFieldCell: NSSearchFieldCell {
    override func draw(withFrame frame: NSRect, in view: NSView) {
        guard isBezeled else { return super.draw(withFrame: frame, in: view) }
        let editing = drawsSharpFocus(in: view) && isEditing(in: view)
        SquareControls.drawBox(SquareControls.bezelRect(frame, in: view), fill: .textBackgroundColor,
                               border: editing ? AppWindows.accent : SquareControls.border)
        drawInterior(withFrame: frame, in: view)
    }

    /// No halo: the border shows focus.
    override func drawFocusRingMask(withFrame frame: NSRect, in view: NSView) {
        guard drawsSharpFocus(in: view) else { return super.drawFocusRingMask(withFrame: frame, in: view) }
    }
}

/// Steppers as two square buttons, one above the other, with a chevron each: the controls' box and
/// one-pixel border instead of AppKit's rounded pill.
final class SquareStepperCell: NSStepperCell {
    /// The half shown held down whatever the mouse does (the controls showcase): up (true) or down (false).
    var shownPressed: Bool?

    /// The half held down now: up (true), down (false), or none (nil). While the stepper tracks, the
    /// half under the mouse.
    func pressedHalf(in view: NSView, middle: CGFloat) -> Bool? {
        if let shown = shownPressed { return shown }
        guard isHighlighted, isEnabled, let window = view.window else { return nil }
        let point = view.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        return view.isFlipped ? point.y < middle : point.y > middle
    }

    override func draw(withFrame frame: NSRect, in view: NSView) {
        let box = Self.box(in: frame, insets: view.alignmentRectInsets, flipped: view.isFlipped)
        SquareControls.drawBox(box, fill: AppWindows.Palette.card)
        let middle = view.isFlipped ? box.minY + (box.height / 2).rounded() : box.maxY - (box.height / 2).rounded()
        if let up = pressedHalf(in: view, middle: middle) {
            Self.fillHeldHalf(up: up, of: box, middle: middle, flipped: view.isFlipped)
        }
        SquareControls.border.setFill()
        NSRect(x: box.minX, y: middle, width: box.width, height: 1).fill()
        let colour: NSColor = isEnabled ? .secondaryLabelColor : .tertiaryLabelColor
        let upper = view.isFlipped ? (box.minY + middle) / 2 : (box.maxY + middle) / 2 + 0.5
        let lower = view.isFlipped ? (middle + box.maxY) / 2 + 0.5 : (box.minY + middle) / 2
        SquareControls.drawChevron(at: NSPoint(x: box.midX, y: upper), up: true, color: colour, flipped: view.isFlipped)
        SquareControls.drawChevron(at: NSPoint(x: box.midX, y: lower), up: false, color: colour, flipped: view.isFlipped)
    }

    /// The held half (up or down) of `box`: the pressed buttons' grey, inside the border.
    static func fillHeldHalf(up: Bool, of box: NSRect, middle: CGFloat, flipped: Bool) {
        let inner = box.insetBy(dx: 1, dy: 1)
        let upperHalf = flipped ? NSRect(x: inner.minX, y: inner.minY, width: inner.width, height: middle - inner.minY)
                                : NSRect(x: inner.minX, y: middle, width: inner.width, height: inner.maxY - middle)
        let lowerHalf = flipped ? NSRect(x: inner.minX, y: middle, width: inner.width, height: inner.maxY - middle)
                                : NSRect(x: inner.minX, y: inner.minY, width: inner.width, height: middle - inner.minY)
        AppWindows.Palette.panel.setFill()
        (up ? upperHalf : lowerHalf).fill()
    }

    /// The box: as tall as a text field (`boxHeight`), 15 points wide, at the left edge of the stepper's
    /// alignment rect (against its field, `NumberField`) and in the middle of that rect, on whole points.
    /// The alignment rect, not the frame: AppKit pads the frame more below than above, and the box,
    /// centred on the frame, sat a point higher than the field beside it.
    static func box(in frame: NSRect, insets: NSEdgeInsets = NSEdgeInsetsZero, flipped: Bool = false) -> NSRect {
        let aligned = NSRect(x: frame.minX + insets.left, y: frame.minY + (flipped ? insets.top : insets.bottom),
                             width: frame.width - insets.left - insets.right, height: frame.height - insets.top - insets.bottom)
        let height = min(aligned.height, SquareControls.boxHeight), width = min(frame.width - insets.left, 15)
        return NSRect(x: aligned.minX.rounded(), y: (aligned.midY - height / 2).rounded(), width: width, height: height)
    }
}

/// Password fields look exactly like the other text fields. AppKit draws an `NSSecureTextField`
/// itself (never through its cell or `draw(_:)`, and refuses another cell class), so the styling pass
/// adopts each one (`AppWindows.squareCorners`): AppKit draws the background and the text in a square
/// bezel, and the one-pixel border is the view's layer border over it, the accent colour while typing.
/// The border follows focus and appearance through overrides on the class itself (installed by
/// `SquareControls.install`), not a subclass: stack views observe their views, and changing an
/// observed object's class breaks the observing.
enum SquareSecureTextField {
    private static var adoptedKey = 0
    private static var installed = false

    static func isAdopted(_ field: NSSecureTextField) -> Bool {
        objc_getAssociatedObject(field, &adoptedKey) != nil
    }

    /// Draws `field` as a square field from now on.
    static func adopt(_ field: NSSecureTextField) {
        guard !isAdopted(field), field.isBezeled else { return }
        objc_setAssociatedObject(field, &adoptedKey, true, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        // Bordered, not bezeled: the text sits where a text field's does, and AppKit draws no bezel of
        // its own (in dark mode its square bezel lightens the fill); the layer border covers its line.
        field.isBezeled = false
        field.isBordered = true
        field.invalidateIntrinsicContentSize()
        field.drawsBackground = true
        field.backgroundColor = .textBackgroundColor   // the other fields' fill
        field.focusRingType = .none   // no halo: the border shows focus
        field.wantsLayer = true
        refreshBorder(field)
    }

    /// The border: the accent colour while typing, else the controls' grey.
    static func refreshBorder(_ field: NSSecureTextField) {
        guard isAdopted(field) else { return }
        let typing = field.currentEditor() != nil
        field.effectiveAppearance.performAsCurrentDrawingAppearance {
            field.layer?.borderColor = SquareControls.border(focused: typing).cgColor
        }
        field.layer?.borderWidth = 1
    }

    /// Refreshes the border on focus, at the end of typing and on an appearance change.
    static func install() {
        guard !installed else { return }
        installed = true
        let cls: AnyClass = NSSecureTextField.self
        let become = #selector(NSResponder.becomeFirstResponder)
        if let method = class_getInstanceMethod(cls, become) {
            typealias Fn = @convention(c) (AnyObject, Selector) -> Bool
            let original = unsafeBitCast(method_getImplementation(method), to: Fn.self)
            let block: @convention(block) (AnyObject) -> Bool = { object in
                let became = original(object, become)
                if let field = object as? NSSecureTextField { refreshBorder(field) }
                return became
            }
            class_replaceMethod(cls, become, imp_implementationWithBlock(block), method_getTypeEncoding(method))
        }
        let ended = #selector(NSTextField.textDidEndEditing(_:))
        if let method = class_getInstanceMethod(cls, ended) {
            typealias Fn = @convention(c) (AnyObject, Selector, Notification) -> Void
            let original = unsafeBitCast(method_getImplementation(method), to: Fn.self)
            let block: @convention(block) (AnyObject, Notification) -> Void = { object, note in
                original(object, ended, note)
                if let field = object as? NSSecureTextField { refreshBorder(field) }
            }
            class_replaceMethod(cls, ended, imp_implementationWithBlock(block), method_getTypeEncoding(method))
        }
        let appearance = #selector(NSView.viewDidChangeEffectiveAppearance)
        if let method = class_getInstanceMethod(cls, appearance) {
            typealias Fn = @convention(c) (AnyObject, Selector) -> Void
            let original = unsafeBitCast(method_getImplementation(method), to: Fn.self)
            let block: @convention(block) (AnyObject) -> Void = { object in
                original(object, appearance)
                if let field = object as? NSSecureTextField { refreshBorder(field) }
            }
            class_replaceMethod(cls, appearance, imp_implementationWithBlock(block), method_getTypeEncoding(method))
        }
        // The text where a text field's is: a bordered field draws it a point higher than a bezeled one
        // (while typing, the field editor is already in the right place).
        let cellClass: AnyClass = NSSecureTextFieldCell.self
        let interior = #selector(NSCell.drawInterior(withFrame:in:))
        if let method = class_getInstanceMethod(cellClass, interior) {
            typealias Fn = @convention(c) (AnyObject, Selector, NSRect, NSView) -> Void
            let original = unsafeBitCast(method_getImplementation(method), to: Fn.self)
            let block: @convention(block) (AnyObject, NSRect, NSView) -> Void = { object, frame, view in
                guard let field = view as? NSSecureTextField, isAdopted(field) else { return original(object, interior, frame, view) }
                original(object, interior, frame.offsetBy(dx: 0, dy: view.isFlipped ? 1 : -1), view)
            }
            class_replaceMethod(cellClass, interior, imp_implementationWithBlock(block), method_getTypeEncoding(method))
        }
        // Its baseline as a text field's (where the text is now drawn).
        let baseline = #selector(getter: NSView.firstBaselineOffsetFromTop)
        if let method = class_getInstanceMethod(cls, baseline) {
            typealias Fn = @convention(c) (AnyObject, Selector) -> CGFloat
            let original = unsafeBitCast(method_getImplementation(method), to: Fn.self)
            let block: @convention(block) (AnyObject) -> CGFloat = { object in
                guard let field = object as? NSSecureTextField, isAdopted(field) else { return original(object, baseline) }
                return SquareControls.fieldBaseline(for: field.font)
            }
            class_replaceMethod(cls, baseline, imp_implementationWithBlock(block), method_getTypeEncoding(method))
        }
        // As tall as a text field (a bordered field is a point shorter than a bezeled one).
        let size = #selector(getter: NSView.intrinsicContentSize)
        if let method = class_getInstanceMethod(cls, size) {
            typealias Fn = @convention(c) (AnyObject, Selector) -> NSSize
            let original = unsafeBitCast(method_getImplementation(method), to: Fn.self)
            let block: @convention(block) (AnyObject) -> NSSize = { object in
                var natural = original(object, size)
                if let field = object as? NSSecureTextField, isAdopted(field) { natural.height = SquareControls.boxHeight }
                return natural
            }
            class_replaceMethod(cls, size, imp_implementationWithBlock(block), method_getTypeEncoding(method))
        }
    }
}

extension NSTextFieldCell {
    /// Has a border and shows focus: the system halo is replaced by the accent line.
    func drawsSharpFocus(in view: NSView) -> Bool {
        (isBezeled || isBordered) && view.focusRingType != .none
    }

    /// The field is being typed in (its field editor is active).
    func isEditing(in view: NSView) -> Bool {
        (view as? NSControl)?.currentEditor() != nil
    }

    /// A square-bezel or bordered field: the same one-pixel border as buttons and pop-ups, the accent
    /// colour while typing. False (nothing drawn) for labels and rounded fields: AppKit draws those.
    func drawSquareField(withFrame frame: NSRect, in view: NSView) -> Bool {
        guard isBezeled ? bezelStyle == .squareBezel : isBordered else { return false }
        let editing = drawsSharpFocus(in: view) && isEditing(in: view)
        SquareControls.drawBox(SquareControls.bezelRect(frame, in: view),
                               fill: drawsBackground ? (backgroundColor ?? .textBackgroundColor) : .clear,
                               border: editing ? AppWindows.accent : SquareControls.border)
        drawInterior(withFrame: frame, in: view)
        return true
    }
}

/// Segmented controls (the styling pass makes them all `.smallSquare`) in the theme: square segments
/// with one-pixel dividers, the selected one filled with the accent colour and a white label, the
/// others white; the border shows focus. AppKit still lays the segments out and tracks the mouse.
final class SquareSegmentedCell: NSSegmentedCell {
    /// Each segment's content frame, as AppKit lays it out (collected before drawing).
    private var contentFrames: [Int: NSRect] = [:]
    private var collecting = false

    override func draw(withFrame frame: NSRect, in view: NSView) {
        guard segmentStyle == .smallSquare, segmentCount > 0 else { return super.draw(withFrame: frame, in: view) }
        collecting = true
        contentFrames = [:]
        drawInterior(withFrame: frame, in: view)   // AppKit hands each segment's frame to drawSegment
        collecting = false
        let box = SquareControls.bezelRect(frame, in: view)
        let rects = segmentRects(in: box)
        AppWindows.Palette.card.setFill()
        box.fill()
        for (i, rect) in rects.enumerated() { drawSegmentBox(i, in: rect, view: view) }
        SquareControls.border.setFill()
        for rect in rects.dropFirst() { NSRect(x: rect.minX, y: box.minY, width: 1, height: box.height).fill() }
        SquareControls.border(focused: SquareControls.hasFocus(view)).setStroke()
        let outline = NSBezierPath(rect: box.insetBy(dx: 0.5, dy: 0.5))
        outline.lineWidth = 1
        outline.stroke()
    }

    override func drawSegment(_ segment: Int, inFrame frame: NSRect, with view: NSView) {
        if collecting { contentFrames[segment] = frame } else { super.drawSegment(segment, inFrame: frame, with: view) }
    }

    /// The segments' boxes: they meet halfway between AppKit's content frames and fill the control.
    func segmentRects(in box: NSRect) -> [NSRect] {
        let count = segmentCount
        let frames = (0..<count).map { contentFrames[$0] ?? NSRect(x: box.minX + box.width * CGFloat($0) / CGFloat(count), y: box.minY,
                                                                   width: box.width / CGFloat(count), height: box.height) }
        return (0..<count).map { i in
            let left = i == 0 ? box.minX : ((frames[i - 1].maxX + frames[i].minX) / 2).rounded()
            let right = i == count - 1 ? box.maxX : ((frames[i].maxX + frames[i + 1].minX) / 2).rounded()
            return NSRect(x: left, y: box.minY, width: max(0, right - left), height: box.height)
        }
    }

    private func drawSegmentBox(_ i: Int, in rect: NSRect, view: NSView) {
        let enabled = isEnabled && isEnabled(forSegment: i)
        let selected = isSelected(forSegment: i)
        if selected {
            (enabled ? AppWindows.accent : SquareControls.markColours(on: true, enabled: false, pressed: false, focused: false).fill).setFill()
            rect.fill()
        }
        let colour = Self.segmentColour(selected: selected, enabled: enabled)
        if let label = label(forSegment: i), !label.isEmpty {
            drawSegmentLabel(label, in: rect, colour: colour, flipped: view.isFlipped)
        } else if let image = image(forSegment: i) {
            Self.drawSegmentImage(image, in: rect, colour: colour, enabled: enabled)
        }
    }

    /// A segment's text and template icon colour: white on the accent, dimmed while it can't be used.
    static func segmentColour(selected: Bool, enabled: Bool) -> NSColor {
        selected ? .white : (enabled ? .labelColor : .tertiaryLabelColor)
    }

    /// A segment's label, as far below the box's top as a text field's text, whatever the control's frame.
    func drawSegmentLabel(_ label: String, in rect: NSRect, colour: NSColor, flipped: Bool) {
        let font = self.font ?? .systemFont(ofSize: NSFont.systemFontSize)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: colour]
        let size = (label as NSString).size(withAttributes: attrs)
        let fromTop = SquareControls.fieldBaseline(for: font)
        let toBaseline = NSLayoutManager().defaultBaselineOffset(for: font)   // line top to baseline
        let lineHeight = NSLayoutManager().defaultLineHeight(for: font)
        let y = flipped ? rect.minY + fromTop - toBaseline : rect.maxY - fromTop - (lineHeight - toBaseline)
        (label as NSString).draw(at: NSPoint(x: (rect.midX - size.width / 2).rounded(), y: y.rounded()), withAttributes: attrs)
    }

    /// A segment's icon in the middle of its box: template icons tinted, faded while it can't be used.
    static func drawSegmentImage(_ image: NSImage, in rect: NSRect, colour: NSColor, enabled: Bool) {
        let size = image.size
        let target = NSRect(x: (rect.midX - size.width / 2).rounded(), y: (rect.midY - size.height / 2).rounded(), width: size.width, height: size.height)
        let drawn = image.isTemplate ? SquareControls.tinted(image, colour) : image
        drawn.draw(in: target, from: .zero, operation: .sourceOver, fraction: enabled ? 1 : 0.5, respectFlipped: true, hints: nil)
    }

    /// No halo: the border turns the accent colour instead.
    override func drawFocusRingMask(withFrame frame: NSRect, in view: NSView) {
        guard segmentStyle == .smallSquare else { return super.drawFocusRingMask(withFrame: frame, in: view) }
    }
}

/// Push buttons, select boxes and combo boxes laid out as the box they draw: AppKit's alignment rect
/// (what stacks, grids and constraints line up) is AppKit's box, 18 to 20 points tall and a point or
/// two off ours, so spacing around them came out uneven. For each regular-size one, its alignment rect
/// is the `boxHeight` box, its baseline as far below the top as a text field's. (Overridden on the
/// AppKit classes, not by giving each control a subclass: stack views observe their views, and
/// changing an observed object's class breaks the observing.)
enum BoxAlignment {
    private struct Plain { let insets: NSEdgeInsets; let baseline: CGFloat; let height: CGFloat }
    private static var plain: [String: Plain] = [:]

    /// AppKit's own metrics for a control like `control` (measured once per kind, style and font size).
    private static func plainMetrics(of control: NSControl) -> Plain {
        let button = control as? NSButton
        let key = "\(Swift.type(of: control))-\(button?.bezelStyle.rawValue ?? 0)-\(control.font?.pointSize ?? 0)"
        if let known = plain[key] { return known }
        measuring = true
        defer { measuring = false }
        let fresh: NSControl
        switch control {
        case is NSComboBox: fresh = NSComboBox()
        case let popUp as NSPopUpButton: fresh = NSPopUpButton(frame: .zero, pullsDown: popUp.pullsDown)
        default:
            let b = NSButton(title: "Xg", target: nil, action: nil)
            b.bezelStyle = button?.bezelStyle ?? .rounded
            fresh = b
        }
        fresh.font = control.font
        fresh.frame.size = fresh.fittingSize
        let metrics = Plain(insets: fresh.alignmentRectInsets, baseline: fresh.firstBaselineOffsetFromTop, height: fresh.frame.height)
        plain[key] = metrics
        return metrics
    }

    /// Lays out as the drawn box: regular-size push buttons, select boxes and combo boxes.
    static func applies(to control: NSControl) -> Bool {
        guard control.controlSize == .regular else { return false }
        if control is NSComboBox || control is NSPopUpButton { return true }
        guard let button = control as? NSButton else { return false }
        return button.isBordered && button.bezelStyle == .rounded && (button.cell as? SquareButtonCell)?.isToggle == false
    }

    /// The insets of the box: AppKit's top inset moved to the box's top, the bottom to its bottom.
    static func insets(of control: NSControl) -> NSEdgeInsets? {
        guard applies(to: control) else { return nil }
        let m = plainMetrics(of: control)
        let top = m.insets.top + m.baseline - SquareControls.fieldBaseline(for: control.font)
        return NSEdgeInsets(top: top, left: m.insets.left, bottom: max(0, m.height - top - SquareControls.boxHeight), right: m.insets.right)
    }

    static func baseline(of control: NSControl) -> CGFloat? {
        if let segments = control as? NSSegmentedControl {
            return segments.segmentStyle == .smallSquare && segments.controlSize == .regular
                ? SquareControls.fieldBaseline(for: control.font) : nil
        }
        return applies(to: control) ? SquareControls.fieldBaseline(for: control.font) : nil
    }

    /// While measuring a plain control: AppKit's own answers.
    private static var measuring = false

    /// Installs the layout overrides (once, from `SquareControls.install`): the alignment rect and
    /// baseline of every regular-size push button, select box and combo box, and the baseline of every
    /// square segmented control, which AppKit reports two points higher than it draws its labels.
    private static var installed = false

    static func install() {
        guard !installed else { return }
        installed = true
        for cls in [NSButton.self, NSPopUpButton.self, NSComboBox.self] as [AnyClass] {
            override(cls, #selector(getter: NSView.alignmentRectInsets)) { control in insets(of: control) }
        }
        for cls in [NSButton.self, NSPopUpButton.self, NSComboBox.self, NSSegmentedControl.self] as [AnyClass] {
            overrideBaseline(cls) { control in baseline(of: control) }
        }
    }

    private static func override(_ cls: AnyClass, _ selector: Selector, _ value: @escaping (NSControl) -> NSEdgeInsets?) {
        guard let method = class_getInstanceMethod(cls, selector) else { return }
        typealias Getter = @convention(c) (AnyObject, Selector) -> NSEdgeInsets
        let original = unsafeBitCast(method_getImplementation(method), to: Getter.self)
        let block: @convention(block) (AnyObject) -> NSEdgeInsets = { object in
            if !measuring, let control = object as? NSControl, let mine = value(control) { return mine }
            return original(object, selector)
        }
        class_replaceMethod(cls, selector, imp_implementationWithBlock(block), method_getTypeEncoding(method))
    }

    private static func overrideBaseline(_ cls: AnyClass, _ value: @escaping (NSControl) -> CGFloat?) {
        let selector = #selector(getter: NSView.firstBaselineOffsetFromTop)
        guard let method = class_getInstanceMethod(cls, selector) else { return }
        typealias Getter = @convention(c) (AnyObject, Selector) -> CGFloat
        let original = unsafeBitCast(method_getImplementation(method), to: Getter.self)
        let block: @convention(block) (AnyObject) -> CGFloat = { object in
            if !measuring, let control = object as? NSControl, let mine = value(control) { return mine }
            return original(object, selector)
        }
        class_replaceMethod(cls, selector, imp_implementationWithBlock(block), method_getTypeEncoding(method))
    }
}

/// A colour well as a square box: the colour fills it but for a 2-point margin (AppKit's well shows a
/// thin strip inside a thick bezel); the border is the accent colour while its colour panel is open.
final class SquareColorWell: NSColorWell {
    override func draw(_ dirtyRect: NSRect) {
        SquareControls.drawBox(bounds, fill: AppWindows.Palette.card, border: SquareControls.border(focused: isActive))
        drawWell(inside: bounds.insetBy(dx: 3, dy: 3))
    }

    override func drawWell(inside insideRect: NSRect) {
        color.setFill()
        insideRect.fill()
        // A hairline keeps white (or window-coloured) swatches visible.
        SquareControls.border.withAlphaComponent(0.6).setStroke()
        let edge = NSBezierPath(rect: insideRect.insetBy(dx: 0.5, dy: 0.5))
        edge.lineWidth = 1
        edge.stroke()
    }
}

/// A tab view whose tabs are a square segmented control instead of AppKit's rounded tab strip.
/// Items, selection and the delegate work as in any `NSTabView`.
final class SquareTabView: NSTabView {
    let strip = NSSegmentedControl()
    static let stripHeight: CGFloat = 24
    static let stripGap: CGFloat = 8

    override init(frame: NSRect) {
        super.init(frame: frame)
        tabViewType = .noTabsNoBorder
        strip.segmentStyle = .smallSquare
        strip.trackingMode = .selectOne
        strip.target = self
        strip.action = #selector(stripChanged)
        addSubview(strip)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The pages sit under the strip.
    override var contentRect: NSRect {
        let inset = Self.stripHeight + Self.stripGap
        let b = bounds
        return NSRect(x: b.minX, y: isFlipped ? b.minY + inset : b.minY, width: b.width, height: max(0, b.height - inset))
    }

    override func layout() {
        super.layout()
        let width = min(bounds.width, strip.intrinsicContentSize.width)
        let y = isFlipped ? bounds.minY : bounds.maxY - Self.stripHeight
        strip.frame = NSRect(x: bounds.midX - width / 2, y: y, width: width, height: Self.stripHeight)
    }

    override func addTabViewItem(_ item: NSTabViewItem) {
        super.addTabViewItem(item)
        rebuildStrip()
    }

    override func insertTabViewItem(_ item: NSTabViewItem, at index: Int) {
        super.insertTabViewItem(item, at: index)
        rebuildStrip()
    }

    override func removeTabViewItem(_ item: NSTabViewItem) {
        super.removeTabViewItem(item)
        rebuildStrip()
    }

    override func selectTabViewItem(_ item: NSTabViewItem?) {
        super.selectTabViewItem(item)
        strip.selectedSegment = item.map { indexOfTabViewItem($0) } ?? -1
    }

    private func rebuildStrip() {
        strip.segmentCount = tabViewItems.count
        for (i, item) in tabViewItems.enumerated() {
            strip.setLabel(item.label, forSegment: i)
            strip.setWidth(0, forSegment: i)
        }
        strip.selectedSegment = selectedTabViewItem.map { indexOfTabViewItem($0) } ?? -1
        needsLayout = true
    }

    @objc private func stripChanged() {
        guard tabViewItems.indices.contains(strip.selectedSegment) else { return }
        selectTabViewItem(at: strip.selectedSegment)
    }
}

/// Controls (and the stacks, grids, boxes and scroll views around them) sit on whole points in their
/// window. Auto Layout puts views on half points (lining up baselines, centring), and a box with
/// one-pixel lines on a half point either blurs its lines over two pixels or, moved to whole points
/// to keep them sharp, loses half its border to the view's edge. Each frame's origin is rounded to
/// whole window points, each edge to the nearest, as it is set (overridden on the AppKit classes: see `BoxAlignment`).
enum WholePoints {
    private static var installed = false

    /// `frame` (in `view`'s superview) with each edge moved to the nearest whole point in the window:
    /// views laid out edge to edge (equal widths of 155.5) stay edge to edge, and the last one ends
    /// where it did.
    static func snapped(_ frame: NSRect, of view: NSView) -> NSRect {
        func round(_ r: NSRect) -> NSRect {
            let minX = r.minX.rounded(), minY = r.minY.rounded()
            return NSRect(x: minX, y: minY, width: max(0, r.maxX.rounded() - minX), height: max(0, r.maxY.rounded() - minY))
        }
        guard let superview = view.superview else { return round(frame) }
        return superview.convert(round(superview.convert(frame, to: nil)), from: nil)
    }

    static let classes: [AnyClass] = [NSControl.self, NSStackView.self, NSGridView.self, NSScrollView.self, NSBox.self, NSDatePicker.self]

    static func install() {
        guard !installed else { return }
        installed = true
        for cls in classes {
            let setOrigin = #selector(NSView.setFrameOrigin(_:))
            if let method = class_getInstanceMethod(cls, setOrigin) {
                typealias Fn = @convention(c) (AnyObject, Selector, NSPoint) -> Void
                let original = unsafeBitCast(method_getImplementation(method), to: Fn.self)
                let block: @convention(block) (AnyObject, NSPoint) -> Void = { object, origin in
                    guard let view = object as? NSView else { return original(object, setOrigin, origin) }
                    original(object, setOrigin, snapped(NSRect(origin: origin, size: view.frame.size), of: view).origin)
                }
                class_replaceMethod(cls, setOrigin, imp_implementationWithBlock(block), method_getTypeEncoding(method))
            }
            let setFrame = #selector(setter: NSView.frame)
            if let method = class_getInstanceMethod(cls, setFrame) {
                typealias Fn = @convention(c) (AnyObject, Selector, NSRect) -> Void
                let original = unsafeBitCast(method_getImplementation(method), to: Fn.self)
                let block: @convention(block) (AnyObject, NSRect) -> Void = { object, frame in
                    guard let view = object as? NSView else { return original(object, setFrame, frame) }
                    original(object, setFrame, snapped(frame, of: view))
                }
                class_replaceMethod(cls, setFrame, imp_implementationWithBlock(block), method_getTypeEncoding(method))
            }
        }
    }
}

/// Text areas and lists (bordered scroll views) with the same one-pixel border as fields and buttons:
/// AppKit's bezel border is a lighter, two-tone line. The styling pass adopts each one
/// (`AppWindows.squareCorners`): AppKit's border goes, and a view on top of the scroll view draws ours
/// (a layer border would be covered by the clip view; with a line border AppKit sets its colour itself).
enum SquareScrollBorder {
    static func isAdopted(_ scroll: NSScrollView) -> Bool {
        scroll.subviews.contains { $0 is SquareScrollBorderView }
    }

    static func adopt(_ scroll: NSScrollView) {
        guard !isAdopted(scroll), scroll.borderType == .bezelBorder else { return }
        scroll.borderType = .noBorder
        scroll.addSubview(SquareScrollBorderView(), positioned: .above, relativeTo: nil)
        if let text = scroll.documentView as? NSTextView { pad(text) }
    }

    /// A text area's text, as far from its border as a text field's: the first line on a text field's
    /// baseline, a few points in from the left.
    static func pad(_ text: NSTextView) {
        // AppKit's default (Helvetica 12) is not the text fields' font: the system font, as they have.
        // A font chosen on purpose (a monospaced one for commands) stays.
        if text.font == nil || text.font?.familyName == "Helvetica" { text.font = .systemFont(ofSize: NSFont.systemFontSize) }
        let font = text.font ?? .systemFont(ofSize: NSFont.systemFontSize)
        let lineBaseline = (text.layoutManager ?? NSLayoutManager()).defaultBaselineOffset(for: font)
        let top = max(2, (SquareControls.fieldBaseline(for: font) - lineBaseline).rounded())
        text.textContainerInset = NSSize(width: 3, height: top)
    }
}

/// The border drawn over a text area or list: one pixel, the controls' grey; clicks go through it.
final class SquareScrollBorderView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        SquareControls.border.setStroke()
        let outline = NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5))
        outline.lineWidth = 1
        outline.stroke()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// As big as the scroll view, always: it follows the scroll view's frame changes (a scroll view
    /// places its subviews itself, so neither constraints nor autoresizing reach this one).
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        NotificationCenter.default.removeObserver(self)
        guard let superview = superview else { return }
        superview.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(fit), name: NSView.frameDidChangeNotification, object: superview)
        fit()
    }

    @objc func fit() {
        if let superview = superview { frame = superview.bounds }
    }
}
