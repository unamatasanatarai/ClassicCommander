The key architectural decision is that ClassicCommander will have a **persistent, real Bash session**, not a command executor that launches a new process for every command.

The command input remains permanently one line (26 pt). SwiftTerm handles terminal emulation behind it, and interactive applications such as `vi` temporarily get a full terminal viewport.

Below is an implementation-ready specification for Claude Code. It includes architecture, lifecycle, keyboard handling, directory synchronization, testing, and acceptance criteria. I've also included explicit instructions to preserve existing ClassicCommander functionality rather than rewriting unrelated components.

# ClassicCommander — Built-in Command Line

## Complete Technical Implementation Specification

**Target:** Native macOS application (Swift / AppKit)\
**Minimum macOS:** 12.7\
**Shell:** `/usr/bin/env bash` by default\
**Terminal emulator:** SwiftTerm\
**Primary UI:** Permanent, single-line command input\
**Architecture:** One persistent shell process connected to one PTY and one terminal emulator.

---

# 0. Non-negotiable Design Principles

These requirements take precedence over implementation convenience.

1. The command input is ALWAYS exactly one line, with a fixed height of 26 pt.
2. Never turn the command input into a multiline editor.
3. Never launch a new shell process for every command.
4. Maintain one persistent shell session so that `cd`, `export`, aliases, functions, variables and shell history persist between commands.
5. Use real Bash, not a custom command interpreter.
6. Use SwiftTerm for actual terminal emulation. Do not implement an ANSI parser, PTY implementation or terminal emulator from scratch.
7. Interactive applications (`vi`, `vim`, `nano`, `top`, `htop`, `less`, `ssh`, `tmux`, etc.) must work as they do in a regular Terminal.
8. The terminal viewport may expand vertically when an interactive application needs it. This does NOT change the one-line command input.
9. Preserve existing ClassicCommander architecture, conventions, appearance, keyboard handling and functionality.
10. Do not rewrite unrelated components.

**Important distinction:**

- Command input: permanently one line.
- Terminal viewport: can display multiple rows when necessary.
- Shell: one persistent process shared by both interfaces.

# 1. Initial Repository Inspection

Before writing code:

1. Inspect the complete project structure.
2. Read the existing implementations of:
   - `Settings.swift`
   - `KeyBindings.swift`
   - `AppDelegate.swift`
   - `CommanderView.swift`
   - `PanelView.swift`
   - `PanelModel.swift`
   - `OptionsWindowController.swift`
3. Inspect existing tests and test infrastructure.
4. Identify how settings are serialized, migrated and persisted.
5. Identify how active panel switching and directory navigation work.
6. Identify the application's macOS deployment target and Swift version.
7. Identify whether the application uses the App Sandbox and its filesystem access model.
8. Inspect the existing theme system and how custom AppKit views are styled.

Do not assume the project structure or APIs. Follow the actual codebase.

# 2. Architecture

Implement the following logical architecture:

```
CommanderView
│
├── Left Panel
│
├── Right Panel
│
├── CommandLineView
│   │
│   ├── TerminalViewport
│   │   └── SwiftTerm LocalProcessTerminalView
│   │
│   └── CommandInputBar (26pt, fixed)
│       ├── PromptLabel
│       └── CommandInputField (single line)
│
└── FunctionKeyBar
```

The terminal viewport is positioned above the command input bar.

The command input bar is always at the bottom of CommandLineView.

The terminal viewport has three presentation states:

### State A: Collapsed

- No output has been produced.
- Terminal viewport is hidden.
- Command input remains visible.
- Shell remains alive.

### State B: Output drawer

- Ordinary commands produce output.
- Terminal viewport expands to approximately 180–220 pt.
- Output is rendered by SwiftTerm.
- Command input remains visible below it.
- Output can be collapsed or cleared.

### State C: Interactive terminal

