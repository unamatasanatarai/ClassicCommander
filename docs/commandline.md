# **ClassicCommander — Integrated Command Line Specification for macOS**

**Goal:** Reproduce the actual Total Commander command-line experience in ClassicCommander, adapted to macOS.

This is a specification of the functionality, not a redesign into a terminal application.

The fundamental principle remains:

**ClassicCommander is a file manager with an integrated command launcher, not a terminal emulator with a file manager attached.**

The implementation should use native macOS capabilities and system executables wherever possible. No third-party applications, shell frameworks or external terminal applications should be required.

## **1. Product definition**

The command line is a single-line input integrated into the bottom of the ClassicCommander window.

It allows users to:

- Execute system commands.
- Launch graphical applications.
- Launch interactive console applications.
- Execute scripts.
- Navigate directories.
- Execute ClassicCommander internal commands.
- Pass filenames, paths and selected files to external programs.
- Recall previously executed commands.
- Use command completion.
- Access the operating system without leaving ClassicCommander.

It is not a permanently embedded shell or terminal.

## **2. UI specification**

[Baixar Total Commander para Windows e Android, APK | Gizmodo](https://images.openai.com/static-rsc-4/aLAB7xaJ4Kfiwetn2vojR9QIRb97AEVGqXzylB3Cv1KmQu57wiVfXucmHl8ZTGJfbG_Im0dEkDO-0oWbGL7OInSaM0Nz2U2eJxaI0kzBjdS5WHNy9qSuv-ZcZ_nXtwfGnsi_QMQJCRJPxG6AkBqdFNtGFpurcB4l-KjP8Yh5qfE?purpose=inline)

[gizmodo.com.br](https://www.gizmodo.com.br/baixar/total-commander?utm_source=chatgpt.com)

The command line consists of:

1. Command input.
2. Command history dropdown.
3. Autocomplete suggestions.
4. Execution mechanism.
5. Optional terminal output window when an interactive console process needs it.

The command input is always exactly one line.

CLASSICCOMMANDER — BOTTOM COMMAND LINE

/Users/me/Projects

›

**git status**

Single-line native input. No permanent terminal output area.

The command line must be:

- Available from the main file-manager window.
- Configurable as visible or hidden.
- Keyboard accessible.
- Integrated with both file panels.
- Independent of the terminal process lifecycle.

# **3. Command execution model**

ClassicCommander must distinguish between three execution categories.

**A. ClassicCommander internal commands**

Handled internally

Commands that operate on ClassicCommander itself.

**B. External graphical applications**

Native macOS launch

Applications such as TextEdit, Xcode, Safari and other GUI applications.

**C. Shell commands and console programs**

System shell

Commands such as `ls`, `git`, `python3`, `vim`, `ssh`, `find` and scripts.

The application must not attempt to implement its own shell language.

Use the system's `/bin/bash` and `/bin/zsh` as available shell executables. Default to the user's configured login shell, with Bash available as an explicit option.

The command line itself is independent of which shell is configured.

## **4. How commands are executed**

The implementation should reproduce Total Commander's execution model, rather than introducing a permanent Bash session.

### **Normal execution — Enter**

When the user presses Enter:

1. ClassicCommander checks whether the command is an internal command.
2. If not, it resolves the external command.
3. It determines the execution mode.
4. It executes the command using the appropriate native macOS mechanism.
5. It returns control to the file manager.

For ordinary noninteractive commands, use a native process runner based on Foundation's `Process`.

For commands requiring shell syntax, use the configured shell:

```
/bin/zsh -c 'command'
```

The process working directory must initially be the active panel's directory.

Capture:

- Standard output.
- Standard error.
- Exit status.

Display command output in a temporary native output window, rather than opening Terminal.app for every simple command.

Examples:

```
ls -la
pwd
find . -name "*.swift"
git status
du -sh *
```

The output window should close automatically when dismissed, or according to a configurable behavior.

### **Keep console open — Shift+Enter**

This should reproduce Total Commander's Shift+Enter behavior.

On macOS, use Apple's built-in Terminal.app.

For example, the user enters:

```
git status
```

And presses Shift+Enter.

Expected behavior:

1. ClassicCommander launches Terminal.app.
2. Terminal opens a new window.
3. The configured shell executes the requested command.
4. The command output remains visible.
5. The user can execute further commands.
6. The user closes the Terminal window when finished.

This is the macOS equivalent of keeping the CMD window open.

Use AppleScript through macOS Automation or another supported native launch mechanism to instruct Terminal.app to execute the command.

Do not require iTerm2, Alacritty, Kitty or any other third-party terminal application.

## **5. Execution scenarios**

These are the required behaviors.

### **Scenario A — Listing directory contents**

User enters:

```
ls -la
```

Presses Enter.

Expected behavior:

- Execute `ls` in the active panel directory.
- Capture stdout and stderr.
- Display the result in a temporary output window.
- Return control to ClassicCommander.

[iTerm2 vs Plain Old Terminal - Which One Is The Best? - Software Development - Articles - Jey Geethan](https://images.openai.com/static-rsc-4/xxUseXMJKpdOtxatK7ZiYIIruiMJoejQdi2iNrE6Ti4T-R4jNloKfXc61c0i6ALp25grsCcHBEky1uFZzNN2y3j8wYLVgszHJYrimXVxl7XlrjbGXnFPVL3h7EFVkakH7etWgZbW047tvUgmjJvg3A_xO1R7nlaPkgcadr1YV8U?purpose=inline)

[jeygeethan.com](https://www.jeygeethan.com/articles/software-development/iterm2-vs-plain-old-terminal-which-one-is-the-best?utm_source=chatgpt.com)

If the user presses Shift+Enter instead:

- Open Terminal.app.
- Execute `ls -la`.
- Leave the Terminal window open.

### **Scenario B — Change directory**

User enters:

```
cd ~/Documents
```

Presses Enter.

Expected behavior:

1. ClassicCommander recognizes `cd` as an internal command.
2. It expands the path.
3. It navigates the active panel.
4. It refreshes the panel.
5. It does not open Terminal.app.

Support:

```
cd ..
cd ~
cd /
cd /Users/me/Documents
cd -
```

`cd -` should navigate to the previous directory of the active panel.

**Important:** `cd` changes the file manager's panel location. It does not establish a persistent working directory for future commands.

### **Scenario C — Open a graphical editor**

User enters:

```
open -a TextEdit README.md
```

Presses Enter.

Expected behavior:

- macOS launches TextEdit.
- The requested document opens.
- ClassicCommander stays open.
- No terminal window is required.

[MacSparky - Blog - The Joy of Text](https://images.openai.com/static-rsc-4/rXeCsAVeBcRt2qDkcQuUH4N_7lXfBb2bekqzpsHFH1cRNZiXq7GfFyioomqg8Q4HR8EFQqSZOq7UE5dbCAUk1wDsAwy8q2ns_lw598I7JgmKUrCJmt1PGfHKHP6K_6rdIRlf01Vqoxu6VnRoM4MDbfnC998Ww1c1yKOUqD6OWLo?purpose=inline)

[macsparkytrial.squarespace.com](https://macsparkytrial.squarespace.com/blog/2011/2/10/the-joy-of-text.html?utm_source=chatgpt.com)

Also support:

```
open .
open README.md
open -a Xcode .
open -a Safari https://apple.com
```

Use macOS Launch Services and `open` for normal graphical application launching.

### **Scenario D — Open a graphical application directly**

User enters:

```
/Applications/Calculator.app
```

The application should recognize that the target is an application bundle and launch it using the native macOS application-launching mechanism.

Also support application executables and paths when valid.

The implementation must distinguish application bundles from ordinary command-line executables.

### **Scenario E — Open an interactive console editor**

User enters:

```
vim README.md
```

Presses Enter.

Expected behavior:

1. ClassicCommander recognizes that Vim requires an interactive terminal.
2. It opens Terminal.app.
3. Vim starts in the active panel's directory.
4. The user edits the file.
5. The user exits Vim.
6. Terminal remains available according to its normal behavior.
7. ClassicCommander remains usable.

[Steps To Edit A File In Vim Editor on Mac | Code2care](https://images.openai.com/static-rsc-4/P4t9PZtA6a17V8KYM1mLLHDS-isjQoEDfQ1cBxFIstSCmqeb_cDKB03PUAujKq8Xe_gePxIW__oDfuHlo8O5Pk5vYouGUW3hereBvq5BuZV_EqmNowpedQYJqb4IovuRe_O4ms0cidmc29sbwUYOLWSL0c0_AU30bcw1dQCEo7A?purpose=inline)

[code2care.org](https://code2care.org/howto/steps-to-edit-a-file-in-vim-mac/?utm_source=chatgpt.com)

Other examples:

```
nano README.md
vi config.json
less README.md
top
htop
```

`htop` is an optional user-installed executable, not a required dependency.

### **Scenario F — Open an interactive interpreter**

User enters:

```
python3
```

Expected behavior:

- Launch Terminal.app.
- Start Python interactively.
- Allow the user to enter Python commands.
- Keep the interpreter running until exit.

Example:

```
>>> print("Hello from ClassicCommander")Hello from ClassicCommander>>> exit()
```

The same applies to:

```
node
irb
sqlite3 database.sqlite
```

However, distinguish interactive and noninteractive execution:

```
python3 script.py
```

This can execute through the normal process runner if it does not require terminal interaction.

### **Scenario G — Open a shell**

User enters:

```
zsh
```

Expected behavior:

- Open Terminal.app.
- Start an interactive Zsh session.
- Allow normal shell interaction.
- Preserve the session until the user exits.

Also support:

```
bash
```

```
/bin/zsh
```

```
/bin/bash
```

The user should be able to work with the normal macOS shell environment.

### **Scenario H — Execute scripts**

User enters:

```
./deploy.sh
```

Expected behavior:

- Execute in the active panel directory.
- Display stdout and stderr.
- Return the exit status.
- Handle executable permissions correctly.
- Allow scripts to be executed through their interpreter when necessary.

Also:

```
bash deploy.sh
zsh deploy.sh
sh deploy.sh
```

### **Scenario I — Execute development tools**

Examples:

```
git status
composer install
npm install
swift build
xcodebuild
php artisan
```

Ordinary commands should execute without opening Terminal.app.

Long-running commands should have a visible running state and an option to interrupt them.

For example:

```
npm run build
```

The application must remain responsive.

If the command needs interactive input, it should be launched in Terminal.app.

### **Scenario J — SSH**

User enters:

```
ssh user@server
```

Expected behavior:

- Open Terminal.app.
- Start SSH interactively.
- Support password/passphrase prompts.
- Support keyboard interaction.
- Support Ctrl+C and terminal escape sequences.

Do not attempt to handle SSH password prompts inside the normal command output window.

## **6. Execution-mode detection**

This is an important macOS-specific requirement.

Unlike Windows, macOS does not provide a simple executable subsystem classification that tells ClassicCommander whether an executable requires a console.

Therefore, the application needs an execution-mode resolver.

**User command**

**Resolve execution mode**

**Noninteractive**

ls, git status, find, grep

**Native Process**

Captured output

**Interactive**

vim, ssh, python, top

**Terminal.app**

Interactive session

The resolver should use:

1. Explicit user preference.
2. Known interactive command registry.
3. Command-specific execution configuration.
4. User-defined execution rules.

Examples of known interactive commands:

```
vim
vi
nano
less
more
top
ssh
telnet
python3 (without script arguments)
node (without script arguments)
bash
zsh
```

Do not rely exclusively on executable names. An executable may behave interactively depending on its arguments.

Provide three execution modes:

| Mode      | Behavior                                   |
| --------- | ------------------------------------------ |
| Automatic | ClassicCommander determines execution mode |
| Normal    | Execute using native process runner        |
| Terminal  | Always open Terminal.app                   |

The user must be able to override automatic detection.

# **7. Internal ClassicCommander commands**

ClassicCommander must have its own internal command system, independent of the shell.

Use the familiar `cm_` naming convention.

Examples:

| Command                          | Operation                     |
| -------------------------------- | ----------------------------- |
| `cm_Copy`                        | Copy selected files           |
| `cm_Move`                        | Move selected files           |
| `cm_RenameOnly`                  | Rename selected files         |
| `cm_Delete`                      | Delete selected files         |
| `cm_MakeDir`                     | Create directory              |
| `cm_Refresh`                     | Refresh active panel          |
| `cm_SwitchToNextTab`             | Switch to next tab            |
| `cm_SwitchToPreviousTab`         | Switch to previous tab        |
| `cm_ShowCmdLineHistory`          | Display command history       |
| `cm_ClearCmdLine`                | Clear command input           |
| `cm_AddFileNameToCmdline`        | Insert filename under cursor  |
| `cm_AddPathAndFileNameToCmdline` | Insert full path and filename |

Internal commands must execute directly inside ClassicCommander.

They must never be passed to Zsh or Bash.

## **User-defined commands**

Support user-defined commands with the `em_` prefix.

For example:

```
em_myeditor
```

Configuration:

```
Command: /Applications/MyEditor.app
Parameters: %P%N
```

The user can then execute:

```
em_myeditor
```

And ClassicCommander launches the editor with the current file.

User-defined commands should support:

- External application paths.
- Command-line arguments.
- Source and target panel parameters.
- Selected files.
- Working directory configuration.
- Execution mode selection.
- Optional sequences of internal commands.

Provide a Command Browser for creating, editing, deleting and testing user-defined commands.

# **8. File manager integration and parameter substitution**

This is one of the most important parts of the specification.

ClassicCommander must allow the command line to use information from both file panels.

The application should maintain a command context containing:

```
activePanel
inactivePanel
activeDirectory
inactiveDirectory
activeFile
inactiveFile
selectedFiles
inactiveSelectedFiles
```

## **8.1 Filename insertion**

Shortcut:

Ctrl + Enter

Insert the filename under the cursor in the active panel.

Example:

```
open -a TextEdit 
```

After pressing Ctrl+Enter:

```
open -a TextEdit README.md
```

The command must not execute automatically.

## **8.2 Full path insertion**

Shortcut:

Ctrl + Shift + Enter

Example:

```
/Users/me/Projects/ClassicCommander/README.md
```

Insert the absolute path of the file under the cursor.

## **8.3 Active panel path insertion**

Shortcut:

Ctrl + P

Insert:

```
/Users/me/Projects/ClassicCommander/
```

## **8.4 Inactive panel path insertion**

Provide an additional configurable shortcut for inserting the inactive panel's directory.

## **8.5 Multiple selected files**

Suppose the active panel contains:

```
file1.txt
file2.txt
file3.txt
```

The user enters:

```
cat 
```

Then invokes selected-file insertion.

Result:

```
cat file1.txt file2.txt file3.txt
```

Every inserted path must be escaped correctly for the configured shell.

For example, a file named:

```
My Project (Final).txt
```

Must be inserted as:

```
'My Project (Final).txt'
```

Never insert raw filenames without proper shell quoting.

## **8.6 Parameter substitution**

Support Total Commander-style parameter macros in user-defined commands.

| Parameter | Meaning                                      |
| --------- | -------------------------------------------- |
| `%P`      | Active/source panel path                     |
| `%T`      | Inactive/target panel path                   |
| `%N`      | Filename under cursor in active panel        |
| `%M`      | Filename under cursor in inactive panel      |
| `%S`      | Selected files in active panel               |
| `%R`      | Selected files in inactive panel             |
| `%L`      | Temporary file containing selected filenames |
| `%F`      | Filename without full path                   |
| `%O`      | Filename without extension                   |
| `%E`      | File extension                               |
| `%C`      | Filename under cursor                        |
| `%%`      | Literal `%`                                  |

Unlike Windows, macOS filenames are not subject to the 8.3 filename limitation. Do not introduce short-filename behavior merely for compatibility.

### **Example: Compare directories**

User-defined command:

```
em_compare
```

Executable:

```
/usr/bin/diff
```

Arguments:

```
-r %P %T
```

Execution result:

```
diff -r "/Users/me/Projects/A" "/Users/me/Projects/B"
```

### **Example: Open selected files**

User-defined command:

```
em_openselected
```

Executable:

```
/usr/bin/open
```

Arguments:

```
%S
```

All selected files are passed to macOS Launch Services.

### **Example: Create an archive**

User-defined command:

```
em_archive
```

Executable:

```
/usr/bin/ditto
```

Arguments:

```
-c -k -rsrc %S archive.zip
```

The implementation must handle multiple selected files correctly and avoid treating the entire parameter string as one argument.

## **8.7 Large selections**

Do not rely on unlimited command-line argument length.

For large selections:

- Create a temporary list file.
- Pass its path using `%L`.
- Support UTF-8 filenames.
- Ensure temporary files are cleaned up.
- Provide a documented format for list-file contents.

# **9. Command history**

ClassicCommander must maintain its own history independently of Terminal.app and the configured shell.

[Command prompt hotkeys in Windows 8 and Windows 7](https://images.openai.com/static-rsc-4/ZKHCmEoqrfphWwxUifdymkckKci0qBOGkMlVHZhM7on5Zi9rMLhtc8o5sHT8qIyZpTB-nI-FkN8hKDYsUFZyqnNRBT3R4xD4-3m3eCce9gMEwIYuiNajMqoRVZTnPHJcIHOz31g_oChfVFRyyFVDoROdlP8ZddsSl7708QVeSns?purpose=inline)

[winaero.com](https://winaero.com/command-prompt-hotkeys-in-windows-8-and-windows-7/?utm_source=chatgpt.com)

Requirements:

1. Store previously executed commands.
2. Preserve history across application restarts.
3. Avoid recording empty commands.
4. Avoid consecutive duplicates.
5. Allow editing recalled commands.
6. Allow executing previous commands again.
7. Support configurable history limits.
8. Provide a Clear History operation.
9. Keep internal commands in history.
10. Do not record individual commands typed inside Terminal.app.

Recommended shortcuts:

| Shortcut  | Operation                                         |
| --------- | ------------------------------------------------- |
| Alt+F8    | Open command history                              |
| Ctrl+Down | Open history dropdown                             |
| Up        | Previous command                                  |
| Down      | Next command                                      |
| Escape    | Close dropdown / clear input according to context |

History should be stored in ClassicCommander's own preferences or application support directory.

It must not depend on `.zsh_history` or `.bash_history`.

# **10. Autocomplete**

Implement native command-line completion.

Three completion categories are required.

**A. Executable completion**

Input:

```
git sta
```

Tab:

```
git status
```

**B. Filename completion**

Input:

```
open README
```

Tab:

```
open README.md
```

**C. Directory completion**

Input:

```
cd ~/Doc
```

Tab:

```
cd ~/Documents/
```

Requirements:

- Tab requests completion.
- Repeated Tab displays alternatives.
- Preserve the current cursor position.
- Support spaces and special characters.
- Support absolute and relative paths.
- Support `~` expansion.
- Support shell quoting.
- Never execute commands during completion.
- Provide configurable completion behavior.

Use the configured shell's native completion capabilities where appropriate, supplemented by ClassicCommander's own file-panel-aware completion.

The completion system must not require third-party shell plugins such as Oh My Zsh.

# **11. Keyboard shortcuts and focus**

The command line should be usable without a mouse.

Recommended default bindings:

| Shortcut         | Operation                                    |
| ---------------- | -------------------------------------------- |
| Ctrl+J           | Focus command input                          |
| Ctrl+Down        | Open command history                         |
| Enter            | Execute command                              |
| Shift+Enter      | Execute in Terminal.app                      |
| Ctrl+Enter       | Insert filename under cursor                 |
| Ctrl+Shift+Enter | Insert full filename path                    |
| Ctrl+P           | Insert active panel path                     |
| Ctrl+T           | Insert inactive panel path                   |
| Up / Down        | Navigate command history                     |
| Tab              | Autocomplete                                 |
| Escape           | Cancel/clear current input or close dropdown |

Bindings must be configurable.

### **Keyboard focus behavior**

When the user types while a file panel has focus, ClassicCommander should respect its Quick Search configuration.

If Quick Search is disabled or the command-line activation behavior is configured, typing can redirect focus to the command line.

The user must be able to switch between:

- Left panel.
- Right panel.
- Command input.
- Command history.
- Output window.

No keyboard shortcut should unexpectedly send text to a background process.

# **12. Working directory behavior**

The active panel determines the working directory for normal command execution.

Example:

Left panel:

```
/Users/me/Projects
```

Right panel:

```
/Users/me/Backup
```

The left panel is active.

User enters:

```
pwd
```

Expected result:

```
/Users/me/Projects
```

If the user switches to the right panel and executes:

```
pwd
```

Expected result:

```
/Users/me/Backup
```

The same applies to:

```
ls
find .
du -sh *
git status
```

The command execution environment must use the active panel's directory.

### **Directory rules**

- Resolve relative paths against the active panel.
- Expand `~` using the current user's home directory.
- Support symbolic links.
- Handle directories containing spaces.
- Handle inaccessible directories.
- Handle directories that disappear during execution.
- Preserve the panel's own navigation state.
- Never change the inactive panel unless explicitly instructed.

### **Interactive Terminal sessions**

When Shift+Enter opens Terminal.app, initialize its working directory to the active panel directory.

After that, Terminal.app owns its own working directory.

Changes made inside Terminal.app must not automatically navigate ClassicCommander's panels.

This is consistent with the original Total Commander model.

# **13. Output handling**

ClassicCommander should not permanently display terminal output.

For normal command execution, provide a temporary native output window.

**Command output**

Completed

git status

On branch main

Your branch is up to date with 'origin/main'.

Working tree clean.

Exit code: 0

Copy

Close

The output window must support:

- Multiline output.
- Standard output and standard error.
- UTF-8.
- ANSI color handling where supported.
- Text selection.
- Copying output.
- Scrolling.
- Exit status.
- Process running indication.
- Cancel/interrupt operation.

For long-running processes:

- Keep the output window open.
- Display ongoing output.
- Provide a Stop action.
- Do not freeze the main application.
- Do not terminate the process merely because the user switches windows.

The output window is not a terminal emulator. It does not support interactive applications.

Interactive applications must use Terminal.app.

## **Exit status**

Display the process exit status.

Examples:

```
Exit code: 0
```

```
Exit code: 1
```

A nonzero exit code must not automatically be interpreted as a ClassicCommander error. It is the program's exit status.

# **14. Native macOS technologies**

No third-party dependencies should be required.

| Requirement                | Native technology               |
| -------------------------- | ------------------------------- |
| Command input              | SwiftUI / AppKit                |
| Process execution          | Foundation `Process`            |
| Output capture             | `Pipe`, `FileHandle`            |
| Application launching      | `NSWorkspace` / Launch Services |
| Terminal launching         | Apple Terminal.app              |
| Terminal automation        | AppleScript / Apple Events      |
| File access                | Foundation FileManager          |
| Path handling              | Foundation URL                  |
| Settings                   | UserDefaults                    |
| History storage            | Application Support             |
| Shell execution            | `/bin/zsh`, `/bin/bash`         |
| File selection integration | ClassicCommander panel model    |

### **Important implementation restriction**

Do not introduce:

- SwiftTerm.
- iTerm2.
- Alacritty.
- Kitty.
- Oh My Zsh.
- Homebrew as a runtime dependency.
- Custom shell frameworks.
- External command interpreters.

Homebrew-installed utilities can be used if the user has them, but ClassicCommander must not require Homebrew.

**Terminal.app is an Apple-provided macOS application, not a third-party dependency.**

## **Process execution requirements**

Use Foundation `Process` for normal execution.

The process must have:

- Explicit executable URL.
- Explicit working directory.
- Controlled environment variables.
- Separate stdout/stderr handling.
- Asynchronous execution.
- Cancellation support.
- Exit status reporting.

Do not execute user input using Swift's `eval`, or construct executable arguments by unsafe string concatenation.

When invoking a shell, preserve the complete command expression as one shell command string. For file-manager-generated arguments, perform correct shell escaping.

# **15. Environment and shell configuration**

Default shell:

```
/bin/zsh
```

Allow:

```
/bin/bash
```

as an alternative.

The shell executable should be configurable.

The application should inherit the user's normal macOS environment where practical.

Support:

- PATH.
- HOME.
- USER.
- SHELL.
- Environment variables.
- Shell startup configuration.
- User-installed command-line tools.
- Aliases and shell functions where the selected execution mode supports them.

For ordinary one-shot commands, use a fresh shell invocation.

For example:

```
/bin/zsh -c 'git status'
```

This means shell state does not persist between normal command executions.

For Shift+Enter, the interactive session is owned by Terminal.app and follows the user's normal shell configuration.

Do not silently replace PATH with a minimal application-specific path.

On macOS, GUI applications may inherit a different environment from shells launched through Terminal.app. ClassicCommander should account for this when resolving executables, particularly those installed in:

```
/opt/homebrew/bin
/usr/local/bin
```

These are common locations, not guaranteed locations.

# **16. Error handling**

| Situation                          | Expected behavior                                  |
| ---------------------------------- | -------------------------------------------------- |
| Unknown command                    | Display shell error                                |
| Invalid path                       | Display error                                      |
| Permission denied                  | Display error                                      |
| Missing executable                 | Display actionable error                           |
| Nonzero exit status                | Show exit status                                   |
| Long-running process               | Keep UI responsive                                 |
| User cancels process               | Terminate appropriately                            |
| Output too large                   | Stream output without excessive memory consumption |
| Terminal.app unavailable           | Display error                                      |
| Terminal automation denied         | Explain required macOS permission                  |
| Application bundle missing         | Display launch error                               |
| Directory removed during execution | Handle gracefully                                  |
| Invalid shell configuration        | Report shell startup failure                       |

### **Process cancellation**

For a normal process:

- Attempt graceful termination.
- Escalate to termination if necessary.
- Do not leave orphaned subprocesses.
- Avoid terminating unrelated processes.

For Terminal.app sessions:

- Do not terminate the user's entire Terminal application.
- Only close or stop the session that ClassicCommander created when explicitly requested and when it can identify that session safely.

# **17. Security and permissions**

ClassicCommander executes commands with the permissions of the logged-in user.

Requirements:

- No automatic administrator privileges.
- No automatic `sudo`.
- No hidden command execution.
- No execution during autocomplete.
- No execution when inserting filenames.
- Correct filename escaping.
- Explicit user action required for execution.
- Clear distinction between internal and external commands.
- No automatic modification of shell configuration files.
- No automatic installation of command-line utilities.

macOS privacy protections must be respected.

Some directories may require Full Disk Access or other user-granted permissions.

ClassicCommander must not attempt to bypass these restrictions.

# **18. Settings specification**

Add a dedicated **Command Line** section in ClassicCommander Settings.

**Command Line**

Show command line

On

Default shell\
**Zsh**

Shell path

/bin/zsh

Initial working directory\
**Active panel**

Command history

On

Autocomplete

On

Execution mode\
**Automatic**

Keep output window open

Off

Synchronize `cd` with active panel

On

**History**

- Maximum entries: 1,000
- Clear history

  **Terminal**
- Application: Apple Terminal
- Use new window: On
- Initial directory: Active panel
- Shell: Configured shell

  **Advanced**
- Edit environment variables
- Edit execution rules
- Manage internal commands
- Manage user-defined commands

# **19. Acceptance tests**

The implementation is complete only when these scenarios work.

**Acceptance test progress**

0/45

**Command execution**

Execute ls -la and display output.

Execute pwd using the active panel directory.

Execute git status without opening Terminal.app.

Execute commands with pipes and redirection.

Execute commands containing quoted paths and spaces.

Display standard output and standard error.

Display the correct exit status.

**macOS applications**

Launch TextEdit with a document.

Launch Xcode with a project directory.

Launch Safari with a URL.

Launch Finder at the active directory.

Launch an application bundle by path.

**Interactive applications**

Run vim through Terminal.app.

Run nano through Terminal.app.

Run Python interactively.

Run Node interactively.

Run SSH interactively.

Open a persistent Zsh session using Shift+Enter.

Keep Terminal sessions independent of ClassicCommander panel navigation.

**File manager integration**

Insert filename under cursor.

Insert absolute filename.

Insert active panel path.

Insert inactive panel path.

Insert multiple selected files.

Handle spaces, quotes and special characters in filenames.

Execute a custom command using %P and %T.

Handle large selections using %L.

**Internal commands**

Execute cm_Refresh internally.

Execute cm_Copy internally.

Execute cm_SwitchToNextTab internally.

Execute an em\_ user-defined command.

Reject or report unknown internal commands correctly.

**History and autocomplete**

Recall previous commands.

Persist history across application restarts.

Open history using Alt+F8.

Complete executable names.

Complete filenames and directories.

Allow recalled commands to be edited.

**Reliability and security**

Run a long command without freezing the UI.

Cancel a running command.

Handle nonexistent executables.

Handle permission-denied errors.

Handle Terminal automation permission denial.

Avoid orphaned processes after application termination.

Never execute commands during filename insertion or autocomplete.

Reset tests

# **20. Final architectural decisions**

These decisions define the implementation and should not be changed without an explicit product decision.

| Decision                       | Specification                                 |
| ------------------------------ | --------------------------------------------- |
| Command input                  | Native, single-line field                     |
| Default shell                  | `/bin/zsh`                                    |
| Alternative shell              | `/bin/bash`                                   |
| Normal execution               | Native `Process`                              |
| Shell syntax                   | Configured shell with `-c`                    |
| Interactive programs           | Apple Terminal.app                            |
| Graphical applications         | Native macOS Launch Services                  |
| Command output                 | Temporary native output window                |
| Persistent integrated terminal | No                                            |
| Shell persistence              | Only in separately launched Terminal sessions |
| Internal commands              | Native ClassicCommander dispatcher            |
| User commands                  | `em_` registry                                |
| Filename insertion             | Native file-manager integration               |
| Parameter macros               | Total Commander-compatible syntax             |
| History                        | ClassicCommander-managed                      |
| Autocomplete                   | Native completion                             |
| Third-party dependencies       | None                                          |

## **21. Important implementation distinction**

There is one deliberate difference from the original Total Commander implementation.

Windows has a built-in console subsystem and associated console-window behavior. macOS does not provide an equivalent automatic mechanism for identifying and hosting every interactive console application.

Therefore, ClassicCommander uses two native execution mechanisms:

- `Process` plus a native output window for ordinary commands.
- Apple's Terminal.app for interactive commands.

This avoids implementing an entire terminal emulator and avoids introducing SwiftTerm or another third-party dependency.

**No permanent terminal panel. No custom shell. No external terminal dependency.**

The result should feel like Total Commander's command line, while behaving naturally on macOS.


### **External Apps → Terminal**

- **Default and permanent fallback:** Apple's Terminal.app.
- **Selectable terminal:** Users can choose another supported terminal emulator from a Preferences dropdown (e.g. Alacritty).
- **Custom arguments:** Allow configuring launch arguments, including a `{dir}` placeholder for the active panel's directory.
- **Fallback behavior:** If the selected emulator is unavailable or cannot be launched, automatically use Terminal.app.
- **No third-party dependency:** ClassicCommander must work without Alacritty or any other external terminal installed.

If the selected terminal is unavailable, ClassicCommander uses Terminal.app.

One important detail: the fallback MUST be independent of the selected terminal's arguments. Terminal.app needs its own launch implementation rather than blindly receiving the selected terminal's arguments.