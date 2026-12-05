import AppKit

/// Options → Command Line page (Section 18 of docs/commandline.md).
public final class CommandLineOptionsPage: NSView {
    public var options: CommandLineOptions {
        didSet { syncUI() }
    }
    public var onChange: ((CommandLineOptions) -> Void)?
    public var onOpenCommandBrowser: (() -> Void)?
    /// Clears the history the command line is using (else a fresh store's copy would be cleared, and the
    /// main window would save its own entries back).
    public var onClearHistory: (() -> Void)?

    private let showCheckbox = NSButton(checkboxWithTitle: "Show command line", target: nil, action: nil)
    private let shellPopup = NSPopUpButton()
    private let shellPathField = NSTextField()
    private let workDirPopup = NSPopUpButton()
    private let customWorkDirField = NSTextField()
    private let historyCheckbox = NSButton(checkboxWithTitle: "Command history", target: nil, action: nil)
    private let historyLimitField = NSTextField()
    private let clearHistoryButton = NSButton(title: "Clear history", target: nil, action: nil)
    private let autocompleteCheckbox = NSButton(checkboxWithTitle: "Autocomplete", target: nil, action: nil)
    private let executionModePopup = NSPopUpButton()
    private let keepOutputCheckbox = NSButton(checkboxWithTitle: "Keep output window open", target: nil, action: nil)
    private let syncCdCheckbox = NSButton(checkboxWithTitle: "Synchronize cd with active panel", target: nil, action: nil)
    private let terminalNewWindowCheckbox = NSButton(checkboxWithTitle: "Terminal: Use new window", target: nil, action: nil)
    private let envVarsField = NSTextField()
    private let rulesField = NSTextField()
    private let commandBrowserButton = NSButton(title: "Manage User & Internal Commands…", target: nil, action: nil)

    private var isSyncing = false

    public init(options: CommandLineOptions) {
        self.options = options
        super.init(frame: .zero)
        setupUI()
        syncUI()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func setupUI() {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
        ])

        for s in CommandLineShell.allCases { shellPopup.addItem(withTitle: s.label) }
        for m in CommandLineWorkingDirectoryMode.allCases { workDirPopup.addItem(withTitle: m.label) }
        for e in CommandLineExecutionMode.allCases { executionModePopup.addItem(withTitle: e.label) }

        shellPathField.placeholderString = "/bin/zsh"
        customWorkDirField.placeholderString = "~/Projects"
        historyLimitField.placeholderString = "1000"
        envVarsField.placeholderString = "KEY1=VALUE1, KEY2=VALUE2"
        rulesField.placeholderString = "htop=terminal, make=normal"

        for cb in [showCheckbox, historyCheckbox, autocompleteCheckbox, keepOutputCheckbox, syncCdCheckbox, terminalNewWindowCheckbox] {
            cb.target = self
            cb.action = #selector(controlChanged)
        }
        for pop in [shellPopup, workDirPopup, executionModePopup] {
            pop.target = self
            pop.action = #selector(controlChanged)
        }
        for tf in [shellPathField, customWorkDirField, historyLimitField, envVarsField, rulesField] {
            tf.target = self
            tf.action = #selector(controlChanged)
        }

        clearHistoryButton.bezelStyle = .rounded
        clearHistoryButton.target = self
        clearHistoryButton.action = #selector(clearHistoryPressed)

        commandBrowserButton.bezelStyle = .rounded
        commandBrowserButton.target = self
        commandBrowserButton.action = #selector(commandBrowserPressed)

        func row(_ label: String, _ controls: [NSView]) -> NSStackView {
            let lbl = NSTextField(labelWithString: label)
            lbl.frame.size.width = 175
            lbl.widthAnchor.constraint(equalToConstant: 175).isActive = true
            let h = NSStackView(views: [lbl] + controls)
            h.orientation = .horizontal
            h.spacing = 8
            return h
        }

        shellPathField.widthAnchor.constraint(equalToConstant: 210).isActive = true
        customWorkDirField.widthAnchor.constraint(equalToConstant: 180).isActive = true
        historyLimitField.widthAnchor.constraint(equalToConstant: 80).isActive = true
        envVarsField.widthAnchor.constraint(equalToConstant: 260).isActive = true
        rulesField.widthAnchor.constraint(equalToConstant: 260).isActive = true

