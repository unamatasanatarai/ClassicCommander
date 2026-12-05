import AppKit

/// Several lines of plain text: a bordered scroll view and its text view. One control: the text sits
/// as far from the border as a text field's (`SquareScrollBorder`), and its form label lines up with
/// the first line (`alignLabel`).
///
///     let commands = TextArea(width: 420, height: 70, monospaced: true)
///     commands.string = "cd /var/www"
final class TextArea: NSScrollView {
    let textView = NSTextView()

    /// `width` × `height` points; `monospaced` for commands and paths.
    init(_ text: String = "", width: CGFloat = 310, height: CGFloat = 60, monospaced: Bool = false) {
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: height))
        textView.isRichText = false
        if monospaced { textView.font = .monospacedSystemFont(ofSize: 12, weight: .regular) }
        textView.string = text
        textView.frame = NSRect(x: 0, y: 0, width: width, height: height)
        textView.autoresizingMask = [.width]
        documentView = textView
        hasVerticalScroller = true
        borderType = .bezelBorder
        widthAnchor.constraint(equalToConstant: width).isActive = true
        heightAnchor.constraint(equalToConstant: height).isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    var string: String {
        get { textView.string }
        set { textView.string = newValue }
    }

    /// Off: the text can't be edited and is drawn grey.
    var isEnabled: Bool {
        get { textView.isEditable }
        set {
            textView.isEditable = newValue
            textView.textColor = newValue ? .controlTextColor : .disabledControlTextColor
        }
    }

    /// `label`, beside this area in `grid`, level with the first line of text (not the area's middle).
    func alignLabel(_ label: NSTextField, in grid: NSGridView) {
        grid.cell(for: label)?.yPlacement = .none
        label.firstBaselineAnchor.constraint(equalTo: topAnchor, constant: SquareControls.fieldBaseline(for: label.font)).isActive = true
    }
}
