import AppKit

/// A value that can be typed or picked: a field (text field or combo box) and its `>>` button right
/// after it. One control: Tab visits the field, then the button; both are enabled together. The
/// field stays editable; the button is a shortcut (docs/DESIGN_SYSTEM.md §3.4).
///
///     let keyFile = PickerField(tooltip: "Choose the private key file", target: self, action: #selector(chooseKeyFile))
///     keyFile.field.placeholderString = "~/.ssh/id_ed25519"
///
/// The button sends `action` with itself as sender (`picker.button`).
final class PickerField: NSView, CompositeControl {
    let field: NSTextField
    let button: NSButton

    /// `field`: the field to pick for (a new text field when nil). `width` / `minWidth` size the field.
    init(field: NSTextField? = nil, tooltip: String, target: AnyObject? = nil, action: Selector? = nil,
         width: CGFloat? = nil, minWidth: CGFloat? = nil) {
        self.field = field ?? UI.textField()
        button = UI.pickerButton(tooltip: tooltip, target: target, action: action)
        super.init(frame: .zero)
        UI.sized(self.field, width: width, minWidth: minWidth)
        let row = UI.row([self.field, button])
        row.alignment = .firstBaseline
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        // The field takes any extra width; the button stays 40 points.
        self.field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        button.setContentHuggingPriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    var stringValue: String {
        get { field.stringValue }
        set { field.stringValue = newValue }
    }

    var isEnabled: Bool {
        get { field.isEnabled }
        set {
            field.isEnabled = newValue
            button.isEnabled = newValue
        }
    }

    var keyViews: [NSView] { [field, button] }

    /// Room around the field and `>>` for the button's box: drawn at the very edge of this view, its
    /// right border line was cut off (a view's drawing stops at its bounds). Layout does not see it.
    override var alignmentRectInsets: NSEdgeInsets { NumberField.drawingRoom }

    /// Rows and grids line up on the field's text.
    override var firstBaselineOffsetFromTop: CGFloat { field.firstBaselineOffsetFromTop }
    override var lastBaselineOffsetFromBottom: CGFloat { field.lastBaselineOffsetFromBottom }
}
