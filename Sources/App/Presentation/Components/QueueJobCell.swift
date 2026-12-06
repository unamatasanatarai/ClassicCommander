import AppKit

/// One job in the list: title, status with progress bar and speed · time, and the bytes done.
final class QueueJobCell: NSTableCellView {
    private let statusLabel: NSTextField
    private let speedLabel: NSTextField
    private let bytesLabel: NSTextField
    private let statusColor: NSColor
    private let onCancel: (() -> Void)?
    private let onRetry: (() -> Void)?
    private var iconButtons: [NSButton] = []

    init(title: String, status: String, failed: Bool, speed: String, bytes: String, progress: Double,
         onCancel: (() -> Void)? = nil, onRetry: (() -> Void)? = nil) {
        let titleLabel = UI.label(title)
        statusLabel = UI.label(status)
        speedLabel = UI.label(speed)
        bytesLabel = UI.label(bytes)
        statusColor = failed ? AppWindows.errorText : .labelColor
        self.onCancel = onCancel
        self.onRetry = onRetry
        super.init(frame: .zero)
        textField = titleLabel
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.font = .systemFont(ofSize: 13, weight: .medium)
        statusLabel.lineBreakMode = .byTruncatingTail
        speedLabel.alignment = .right
        speedLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        bytesLabel.font = .systemFont(ofSize: 11)
        let bar = UI.progressBar(value: progress, max: 1, small: true)
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let line = NSStackView(views: [statusLabel, bar, speedLabel])
        line.spacing = 10
        titleLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        // Per-job actions as icons on the card itself: they act on this job only, not on the whole queue.
        if onRetry != nil { iconButtons.append(UI.plainIconButton(symbol: "arrow.clockwise.circle.fill", tooltip: "Retry the failed files of this transfer", target: self, action: #selector(retryTapped))) }
        if onCancel != nil { iconButtons.append(UI.plainIconButton(symbol: "xmark.circle.fill", tooltip: "Cancel this transfer", target: self, action: #selector(cancelTapped))) }
        let titleRow = NSStackView(views: [titleLabel] + iconButtons)
        titleRow.spacing = 6
        let stack = NSStackView(views: [titleRow, line, bytesLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 3
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            line.widthAnchor.constraint(equalTo: stack.widthAnchor),
            titleRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            bar.widthAnchor.constraint(equalToConstant: 110),
            speedLabel.widthAnchor.constraint(equalToConstant: 96),
        ])
        recolor()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func cancelTapped() { onCancel?() }
    @objc private func retryTapped() { onRetry?() }

    /// On the blue selection everything turns white, as in any list.
    override var backgroundStyle: NSView.BackgroundStyle { didSet { recolor() } }

    private func recolor() {
        textField?.textColor = tint(.labelColor)
        statusLabel.textColor = tint(statusColor)
        speedLabel.textColor = tint(.labelColor)
        bytesLabel.textColor = tint(.secondaryLabelColor)
        for b in iconButtons { b.contentTintColor = tint(.secondaryLabelColor) }
    }

    private func tint(_ normal: NSColor) -> NSColor {
        backgroundStyle == .emphasized ? .white : normal
    }
}