- A foreground command requires interaction or continues running.
- Terminal viewport expands to use the available vertical space above the command input.
- Keyboard input is routed directly to SwiftTerm.
- Command input remains one line at the bottom.
- When the shell returns to its prompt, restore the normal output drawer and command input focus.

Do not create a second shell process for interactive applications.

# 3. SwiftTerm Integration

## 3.1 Dependency

Use the official project:

[https://github.com/migueldeicaza/SwiftTerm](https://github.com/migueldeicaza/SwiftTerm)

Use Swift Package Manager.

Before selecting a version:

- Inspect the project's Swift version.
- Inspect the minimum macOS deployment target.
- Inspect the SwiftTerm release compatibility.
- Check whether the selected version uses the SwiftTerm 1.x or 2.x API.
- Pin a compatible, stable release.
- Do not blindly use APIs from another major version.

The application must continue supporting macOS 12.7.

## 3.2 Use LocalProcessTerminalView

Use SwiftTerm's AppKit `LocalProcessTerminalView`.

It provides:

- PTY allocation.
- Local process execution.
- Terminal emulation.
- ANSI and xterm escape-sequence processing.
- Cursor positioning and screen management.
- Alternate screen buffer.
- Terminal keyboard input.
- Terminal resizing.
- Process termination notifications.

Do not create a separate custom PTY implementation alongside SwiftTerm.

The `LocalProcessTerminalView` should own the shell process and its PTY.

Implement an application-level adapter around its public API. Verify the actual API of the selected SwiftTerm version rather than guessing method names.

Relevant documentation:

[https://migueldeicaza.github.io/SwiftTerm/](https://migueldeicaza.github.io/SwiftTerm/)

[https://migueldeicaza.github.io/SwiftTerm/documentation/swiftterm/localprocessterminalview/](https://migueldeicaza.github.io/SwiftTerm/documentation/swiftterm/localprocessterminalview/)

## 3.3 Persistent Shell

Default configuration:

```
Executable: /usr/bin/env
Arguments: bash, -i
Working directory: active local panel directory
TERM: xterm-256color
```

The shell must be interactive.

It must retain state between commands.

Examples that must work:

```
cd ~/Documents
pwd
```

```
export MY_VARIABLE=hello
echo "$MY_VARIABLE"
```

```
alias ll='ls -la'
ll
```

Also support:

- Pipes.
- Redirections.
- Environment variables.
- Shell functions.
- Background processes.
- Foreground processes.
- Shell scripts.
- Interactive applications.

Do not implement commands individually.

## 3.4 Configurable Shell

The shell is configurable in Settings.

Default:

```
/usr/bin/env bash
```

Support executable paths and arguments.

Examples:

```
/usr/bin/env bash
/bin/bash
/bin/zsh
/usr/local/bin/fish
```

Parse the configured command safely.

Do not use `/bin/sh -c` to execute the configured shell string.

For the initial implementation, prioritize Bash integration. Add shell-specific integration for zsh where practical. Other shells must still launch normally, even if some application-specific directory synchronization features are unavailable.

## 3.5 Process Lifecycle

The shell must:

- Start when the command line is enabled.
- Start in the active local panel directory.
- Remain alive while the command line is enabled.
- Stop cleanly when the command line is disabled.
- Terminate cleanly when ClassicCommander quits.
- Restart when the configured shell changes.
- Avoid duplicate shell processes.
- Report launch failures visibly.

Do not restart the shell when merely switching panels.

# 4. Terminal Input and Command Execution

## 4.1 Normal Command Execution

The user types in `CommandInputField`.

On Return:

1. Read the complete input string.
2. Ignore empty or whitespace-only submissions.
3. Add the command to application command history.
4. Send the command followed by a carriage return to the existing shell's PTY.
5. Clear the input field.
6. Show terminal output when available.
7. Preserve the shell process and all its state.

The command must be sent to the same shell that owns the terminal emulator.

Do not launch a separate `Process` for each command.

## 4.2 Terminal Input Routing

There are two input modes.

**Command input mode:**

- Keyboard input goes to `CommandInputField`.
- Return submits a command.
- Ctrl+K navigates older history.
- Ctrl+J navigates newer history.
- Cmd+Enter inserts selected filenames.
- Esc returns focus to panels.

**Interactive terminal mode:**

- Keyboard input goes directly to SwiftTerm.
- The terminal receives normal key sequences.
- Arrow keys, function keys, Ctrl combinations and other terminal input work.
- Mouse input is handled by SwiftTerm when the application requires it.
- Cmd+Enter remains reserved for ClassicCommander's filename insertion feature if the terminal interaction policy permits it.

Examples:

```
vi filename.txt
nano filename.txt
top
less filename.txt
htop
```

All must be usable.

## 4.3 Switching Between Modes

Do not determine interactivity by inspecting command names.

Use shell integration and foreground-command lifecycle notifications.

Recommended approach:

- Install a Bash prompt integration hook.
- Emit an OSC 7 current-directory notification whenever Bash returns to its prompt.
- Use SwiftTerm's `hostCurrentDirectoryUpdate` callback as a shell-ready notification.
- Track whether a foreground command is running.
- Expand the terminal viewport while a command is running.
- Collapse it back to the normal output drawer when the shell returns to its prompt.

Use a short presentation delay (approximately 150 ms) before expanding the viewport for a foreground command. This avoids unnecessary visual flickering for very short commands.

If the command is still running, expand the terminal viewport.

A long-running command such as `tail -f` must remain interactive until it exits.

Do not assume every foreground command is a TUI. The full terminal viewport is also useful for long-running processes.

# 5. Terminal Viewport

Create a wrapper around SwiftTerm rather than modifying the library.

Responsibilities:

- Terminal rendering.
- Terminal keyboard focus.
- Process lifecycle callbacks.
- Terminal resize handling.
- Terminal scrollback.
- Selection and copying.
- Clipboard integration.
- Theme configuration.

## 5.1 Appearance

Use ClassicCommander's existing Theme.

Configure:

- Monospaced font.
- Appropriate font size (approximately 12 pt).
- Background matching the application's theme.
- Foreground text matching the theme.
- Selection colors.
- Cursor color.
- ANSI color palette.

Avoid introducing a visually unrelated Terminal.app appearance.

## 5.2 Output Drawer

Normal output drawer:

- Preferred height: 180–220 pt.
- Maximum height: approximately 220 pt in normal mode.
- Resizable only if this fits existing layout conventions.
- Scrollable.
- Supports text selection and copying.

Interactive terminal mode:

- Expand to the available height.
- Preserve the fixed 26 pt command input below it.
- Resize the terminal emulator's PTY dimensions accordingly.

Do not clear terminal state when collapsing the viewport.

## 5.3 Clear and Collapse

Provide small controls in the drawer header:

- Collapse.
- Clear visible terminal screen.

Clear must send the appropriate terminal clear operation or use SwiftTerm's terminal API. It must not restart Bash or erase shell state.

Collapsing the drawer must not terminate the shell or its foreground command.

# 6. One-Line Command Input

Create a dedicated `CommandInputField`.

Requirements:

- Exactly one line.
- Fixed height: 26 pt.
- Never grows vertically.
- No multiline editing.
- Horizontal scrolling when the command exceeds available width.
- Caret positioning and selection.
- Standard text editing and clipboard shortcuts.
- Monospaced font.
- Theme-aware appearance.

Use a custom field editor or an appropriate AppKit key-event handler.

Do not use a multiline NSTextView for command input.

## 6.1 Prompt Label

Display the current working directory.

Example:

```
~/dev/ClassicCommander $
```

Requirements:

- Monospaced font.
- Shorten paths using `~`.
- Keep the path readable.
- Update when the shell changes directory.
- Update when the active panel changes directory.
- Use the existing application theme.

The prompt label is a visual indicator, not a second shell prompt.

Configure the shell integration to avoid duplicating a normal Bash prompt in the output viewport.

# 7. Bidirectional Directory Synchronization

This is a core feature.

## 7.1 Shell → Active Panel

When the user executes:

```
cd ~/Documents
```

ClassicCommander must:

1. Detect the new shell working directory.
2. Update the command prompt label.
3. Navigate the active local panel to that directory.

Only navigate when:

```
!activeView.model.isRemote &&
!activeView.model.isInsideZip
```

Do not attempt to navigate remote panels or archive contents.

Use shell integration rather than periodically executing `pwd`.

Preferred Bash integration:

- Use `PROMPT_COMMAND`.
- Emit OSC 7 with the current working directory.
- Use SwiftTerm's directory notification callback.
- Convert the received file URL to a local URL.
- Validate the path before navigating the panel.

Do not parse arbitrary terminal output to guess the current directory.

Preserve existing user shell configuration wherever possible.

## 7.2 Active Panel → Shell

When the active panel changes directory or the user switches active panels:

1. Determine the active panel.
2. Check that the command line is enabled.
3. Check that the panel is local and not inside an archive.
4. Check that the shell is idle.
5. Synchronize the shell's working directory.

Send a properly escaped `cd` request.

Example:

```
cd -- '/Users/user/Documents/My Files'
```

Do not synchronize when the shell is executing a foreground command.

If a synchronization request arrives while the shell is busy, queue the latest requested directory and apply it when the shell next returns to its prompt.

## 7.3 Silent Synchronization

Panel-to-shell synchronization must not:

- Appear in command history.
- Be inserted into the command input.
- Be visible as a typed command.
- Create unnecessary terminal output.

Prefer a dedicated shell integration control channel, such as a named pipe/FIFO consumed by the shell's prompt hook.

Do not send a visible `cd` command through the normal PTY input if it causes the command to be echoed.

Ensure the control channel cannot block the shell or the UI.

# 8. Command History

Implement an independent `CommandHistory` component.

Requirements:

- Ordered command list.
- Skip empty and whitespace-only commands.
- Deduplicate consecutive identical commands.
- Preserve insertion order.
- Track navigation cursor.
- Maintain an unsent draft.

Behavior:

**Ctrl+K — Older command**

- First press saves current input as `draft`.
- Displays most recent command.
- Further presses navigate older commands.
- Clamp at oldest command.

**Ctrl+J — Newer command**

- Navigate toward newer commands.
- Moving past newest restores the saved draft.
- Clear navigation cursor.

Submitting a command resets navigation and draft state.

History should be maintained by ClassicCommander, not delegated to Bash's interactive history.

# 9. Filename Insertion

Implement:

```
ShellSession.escape(_ name: String) -> String
```

Use POSIX shell-safe escaping.

Prefer single-quote escaping:

```
My File.txt       → 'My File.txt'
John's File.txt   → 'John'\''s File.txt'
file.txt          → file.txt
```

Safe unquoted characters may remain unquoted.

Implement:

```
ShellSession.formatInsertion(for entries: [FileEntry]) -> String
```

Join escaped filenames with a single space.

## 9.1 Selected Entries

Use:

```
activeView.model.operationTargets
```

This should return:

- All marked entries, if any exist.
- Otherwise, the current entry.
- Exclude `..`.

## 9.2 Cmd+Enter

Handle Cmd+Enter in both:

- `CommanderView.keyDown(with:)`
- `CommandInputField` key handler.

Behavior:

1. Read selected entries from the active panel.
2. Escape their names.
3. Join them with spaces.
4. Insert at the current caret position.
5. Prepend a space if the character immediately before the caret is non-whitespace.
6. Preserve existing text after the caret.
7. Move caret after the inserted text.
8. Focus the command input.

This must work regardless of whether focus was originally in the panels or command input.

Do not automatically submit the command.

# 10. Keyboard Shortcuts

Add:

```
case toggleCommandLine
case focusCommandLine
```

to `CommandAction`.

Standard bindings:

```
.focusCommandLine: [
    KeyCombo(KeyCode.j, .control),
    KeyCombo(KeyCode.down, .control)
]
```

Toggle:

```
.toggleCommandLine: []
```

## Shortcut table

| Shortcut  | Context              | Action                               |
| --------- | -------------------- | ------------------------------------ |
| Ctrl+J    | Panels               | Focus command input                  |
| Ctrl+Down | Panels               | Focus command input                  |
| Ctrl+K    | Command input        | Previous command                     |
| Ctrl+J    | Command input        | Next command                         |
| Cmd+Enter | Panels               | Insert selected filenames            |
| Cmd+Enter | Command input        | Insert selected filenames            |
| Return    | Command input        | Execute command                      |
| Esc       | Command input        | Return to panels                     |
| Ctrl+C    | Running command      | Send interrupt                       |
| Esc       | Interactive terminal | Normal terminal/application behavior |

Ctrl+J must have context-sensitive behavior.

When the command input is focused, it must navigate newer history rather than attempting to refocus itself.

When the terminal is running an interactive application, keyboard events must be routed to that application.

# 11. Settings

File:

`Sources/App/Core/Settings.swift`

## 11.1 DisplayOptions

Add:

```
public var showCommandLine: Bool = false
```

Decode:

```
self.showCommandLine = Self.decodeBool(
    c,
    .showCommandLine,
    default: false
)
```

Legacy settings must remain valid.

## 11.2 OperationOptions

Add:

```
public var commandLineShell: String = "/usr/bin/env bash"
```

Decode with the same fallback when missing or empty.

## 11.3 Options Window

File:

`Sources/App/Presentation/OptionsWindowController.swift`

Display page:

- Add checkbox: `Show command line`.
- Synchronize from settings.
- Save to `working.display.showCommandLine`.

Operation page:

- Add text field: `Command line shell`.
- Placeholder: `/usr/bin/env bash`.
- Synchronize from settings.
- Trim whitespace when saving.
- Store `/usr/bin/env bash` when empty.

## 11.4 View Menu

File: `AppDelegate.swift`

Add `Command Line` to the View menu toggle array.

State accessor:

```
{ _, d in d.showCommandLine }
```

The menu item must toggle visibility and persist the setting through the existing settings mechanism.

# 12. CommanderView Integration

File:

`Sources/App/Presentation/CommanderView.swift`

Add:

```
public let commandLineView = CommandLineView()
```

Add it as a subview.

## 12.1 Settings Application

In `applySettingsToChrome(oldValue:)`:

- Update theme.
- Update visibility.
- Start/stop the shell as required.
- Restart only when shell configuration changes.
- Preserve the shell when switching panels.
- Avoid unnecessary restarts when unrelated settings change.

## 12.2 Layout

Preserve the existing layout system.

Calculate:

```
let barHeight =
    settings.display.showFunctionKeyBar
    ? FunctionKeyBar.height
    : 0

let cmdHeight =
    settings.display.showCommandLine
    ? commandLineView.preferredHeight
    : 0
```

Position:

```
Panel area
Command line
Function key bar
```

The command line must sit immediately above the function key bar.

Panel height must be reduced by:

```
barHeight + cmdHeight
```

When interactive terminal mode is active, increase the terminal viewport's internal height without changing the command input's height.

# 13. Process Interruption and Shutdown

Ctrl+C must interrupt the foreground command without killing Bash.

Use the PTY's normal interrupt mechanism:

- Send the appropriate Ctrl+C input (`0x03`) through the terminal.
- Let the PTY line discipline deliver SIGINT to the foreground process group.

Do not kill the entire shell process group indiscriminately.

Verify:

- Ctrl+C interrupts `sleep 100`.
- Bash remains alive.
- The next command can be executed.
- Ctrl+C works inside interactive applications.

On shutdown:

- Terminate the shell cleanly.
- Close PTY resources through SwiftTerm.
- Remove temporary shell integration resources.
- Remove FIFO/control-channel resources.
- Avoid orphaned child processes.

# 14. Sandbox and Filesystem Access

Inspect the application's existing App Sandbox configuration before implementation.

SwiftTerm's local process implementation documents filesystem and process restrictions when the App Sandbox is enabled.

Do not silently disable the App Sandbox.

Determine whether the existing application can support a fully functional local shell under its current distribution and security model.

If necessary, document the limitations and present the implementation options before changing signing or sandbox capabilities.

Filesystem access through security-scoped bookmarks and panel access must not be assumed to grant unrestricted shell access.

# 15. Suggested File Organization

Follow existing project conventions, but aim for:

```
Sources/App/
│
├── Core/
│   ├── Settings.swift
│   ├── KeyBindings.swift
│   ├── ShellSession.swift
│   ├── ShellHistory.swift
│   └── ShellIntegration.swift
│
└── Presentation/
    ├── CommanderView.swift
    ├── CommandLineView.swift
    ├── CommandInputField.swift
    ├── TerminalViewport.swift
    └── OptionsWindowController.swift

Tests/AppTests/
│
├── CommandHistoryTests.swift
├── ShellEscapingTests.swift
├── ShellSessionTests.swift
├── ShellSettingsTests.swift
└── CommandLineIntegrationTests.swift
```

The shell engine and history logic should be testable independently of AppKit wherever practical.

# 16. Testing Requirements

## 16.1 Settings

- `showCommandLine` defaults to false.
- Legacy JSON decodes without errors.
- `commandLineShell` defaults correctly.
- Empty shell configuration falls back to Bash.
- Saving and reloading preserves settings.

## 16.2 History

- Empty commands are ignored.
- Consecutive duplicates are ignored.
- Older/newer navigation works.
- Unsent draft is restored.
- Navigation clamps at boundaries.

## 16.3 Escaping

Test:

```
file.txt
My File.txt
John's File.txt
file (1).txt
file&test.txt
file;test.txt
$(touch unwanted)
```

Verify that filenames are inserted as literal arguments and cannot execute unintended shell expressions.

## 16.4 Shell Persistence

Run sequential commands:

```
cd /tmp
pwd
```

```
export TEST_VALUE=123
echo "$TEST_VALUE"
```

```
alias testalias='echo working'
testalias
```

Verify state persists.

## 16.5 Directory Synchronization

Test:

- Shell `cd` updates active local panel.
- Panel navigation updates shell.
- Active panel switching updates shell.
- Remote panels do not trigger synchronization.
- Archive navigation does not trigger synchronization.
- Paths containing spaces work.
- Synchronization does not enter command history.
- Synchronization does not appear in terminal output.
- Directory requests are deferred while a foreground command runs.

## 16.6 Interactive Applications

These are mandatory manual acceptance tests:

```
vi /tmp/classiccommander-test.txt
```

Verify:

- Opens correctly.
- Cursor movement works.
- Text editing works.
- Saving works.
- Quitting returns to ClassicCommander.
- Command input is restored.
- Shell state remains intact.

Also test:

```
nano /tmp/classiccommander-test.txt
top
less /etc/hosts
sleep 30
```

Verify Ctrl+C interrupts `sleep 30` and leaves Bash running.

## 16.7 UI

Verify:

- Command input is always 26 pt.
- Command input never becomes multiline.
- Terminal viewport expands and collapses correctly.
- Panels never overlap the command line.
- Function key bar remains correctly positioned.
- Theme changes apply.
- Hiding the command line does not leave orphaned processes.
- Re-enabling the command line starts a new session.
- Changing shell configuration restarts the session cleanly.

# 17. Acceptance Criteria

The implementation is complete only when all of the following are true:

- Command line is optional and disabled by default.
- Command input is permanently single-line and 26 pt high.
- Bash is the default shell.
- Shell configuration is editable in Settings.
- One persistent shell session is maintained.
- Shell state persists between commands.
- Ordinary command output is displayed correctly.
- ANSI colors and terminal escape sequences work.
- Interactive applications work correctly.
- Terminal viewport expands for interactive applications.
- Terminal viewport collapses when the shell returns to its prompt.
- Command input remains visible during interactive applications.
- Directory synchronization works in both directions.
- Remote and archive panels are excluded from synchronization.
- Silent directory synchronization works.
- Command history works.
- Unsent drafts are preserved.
- Filename insertion works with marked and unmarked entries.
- Shell escaping is safe.
- Keyboard shortcuts work in their respective contexts.
- Ctrl+C interrupts foreground commands without killing Bash.
- Shell shutdown and restart are clean.
- Existing application functionality is unaffected.
- All existing and new tests pass.
- Application builds for macOS 12.7.

# 18. Implementation Workflow

Work in the following order:

**Phase 1 — Dependency and proof of concept**

- Inspect SwiftTerm compatibility.
- Add the dependency.
- Embed `LocalProcessTerminalView` in a temporary test view.
- Launch Bash.
- Verify command input can be sent to the same PTY.
- Verify interactive `vi` works.
- Verify resizing works.

Do not proceed until this works.

**Phase 2 — Shell infrastructure**

- Implement `ShellSession`.
- Implement process lifecycle.
- Implement shell configuration parsing.
- Implement Bash shell integration.
- Implement directory notifications.
- Implement silent directory synchronization.

**Phase 3 — Command line UI**

- Implement `CommandLineView`.
- Implement the fixed-height input field.
- Implement the terminal viewport.
- Implement output drawer behavior.
- Implement interactive mode transitions.
- Apply ClassicCommander theme.

**Phase 4 — Settings and layout**

- Implement DisplayOptions and OperationOptions.
- Implement Options UI.
- Implement View menu toggle.
- Integrate with CommanderView layout.

**Phase 5 — Keyboard interaction**

- Implement focus handling.
- Implement command history.
- Implement filename insertion.
- Implement Ctrl+C and Esc behavior.

**Phase 6 — Testing and hardening**

- Add unit tests.
- Add integration tests.
- Run the full existing test suite.
- Run manual interactive terminal tests.
- Verify macOS 12.7 compatibility.
- Inspect for leaked processes and resources.

# 19. Final Instructions to the Implementing Agent

Do not stop after producing a design or architectural proposal.

Implement the complete feature in the existing repository.

Work incrementally, build after each major phase, and fix compilation errors before proceeding.

Do not introduce unnecessary abstractions or dependencies.

Do not replace working application components just to simplify integration.

Do not fake terminal support using captured stdout and stderr. A proper PTY-backed terminal emulator is mandatory.

Do not use a second Bash process for interactive applications.

Do not compromise the single-line command input requirement.

If a requirement conflicts with the existing architecture or a SwiftTerm API limitation, investigate the actual implementation and document the issue. Do not silently omit functionality.

At completion:

1. List all files created and modified.
2. Explain the architecture implemented.
3. Report any deviations from this specification.
4. Report the exact SwiftTerm version selected.
5. Report macOS deployment compatibility.
6. Run `swift test` or the repository's existing test script.
7. Report test results.
8. Provide any remaining manual verification steps.

**Definition of done:** I can use ClassicCommander exactly as before, but I can also type normal Bash commands into its permanent one-line command input, execute them in a persistent shell, and run fully interactive terminal applications such as `vi` without leaving ClassicCommander.

One technical detail worth highlighting: SwiftTerm's `LocalProcessTerminalView` already provides the local PTY-backed process integration, including current-directory and process lifecycle callbacks. That is why this specification avoids implementing another PTY engine.&#x20;



Hey, Claude! implement Phase 1 first and demonstrate `vi` working before you build the rest.