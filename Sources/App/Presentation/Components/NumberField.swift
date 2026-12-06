import AppKit

/// A number with its arrows: a right-aligned field and a stepper against it, sharing one border line.
/// One control: the arrows step the number in the field, a typed number is where they step from, and
/// both are enabled together. The arrows stay within `range`; with `limitsTyping` the field refuses a
/// typed value outside it too (Find Files leaves typing free and reads the text itself).
///
///     let retries = NumberField(range: 0...10, target: self, action: #selector(changed(_:)))
///     retries.integerValue = 3
///
/// `action` is sent (with the `NumberField` as sender) when an arrow is clicked and when the field
/// ends editing. A controller that wants every keystroke sets itself as `field.delegate`.
final class NumberField: NSView, CompositeControl {
    let field: NSTextField
    let stepper = NSStepper()
    weak var target: AnyObject?
    var action: Selector?

    /// `decimals` 0: whole numbers only. `width` is the field's (the arrows come on top); `stretches`
    /// lets the field take any extra width the row gives it.
    init(range: ClosedRange<Double>, step: Double = 1, decimals: Int = 0, value: Double? = nil,
         width: CGFloat = UI.Width.number, stretches: Bool = false, limitsTyping: Bool = true,
         target: AnyObject? = nil, action: Selector? = nil) {
        field = UI.textField()
        self.target = target
        self.action = action
        super.init(frame: .zero)
        if limitsTyping {
            let formatter = NumberFormatter()
            formatter.minimum = NSNumber(value: range.lowerBound)
            formatter.maximum = NSNumber(value: range.upperBound)
            formatter.allowsFloats = decimals > 0
            formatter.maximumFractionDigits = decimals
            // The app's decimal separator (Options → Formats), not the locale's: "1.5" as everywhere else.
            formatter.decimalSeparator = EntryFormatter.shared.decimalSeparator
            formatter.usesGroupingSeparator = false
            field.formatter = formatter
        }
        field.alignment = .right
        stepper.minValue = range.lowerBound
        stepper.maxValue = range.upperBound
        stepper.increment = step
        stepper.valueWraps = false
        stepper.target = self
        stepper.action = #selector(stepped)
        field.target = self
        field.action = #selector(edited)
        layOut(width: width, stretches: stretches)
        doubleValue = value ?? range.lowerBound
        NotificationCenter.default.addObserver(self, selector: #selector(typed), name: NSControl.textDidChangeNotification, object: field)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func layOut(width: CGFloat, stretches: Bool) {
        for v in [field, stepper] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        let fieldWidth = stretches ? field.widthAnchor.constraint(greaterThanOrEqualToConstant: width)
                                   : field.widthAnchor.constraint(equalToConstant: width)
        // The arrows keep their own width; squeezed, they were drawn over the field's right edge.
        stepper.setContentHuggingPriority(.required, for: .horizontal)
        stepper.setContentCompressionResistancePriority(.required, for: .horizontal)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        // Anchors are the alignment rect's edges (inside `drawingRoom`): the parts sit on them.
        NSLayoutConstraint.activate([
            fieldWidth,
            field.leadingAnchor.constraint(equalTo: leadingAnchor),
            field.topAnchor.constraint(equalTo: topAnchor),
            field.bottomAnchor.constraint(equalTo: bottomAnchor),
            // One pixel back: the field's and the arrows' borders are one line.
            stepper.leadingAnchor.constraint(equalTo: field.trailingAnchor, constant: -1),
            stepper.trailingAnchor.constraint(equalTo: trailingAnchor),
            // Exactly the field's height (AppKit's stepper is a point taller): centred, its box landed
            // on a half point and was rounded a point above the field.
            stepper.topAnchor.constraint(equalTo: field.topAnchor),
            stepper.bottomAnchor.constraint(equalTo: field.bottomAnchor),
        ])
    }

    /// Room around the field and arrows for the arrows' box: drawn at the very edge of this view, its
    /// top and right border lines were cut off (a view's drawing stops at its bounds). Layout does not
    /// see it (`alignmentRectInsets`): rows place the field and arrows exactly where they were.
    static let drawingRoom = NSEdgeInsets(top: 4, left: 0, bottom: 4, right: 4)

    override var alignmentRectInsets: NSEdgeInsets { Self.drawingRoom }

    // MARK: Value

    var doubleValue: Double {
        get { field.doubleValue }
        set {
            show(newValue)
            stepper.doubleValue = newValue
        }
    }

    /// `value` in the field: through its formatter, or "5" / "1.5" when typing is free.
    private func show(_ value: Double) {
        if field.formatter != nil {
            field.doubleValue = value
        } else {
            field.stringValue = value.truncatingRemainder(dividingBy: 1) == 0 ? String(Int64(value)) : String(value)
        }
    }

    var integerValue: Int {
        get { field.integerValue }
        set { doubleValue = Double(newValue) }
    }

    /// The field's text, as typed.
    var stringValue: String {
        get { field.stringValue }
        set {
            field.stringValue = newValue
            stepper.doubleValue = field.doubleValue
        }
    }

    var isEnabled: Bool {
        get { field.isEnabled }
        set {
            field.isEnabled = newValue
            stepper.isEnabled = newValue
        }
    }

    // MARK: Parts

    var keyViews: [NSView] { [field, stepper] }

    /// Rows and grids line up on the number's text.
    override var firstBaselineOffsetFromTop: CGFloat { field.firstBaselineOffsetFromTop }
    override var lastBaselineOffsetFromBottom: CGFloat { field.lastBaselineOffsetFromBottom }

    /// An arrow: the field shows the new number.
    @objc func stepped() {
        show(stepper.doubleValue)
        send()
    }

    /// Return or leaving the field: the arrows step from the number.
    @objc func edited() {
        stepper.doubleValue = field.doubleValue
        send()
    }

    /// A keystroke: the arrows step from what is typed.
    @objc func typed() {
        stepper.doubleValue = field.doubleValue
    }

    private func send() {
        guard let action else { return }
        NSApp.sendAction(action, to: target, from: self)
    }
}
