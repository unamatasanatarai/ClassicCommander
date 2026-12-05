import AppKit

/// Temporary native output window for non-interactive commands run via `Foundation.Process`.
/// Supports streaming UTF-8 stdout/stderr, basic ANSI SGR colors, text selection, Copy, Stop, and Close.
public final class CommandOutputWindowController: NSWindowController {
    private let statusLabel = NSTextField(labelWithString: "Running…")
    private let commandLabel = NSTextField(labelWithString: "")
    private let exitCodeLabel = NSTextField(labelWithString: "")
    private let textView = NSTextView()
    private let scrollView = NSScrollView()
    private let stopButton = NSButton(title: "Stop", target: nil, action: nil)
    private let copyButton = NSButton(title: "Copy", target: nil, action: nil)
    private let closeButton = NSButton(title: "Close", target: nil, action: nil)

    public var onStop: (() -> Void)?
    public var onClose: (() -> Void)?
    /// Where Copy puts the output (tests use a private pasteboard, not the user's clipboard).
    var pasteboard = NSPasteboard.general

    private var isRunning = false
    private let baseFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    private var currentForeground: NSColor = .textColor
    private var currentBold = false

    public init(command: String) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 420),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = AppWindows.title("Command Output")
        window.minSize = NSSize(width: 440, height: 240)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        setupUI(command: command)
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func setupUI(command: String) {
        guard let content = window?.contentView else { return }

        statusLabel.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        commandLabel.stringValue = command
        commandLabel.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)
        commandLabel.lineBreakMode = .byTruncatingTail
        commandLabel.textColor = .secondaryLabelColor
        commandLabel.translatesAutoresizingMaskIntoConstraints = false

        textView.isEditable = false
        textView.isSelectable = true
        textView.usesFindBar = true
        textView.font = baseFont
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.textContainer?.widthTracksTextView = true

        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder
        scrollView.documentView = textView
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        exitCodeLabel.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
        exitCodeLabel.textColor = .secondaryLabelColor
        exitCodeLabel.translatesAutoresizingMaskIntoConstraints = false

        stopButton.bezelStyle = .rounded
        stopButton.target = self
        stopButton.action = #selector(stopClicked)
        stopButton.translatesAutoresizingMaskIntoConstraints = false

        copyButton.bezelStyle = .rounded
        copyButton.target = self
        copyButton.action = #selector(copyClicked)
        copyButton.translatesAutoresizingMaskIntoConstraints = false

        closeButton.bezelStyle = .rounded
        closeButton.keyEquivalent = "\u{1b}"
        closeButton.target = self
        closeButton.action = #selector(closeClicked)
        closeButton.translatesAutoresizingMaskIntoConstraints = false

        content.addSubview(statusLabel)
        content.addSubview(commandLabel)
        content.addSubview(scrollView)
        content.addSubview(exitCodeLabel)
        content.addSubview(stopButton)
        content.addSubview(copyButton)
        content.addSubview(closeButton)

        NSLayoutConstraint.activate([
            statusLabel.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            statusLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),

            commandLabel.centerYAnchor.constraint(equalTo: statusLabel.centerYAnchor),
            commandLabel.leadingAnchor.constraint(equalTo: statusLabel.trailingAnchor, constant: 10),
            commandLabel.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -16),

            scrollView.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 10),
            scrollView.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            scrollView.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            scrollView.bottomAnchor.constraint(equalTo: closeButton.topAnchor, constant: -12),

            exitCodeLabel.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            exitCodeLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),

            closeButton.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12),
            closeButton.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),

            copyButton.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            copyButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -8),

            stopButton.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            stopButton.trailingAnchor.constraint(equalTo: copyButton.leadingAnchor, constant: -8),
        ])
    }

    public func beginRunning(command: String) {
        isRunning = true
        statusLabel.stringValue = "Running…"
        statusLabel.textColor = .systemBlue
        commandLabel.stringValue = command
        exitCodeLabel.stringValue = ""
        stopButton.isEnabled = true
        stopButton.isHidden = false
        currentForeground = .textColor
        currentBold = false
        textView.string = ""
    }

    private static let maxStoredCharacters = 250_000

    public func appendOutput(_ text: String, isError: Bool) {
        let sanitized = Self.sanitizeControlCharacters(text)
        guard !sanitized.isEmpty else { return }
        let attributed = parseANSI(sanitized, defaultColor: isError ? .systemRed : .textColor)
        guard let storage = textView.textStorage else { return }
        storage.beginEditing()
        storage.append(attributed)
        if storage.length > Self.maxStoredCharacters {
            let excess = storage.length - Self.maxStoredCharacters
            storage.deleteCharacters(in: NSRange(location: 0, length: excess))
        }
        storage.endEditing()
        textView.scrollToEndOfDocument(nil)
    }

    private static func sanitizeControlCharacters(_ text: String) -> String {
        var out = String()
        out.reserveCapacity(text.count)
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if v == 0x09 || v == 0x0A || v == 0x0D || v == 0x1B || v >= 0x20 {
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    public func finish(exitCode: Int32, cancelled: Bool = false) {
        isRunning = false
        stopButton.isEnabled = false
        stopButton.isHidden = true
        if cancelled {
            statusLabel.stringValue = "Cancelled"
            statusLabel.textColor = .systemOrange
        } else if exitCode == 0 {
            statusLabel.stringValue = "Completed"
            statusLabel.textColor = .secondaryLabelColor
        } else {
            statusLabel.stringValue = "Completed"
            statusLabel.textColor = AppWindows.errorText
        }
        exitCodeLabel.stringValue = "Exit code: \(exitCode)"
    }

    public func fail(message: String) {
        isRunning = false
        stopButton.isEnabled = false
        stopButton.isHidden = true
        statusLabel.stringValue = "Error"
        statusLabel.textColor = AppWindows.errorText
        appendOutput(message + "\n", isError: true)
    }

    public var outputString: String { textView.string }

    @objc private func stopClicked() {
        stopButton.isEnabled = false
        onStop?()
    }

    @objc private func copyClicked() {
        pasteboard.clearContents()
        pasteboard.setString(textView.string, forType: .string)
    }

    @objc private func closeClicked() {
        window?.close()
        onClose?()
    }

    // MARK: - Basic ANSI SGR color support

    private func parseANSI(_ input: String, defaultColor: NSColor) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let esc = "\u{1B}["
        var scannerIndex = input.startIndex

        while let range = input.range(of: esc, range: scannerIndex..<input.endIndex) {
            let chunk = String(input[scannerIndex..<range.lowerBound])
            if !chunk.isEmpty {
                result.append(styled(chunk, defaultColor: defaultColor))
            }
            let searchEnd = input.index(range.upperBound, offsetBy: 32, limitedBy: input.endIndex) ?? input.endIndex
            if let mRange = input.range(of: "m", range: range.upperBound..<searchEnd),
               input[range.upperBound..<mRange.lowerBound].allSatisfy({ $0.isNumber || $0 == ";" }) {
                let codeString = String(input[range.upperBound..<mRange.lowerBound])
                applySGR(codeString, defaultColor: defaultColor)
                scannerIndex = mRange.upperBound
            } else {
                scannerIndex = range.upperBound
            }
        }

        let tail = String(input[scannerIndex..<input.endIndex])
        if !tail.isEmpty {
            result.append(styled(tail, defaultColor: defaultColor))
        }
        return result
    }

    private func styled(_ text: String, defaultColor: NSColor) -> NSAttributedString {
        let font = currentBold ? NSFont.monospacedSystemFont(ofSize: 12, weight: .bold) : baseFont
        let color = currentForeground == .textColor ? defaultColor : currentForeground
        return NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
    }

    private func applySGR(_ codes: String, defaultColor: NSColor) {
        let parts = codes.split(separator: ";").compactMap { Int($0) }
        if parts.isEmpty {
            currentForeground = defaultColor
            currentBold = false
            return
        }
        for code in parts {
            switch code {
            case 0:
                currentForeground = defaultColor
                currentBold = false
            case 1:
                currentBold = true
            case 22:
                currentBold = false
            case 30, 90: currentForeground = .darkGray
            case 31, 91: currentForeground = .systemRed
            case 32, 92: currentForeground = .systemGreen
            case 33, 93: currentForeground = .systemYellow
            case 34, 94: currentForeground = .systemBlue
            case 35, 95: currentForeground = .systemPurple
            case 36, 96: currentForeground = .systemTeal
            case 37, 97, 39: currentForeground = defaultColor
            default: break
            }
        }
    }
}