        stack.addArrangedSubview(showCheckbox)
        stack.addArrangedSubview(row("Default shell:", [shellPopup]))
        stack.addArrangedSubview(row("Shell path:", [shellPathField]))
        stack.addArrangedSubview(row("Initial working directory:", [workDirPopup, customWorkDirField]))
        stack.addArrangedSubview(row("History:", [historyCheckbox, NSTextField(labelWithString: "Max:"), historyLimitField, clearHistoryButton]))
        stack.addArrangedSubview(autocompleteCheckbox)
        stack.addArrangedSubview(row("Execution mode:", [executionModePopup]))
        stack.addArrangedSubview(keepOutputCheckbox)
        stack.addArrangedSubview(syncCdCheckbox)
        stack.addArrangedSubview(terminalNewWindowCheckbox)
        stack.addArrangedSubview(row("Environment variables:", [envVarsField]))
        stack.addArrangedSubview(row("Execution rules:", [rulesField]))
        stack.addArrangedSubview(commandBrowserButton)
    }

    private func syncUI() {
        isSyncing = true
        defer { isSyncing = false }

        showCheckbox.state = options.showCommandLine ? .on : .off
        if let idx = CommandLineShell.allCases.firstIndex(of: options.shell) { shellPopup.selectItem(at: idx) }
        shellPathField.stringValue = options.shellPath
        if let idx = CommandLineWorkingDirectoryMode.allCases.firstIndex(of: options.workingDirectoryMode) { workDirPopup.selectItem(at: idx) }
        customWorkDirField.stringValue = options.customWorkingDirectory
        customWorkDirField.isEnabled = options.workingDirectoryMode == .custom
        historyCheckbox.state = options.historyEnabled ? .on : .off
        historyLimitField.stringValue = "\(options.historyLimit)"
        autocompleteCheckbox.state = options.autocompleteEnabled ? .on : .off
        if let idx = CommandLineExecutionMode.allCases.firstIndex(of: options.executionMode) { executionModePopup.selectItem(at: idx) }
        keepOutputCheckbox.state = options.keepOutputWindowOpen ? .on : .off
        syncCdCheckbox.state = options.synchronizeCdWithActivePanel ? .on : .off
        terminalNewWindowCheckbox.state = options.terminalUseNewWindow ? .on : .off

        envVarsField.stringValue = options.environmentVariables
            .sorted(by: { $0.key < $1.key })
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: ", ")

        rulesField.stringValue = options.executionRules
            .map { "\($0.command)=\($0.mode.rawValue)" }
            .joined(separator: ", ")
    }

    @objc private func controlChanged() {
        guard !isSyncing else { return }
        var updated = options
        updated.showCommandLine = showCheckbox.state == .on

        let selectedShell = CommandLineShell.allCases[max(0, shellPopup.indexOfSelectedItem)]
        if selectedShell != updated.shell && (shellPathField.stringValue.isEmpty || shellPathField.stringValue == updated.shell.defaultPath) {
            updated.shellPath = selectedShell.defaultPath
        } else {
            updated.shellPath = shellPathField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        updated.shell = selectedShell

        updated.workingDirectoryMode = CommandLineWorkingDirectoryMode.allCases[max(0, workDirPopup.indexOfSelectedItem)]
        updated.customWorkingDirectory = customWorkDirField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.historyEnabled = historyCheckbox.state == .on
        if let limit = Int(historyLimitField.stringValue.trimmingCharacters(in: .whitespaces)) {
            updated.historyLimit = min(CommandLineOptions.historyLimitRange.upperBound, max(CommandLineOptions.historyLimitRange.lowerBound, limit))
        }
        updated.autocompleteEnabled = autocompleteCheckbox.state == .on
        updated.executionMode = CommandLineExecutionMode.allCases[max(0, executionModePopup.indexOfSelectedItem)]
        updated.keepOutputWindowOpen = keepOutputCheckbox.state == .on
        updated.synchronizeCdWithActivePanel = syncCdCheckbox.state == .on
        updated.terminalUseNewWindow = terminalNewWindowCheckbox.state == .on

        updated.environmentVariables = Self.parseEnvVars(envVarsField.stringValue)
        updated.executionRules = Self.parseRules(rulesField.stringValue)

        options = updated
        onChange?(updated)
    }

    @objc private func clearHistoryPressed() {
        if let clear = onClearHistory { clear() } else { CommandHistoryStore().clear() }
    }

    @objc private func commandBrowserPressed() {
        onOpenCommandBrowser?()
    }

    static func parseEnvVars(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for part in text.split(separator: ",") {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            guard let eq = trimmed.firstIndex(of: "=") else { continue }
            let key = String(trimmed[..<eq]).trimmingCharacters(in: .whitespaces)
            let val = String(trimmed[trimmed.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            if !key.isEmpty { result[key] = val }
        }
        return result
    }

    static func parseRules(_ text: String) -> [CommandExecutionRule] {
        var result: [CommandExecutionRule] = []
        for part in text.split(separator: ",") {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            guard let eq = trimmed.firstIndex(of: "=") else { continue }
            let cmd = String(trimmed[..<eq]).trimmingCharacters(in: .whitespaces)
            let modeStr = String(trimmed[trimmed.index(after: eq)...]).trimmingCharacters(in: .whitespaces).lowercased()
            if !cmd.isEmpty, let mode = CommandLineExecutionMode(rawValue: modeStr) {
                result.append(CommandExecutionRule(command: cmd, mode: mode))
            }
        }
        return result
    }
}
