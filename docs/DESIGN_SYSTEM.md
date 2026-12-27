# ClassicCommander Design System — Forms, Alerts, Inputs

**Status: mandatory.** Every person and every AI/LLM coding agent that adds or changes a window,
dialog, alert, form, input or status message in ClassicCommander follows this document. A change
that breaks a **MUST** rule is not done, however well it works.

Keywords: **MUST** / **MUST NOT** = hard rule. **SHOULD** = default; deviate only with a code
comment explaining why. **MAY** = allowed.

The system is already implemented in code. Most of this document is "use the thing that exists":

| Concern | Source of truth |
|---|---|
| **Every form control** (fields, numbers, pickers, selects, buttons, toggles, labels, notes…) | [`Components/`](../Sources/App/Presentation/Components/) (`UI`, `NumberField`, `PickerField`, `TextArea`) |
| Colours, layout tokens, button styling, tab order | [`AppWindows`](../Sources/App/Presentation/AppWindows.swift) |
| Square controls, focus border, control height | [`SquareControls`](../Sources/App/Presentation/SquareControls.swift) |
| Alerts, sheets, file panels, menus, clipboard, launches | [`Modal`](../Sources/App/Presentation/Modal.swift) |
| Theme colours (accent etc.) | [`Theme`](../Sources/App/Core/Theme.swift), [`ThemeAppKit`](../Sources/App/Presentation/ThemeAppKit.swift) |
| Visual check of every window | [`UIGallery`](../Sources/App/Presentation/UIGallery.swift) |

If a rule here and the code disagree, the code in those files wins. Fix this document in the same change.

**Screenshots** in this document are rendered from the real dialog code, offscreen, in light and dark:
`make docs-screenshots` (see [`tools/doc-screenshots`](../tools/doc-screenshots/RenderDocScreenshots.swift)).
Re-run it whenever you change the look of a control, form or alert, and commit the PNGs with the change.

### The form-controls library (read this first)

Every control in the "All Controls" showcase (§3.1) is built by one module in
[`Sources/App/Presentation/Components`](../Sources/App/Presentation/Components/). Windows **MUST** build
their controls there and nowhere else; a test (`ComponentTests`, "no window builds a form control by
hand") fails the build when a window calls `NSTextField(labelWithString:)`, `NSButton(checkboxWithTitle:)`,
`NSStepper()`, `NSButton(title: ">>")`, `NSPopUpButton()` and the like itself.

| Control | Module |
|---|---|
| Label, wrapping label, heading (13 semibold), secondary, error, help note (11 pt), monospaced, status dot | `UI.label`, `UI.wrappingLabel`, `UI.heading`, `UI.secondaryLabel`, `UI.errorLabel`, `UI.note`, `UI.monoLabel`, `UI.statusDot` |
| Text, password, search, combo box, date | `UI.textField`, `UI.secureField`, `UI.searchField`, `UI.comboBox`, `UI.dateField` |
| **Number with arrows** (one control) | `NumberField(range:step:decimals:width:…)` |
| **Field with `>>`** (one control) | `PickerField(field:tooltip:target:action:width:)` |
| **Text area** (one control) | `TextArea(_:width:height:monospaced:)` |
| Select, pull-down, checkbox, radio, segments | `UI.select`, `UI.pullDown`, `UI.checkbox`, `UI.radio`, `UI.segments` |
| Button, primary (Return), cancel (Esc), `>>`, icon, plain icon, toggle | `UI.button`, `UI.primaryButton`, `UI.cancelButton`, `UI.pickerButton`, `UI.iconButton`, `UI.plainIconButton`, `UI.toggle` |
| Progress bar, busy bar, spinner, colour well | `UI.progressBar(value:)` (`nil`: busy), `UI.spinner`, `UI.colorWell` |
| Separator, tabs, titled box, row, form grid | `UI.separator`, `UI.tabView`, `UI.titledBox`, `UI.row`, `UI.formGrid` |
| **Dialog button row** (others — space — Cancel, Primary; one control) | `ButtonRow(leading:cancel:primary:)` |
| **List** (table or outline, columns, bordered scroll view; one control) | `ListView(table:columns:header:rowHeight:…)` |
| Page list (a dialog's sidebar), queue job card | `PageList`, `QueueJobCell` |
| Menus (pop-up, context) | `Modal.popUp…` (drawn by `HeldMenu`) |

- A control that needs to be wider takes `width:` (exactly) or `minWidth:` (at least). Nothing takes a height.
- A list shows every column: `ListView` sizes the columns itself (AppKit's autoresizing is off). Whenever
  the list gets a width, each column starts from its intended width (as built, or as the user dragged
  it); too wide together, they shrink in proportion (none below its minimum); spare room goes where the
  table's autoresizing style says (first column, last column, or all that grow). A column the user
  widens past the edge can be scrolled to. Only a dump that scrolls sideways (`horizontalScroller: true`)
  opts out.
- Lists have two row heights: `AppWindows.Layout.rowHeight` (22, the default) and `compactRowHeight` (18,
  long file lists: Synchronize, Find Files results, Multi-Rename). Another height only when the rows hold
  something taller (key pills and file icons: 26; queue cards: 68), with a comment saying so.
- A composite (`NumberField`, `PickerField`) is **one control**: enable, disable, read and set it as a
  whole; `AppWindows.setTabOrder` visits its parts; form rows line up on its text.
- A control the library lacks is added to the library (with its test and its showcase row), not built
  in the window.
- A dialog's buttons are a `ButtonRow(leading:cancel:primary:)`: other actions, a status or an option on
  the left, flexible space, Cancel, the primary rightmost. It sets Return and Esc and the minimum widths.
- A line that must build something by hand anyway (a sample in a preview) says why with a
  `// design: <reason>` comment; the guard skips that line and nothing else.

---

## 1. Principles

1. **One look everywhere.** Every control is square, one pixel border, no glow. Every secondary
   window has the same surface. A new dialog must be indistinguishable in style from existing ones.
2. **Keyboard first.** This is a file manager for keyboard users. Every dialog works without a
   mouse: Return confirms, Esc cancels, Tab walks a closed loop, arrows move between buttons.
3. **Words carry meaning, not icons.** Every alert shows the app icon. Severity is said in the
   title, not by warning triangles or button colours.
4. **Tokens, not numbers.** Colours and spacing come from named tokens. A raw `NSColor(srgbRed:…)`
   or a magic `20` in a new dialog is a defect.
5. **Testable by construction.** Nothing modal is shown except through `Modal`, so tests can
   answer it without a window ever appearing.

---

## 2. Tokens

### 2.1 Colour

| Token | Use for | Never use for |
|---|---|---|
| `AppWindows.Palette.surface` | Background of every window except the main one | Controls |
| `AppWindows.Palette.panel` | Recessed areas: detail panels, pressed buttons, toggles that are off, combo arrow box | Window background |
| `AppWindows.Palette.card` | Raised areas, control fills (buttons, pop-ups, checkboxes off) | Text |
| `AppWindows.Palette.cardBorder` | Hairline around a card | Control borders |
| `AppWindows.Palette.rule` / `strongRule` | Lines between rows or columns inside a card (strong: dashed) | Control borders |
| `AppWindows.Palette.band` | A tinted band setting a row of a card apart | Window background |
| `AppWindows.Palette.pillText` / `pillMute` | A key pill's text, and its quieter parts (×) | Body text |
| `SquareControls.border` | Border of every control and bordered scroll view | Text, fills |
| `AppWindows.accent` | Active button outline, focus border, checked checkbox/radio, selected segment | Button fills, error or warning states |
| `AppWindows.danger` | Error icons and failure tints | Buttons, body text |
| `AppWindows.errorText` | Inline error / validation text, the `Problem:` value in alerts | Buttons, backgrounds |
| `.labelColor` | Normal text | — |
| `.secondaryLabelColor` | Subtitles, help notes, hints, neutral status text, field labels in detail panels | Errors |
| `.tertiaryLabelColor` | Disabled glyphs (chevrons, icons) | Readable text |
| `.textBackgroundColor` | Fill of text, search and date fields | — |

Light or dark comes from the colour scheme, not from macOS: the scheme's window colour (`chrome`)
decides it for every window and dialog (`AppWindows.appearance(for:)`, luminance > 0.4 → light).
The built-in schemes, in menu order: **Classic Blue (cyan cursor)** (the default, `Theme.standard`),
**Classic Blue**, **Total Commander** (light), and **Dark Mode** (dark, window colour
`Theme.darkSurface` = the dark dialog surface). Every dialog must look right under both a light and the
dark scheme; the screenshots in this document show both.

Rules:

- **MUST NOT** hard-code colours (`NSColor(srgbRed:)`, `.systemBlue`, hex) in dialogs and forms.
  Use the table above. Every token adapts to light and dark appearance on its own.
- **MUST NOT** use `.systemRed` for errors. Use `AppWindows.errorText` for text and `AppWindows.danger`
  for fills and error icons. *Exception:* colour that encodes data rather than an error state: diff
  added/removed tints, Synchronize action and state colours, the newer side and the larger size of a conflict card,
  per-item ✓ / ✗ / ↷ glyphs and done/skipped colours in lists, ANSI colours in command output.
- **MUST NOT** colour a neutral or successful result green. A status line reads `.secondaryLabelColor`
  (or `.labelColor`) when all is well, `AppWindows.errorText` when it is not.
- **MUST NOT** use the accent colour to mean "warning" or "error"; accent means "primary / focused / on".
- **MUST NOT** read `Theme` panel colours (cursor, directory text…) in dialogs. Those belong to the file panels.
- Disabled state **MUST** be grey (`markColours(enabled: false)` style), never a faded accent.

### 2.2 Spacing and size

| Token | Value | Use |
|---|---|---|
| `AppWindows.Layout.margin` | 20 | Content inset of every dialog, alert, prompt, popup window; gap before the button row |
| `AppWindows.Layout.sectionSpacing` | 12 | Between groups of controls in a dialog |
| `AppWindows.Layout.controlSpacing` | 8 | Between controls in a group; between buttons in a form's button row |
| `AppWindows.Layout.buttonMinWidth` | 88 | Minimum width of every push button in a dialog button row |
| `SquareControls.boxHeight` | 21 | Height of text fields, pop-ups, combo boxes, push buttons, segmented controls |
| `AppWindows.Layout.formRowSpacing` | 8 | Rows of a form grid (`UI.formGrid`) |
| `AppWindows.Layout.formColumnSpacing` | 10 | Label column ↔ control column |
| Alert stack spacing | 16 | Built by `Modal.dialogWindow`; do not rebuild |

- **MUST** use the named tokens. A new spacing value needs a new token in `AppWindows.Layout`, not a literal.
- **MUST NOT** set control heights. Let `SquareControls`/`BoxAlignment` size them so every box is 21 pt and baselines line up.
- **SHOULD NOT** place views on half points; `WholePoints` snaps frames, but do not fight it with manual offsets.

### 2.3 Typography

All text is the system font. Sizes:

| Role | Font |
|---|---|
| Controls, field text, labels, buttons | `.systemFont(ofSize: NSFont.systemFontSize)` (13) |
| Alert title | 17 semibold (built by `Modal`) |
| Alert subtitle / detail values | 13, subtitle in `.secondaryLabelColor` |
| Help notes under a control | 11, `.secondaryLabelColor`, wrapping |
| Paths, hashes, fingerprints, shell commands | `.monospacedSystemFont(ofSize: 12, weight: .regular)` |
| Dates, sizes and counts in columns | `UI.columnFont` (`.monospacedDigitSystemFont`): `UI.dateLabel`, `UI.numberLabel`; a date column is `ListView.Column.date` |

- **MUST NOT** give an editable text field a 12 pt font; `AppWindows.matchControlFont` relies on 13.
- **MUST** show every date, size or count in a list column with `UI.dateLabel` / `UI.numberLabel`
  (digits all one width, so the column lines up from row to row), and size a date column with
  `ListView.Column.date` (as wide as the widest date in the user's format, never cut).
- **MUST NOT** use bold for emphasis in body text. Semibold is reserved for titles and the `Problem:` line.

---

## 3. Controls

### 3.1 The square-control rule

Every control, light and dark (from `UIGallery.showcaseRows()`):

| Light | Dark |
|---|---|
| <img src="images/design-system/controls-light.png" alt="All controls: fields, combo boxes, selects, buttons, checkboxes, radios, segments, steppers, date, colour, text area, light" width="420"> | <img src="images/design-system/controls-dark.png" alt="All controls: fields, combo boxes, selects, buttons, checkboxes, radios, segments, steppers, date, colour, text area, dark" width="420"> |


`SquareControls.install()` replaces the cells of `NSButton`, `NSPopUpButton`, `NSComboBox`,
`NSSegmentedControl`, `NSTextField`, `NSSearchField`, `NSDatePicker` and `NSStepper` app-wide, and
`AppWindows.styleButtons(in:)` normalises every window when it becomes key.

- **MUST** use the plain AppKit controls (`NSButton`, `NSTextField`, `NSPopUpButton`, …). They draw
  square automatically.
- **MUST NOT** subclass those controls or replace their cells to restyle them. Stack views observe
  their views; class swizzling per instance breaks that (see `BoxAlignment`).
- **MUST NOT** set `wantsLayer` + `cornerRadius`, custom bezels, shadows or focus halos on controls.
- **MUST NOT** use `.roundedBezel` text fields; they are converted to `.squareBezel` anyway.
- Colour wells **MUST** be `SquareColorWell`; tab views **MUST** be `SquareTabView`.
- Pop-up menus and context menus **MUST** go through `Modal.popUp…` (they use `HeldMenu`, the square
  menu). Never call `NSMenu.popUp` directly.

### 3.2 Buttons

| Kind | How | Look |
|---|---|---|
| Primary (main action) | `keyEquivalent = "\r"` | Card fill; the active button when the dialog opens |
| Cancel | title `"Cancel"`, `keyEquivalent = "\u{1b}"` | Card fill |
| Secondary | none | Card fill |

- Every button is the same white (card) box. **MUST NOT** colour a button: no `bezelColor`, no accent or
  red fill.
- **There is no "default button" look.** Each dialog has exactly one **active button**, the one Return
  presses, drawn with a single crisp accent line (`ActiveButton`, drawn by `SquareButtonCell`):
  - When the window opens, the active button is its main action (the `"\r"` button; Cancel for safe-default alerts).
  - Tab, Shift-Tab, the arrow keys or a click onto a push button make it the active button; the outline moves.
  - Focus moving to a text field, checkbox or list leaves the active button where it was.
  - Return / Enter presses the active button from anywhere in the dialog, except in a list (which uses
    Return itself) and in a multi-line text area, where ⌘Return does it. Esc still presses Cancel.
  - A disabled active button keeps a grey outline and Return does nothing; Tab and the arrows still move on.
  Do not re-implement any of this per dialog.

- `bezelStyle = .rounded` for text push buttons (drawn square). Icon-only buttons: `.regularSquare` + `.imageOnly`.
- **MUST** have exactly one default (Return) button per dialog, or none when Return is needed by a text area.
- **MUST** give every dialog a way out with Esc (a Cancel / Close button with `"\u{1b}"`).
- **MUST** set `widthAnchor >= AppWindows.Layout.buttonMinWidth` on dialog-row buttons. Buttons in one
  stack or grid column are equalised automatically.
- Destructive actions (delete permanently, overwrite, forget a key) say so in their title and verb
  (**Delete**, **Overwrite**); when a slip would lose data, make the safe choice the default.
- Titles are verbs naming the result: **Copy**, **Delete**, **Connect**, **Trust**, **Unpack**.
  **MUST NOT** use "Yes"/"No". "OK" only for a pure acknowledgement or a form commit with no better verb.

### 3.3 Text inputs

- Every input **MUST** have a visible label (see §4). A placeholder is not a label.
- Placeholders **SHOULD** show an example and what empty means:
  `"/var/www/site  (empty: the login folder)"`, `"all files — or e.g. *.jpg;*.png"`.
- Paths and commands **SHOULD** use the monospaced font when shown read-only; editable path fields stay 13 pt system.
- Password fields **MUST** be `NSSecureTextField` (adopted by `SquareSecureTextField`). A "show password"
  toggle swaps in a plain field; never weaken the secure field.
- A number with arrows: `NumberField(range:…)`. It keeps the arrows and the typed number in step, limits
  typing to the range (`limitsTyping: false` leaves typing free) and sends its action on an arrow or Return.
- Multi-line input: `TextArea` (`SquareScrollBorder` re-borders and pads it; plain text). Put its form
  label on the first line with `area.alignLabel(label, in: grid)`.
- History-backed inputs **SHOULD** be `NSComboBox` (opens our `ComboList`, ↓ opens it from the keyboard).

### 3.4 Picker buttons (`>>`)

A field whose value can be picked rather than typed (a file, a folder, an executable, a key
file) gets a **`>>` button** right after it in the same horizontal stack.

```swift
// The field and its >> as one control: 40 pt, tooltip = accessibility label, enabled together.
let keyFile = PickerField(tooltip: "Choose the private key file", target: self, action: #selector(chooseKeyFile))
```

- The title **MUST** be exactly `>>`. **MUST NOT** use "Choose…", "Browse…", "Select…", "…" or an
  icon for a button beside a field. (A *menu item* that opens a panel, e.g. the last item of a pop-up,
  keeps its "Choose…" wording.)
- **MUST** be 40 pt wide, `.rounded` bezel, and **MUST** have a `toolTip` and the same accessibility
  label, phrased "Choose the …" / "Open the calendar".
- The field stays editable: the button is a shortcut, never the only way to enter the value.
- Files and folders open through `Modal.choose(panel, for: window)`; the chosen path replaces the
  field's text. Dates get no button: the field opens its own calendar (§3.5).
- The button is enabled and disabled together with its field.

### 3.5 Dates

<img src="images/design-system/date-field-light.png" alt="Date between: two date fields, each with a calendar icon; the calendar is open under the first field" width="440"> <img src="images/design-system/date-field-dark.png" alt="The same date fields and open calendar, dark" width="440">

- A date is a `DateField` attached to a `DateFieldCalendar`: `dates.attach(field)`. One
  `DateFieldCalendar` per window serves all its date fields.
- **It types like a text field.** No part is highlighted: the caret stays in the day, month and year
  parts, digits fill the part under it and move on when it is full ("5" in a month is May at once),
  separators can't be deleted, and a separator typed moves to the next part. Entering the field puts
  the caret at the first part, which is typed over. Pasting a whole date replaces the field.
  ↑/↓ step the part under the caret. **Tab / Shift-Tab move between fields, never between parts.**
- The order, padding and separator are the user's (Options → Formats). A one- or two-digit year is
  the nearest with a century (42 → 2042). Leaving the field with no such day goes back to the last date.
- **The calendar icon inside the field, on the right, opens the calendar** in a square popup right
  under it (`SquarePopup`). Picking a day sets the field and sends its action; the calendar stays open
  for browsing months and closes on Esc or a click elsewhere, returning focus to the field.
- **MUST NOT** put a `>>` button beside a date field: its icon opens the calendar.
- **MUST NOT** set a date field's width: it sizes itself for the widest date in the user's format.
- **MUST NOT** use `NSDatePicker` for typing a date, the graphical `.clockAndCalendar` picker inline in
  a form, or AppKit's rounded `NSPopover`.

### 3.6 Choices

- On/off: checkbox. Mutually exclusive, ≤ 4 options, all visible: radio buttons or a segmented control.
  More options, or options rarely changed: pop-up (`NSPopUpButton`).
- Checkbox titles state the "on" behaviour in sentence case: "Save password", "Verify after copying".
- Controls that do not apply right now **MUST** be disabled (`isEnabled = false`), not hidden, unless
  the whole row is meaningless in the current mode (then hide the row and keep the window size stable).

---

## 4. Forms

### 4.1 Layout

A form with a validation message (the connection editor after **Test connection** with an empty
session name), and a short form (Copy):

| Light | Dark |
|---|---|
| <img src="images/design-system/form-validation-light.png" alt="Connection settings form showing “Enter a session name.” in errorText above the button row, light" width="460"> | <img src="images/design-system/form-validation-dark.png" alt="Connection settings form showing “Enter a session name.” in errorText above the button row, dark" width="460"> |

| Light | Dark |
|---|---|
| <img src="images/design-system/form-transfer-light.png" alt="Copy dialog: target combo box, file-type filter, Verify checkbox, Queue / Cancel / OK, light" width="420"> | <img src="images/design-system/form-transfer-dark.png" alt="Copy dialog: target combo box, file-type filter, Verify checkbox, Queue / Cancel / OK, dark" width="420"> |


A form is an `NSGridView` of `[label, control]` rows inside a vertical `NSStackView`:

```swift
let grid = UI.formGrid([                                // 8 / 10 spacing, labels right-aligned
    [UI.label("Host name[:Port]:"), hostField],
    [UI.label("User name:"), userField],
    [NSGridCell.emptyContentView, savePasswordBox],      // checkbox under the controls column
    [NSGridCell.emptyContentView, UI.note("…")],         // 11 pt secondary note
])

let m = AppWindows.Layout.margin
let buttons = ButtonRow(leading: [secondaryButton], cancel: UI.cancelButton(), primary: UI.primaryButton("OK"))
let stack = NSStackView(views: [grid, statusLabel, buttons])
stack.orientation = .vertical
stack.alignment = .leading
stack.spacing = AppWindows.Layout.controlSpacing
stack.edgeInsets = NSEdgeInsets(top: m, left: m, bottom: m, right: m)
```

Rules:

- Labels **MUST** end with a colon and be right-aligned (`xPlacement = .trailing`).
- Label text: sentence case, short noun: "Remote dir:", "Proxy user:". No "Please enter…".
- **MUST NOT** set the grid's row alignment yourself. `AppWindows.alignOnBaselines` puts labels on the
  controls' first baselines. For a label beside a text area, anchor its `firstBaselineAnchor` to the
  scroll view's top + `SquareControls.fieldBaseline(for:)` (see `FTPProfileEditor`).
- Checkboxes and notes that belong to the controls column go in column 1 with an empty column 0.
- Forms with tabs: `SquareTabView`; give every page the same label-column width so switching tabs
  never resizes the window.
- Group related rows; separate groups with `sectionSpacing` (`stack.setCustomSpacing(_:after:)`),
  not with boxes or titled frames.

### 4.2 Button row

- **MUST** be a `ButtonRow`. Order, left → right: **[auxiliary actions] — flexible space — [Cancel] [Primary]**.
  The primary is always rightmost. A status line or an option checkbox that belongs with the buttons
  goes in `leading` too.
- The row spans the content width (`buttons.widthAnchor == stack.widthAnchor - 2·margin`).
- Gap above the row: `margin` when the content above is a form; `controlSpacing` is the minimum.

### 4.3 Focus and keyboard

- **MUST** set `window.initialFirstResponder` to the first field the user is likely to edit.
- **MUST** call `AppWindows.setTabOrder([...fields, ...buttons], in: window)` with the visual order.
- Text in the initial field **SHOULD** be selected when it is a suggestion the user usually replaces
  (rename, new folder name).
- Return presses the active button (§3.2) from any single-line field, checkbox or button
  (`AppWindows.handleDialogKey` → `ActiveButton`). Do not re-implement.

### 4.4 Validation

- Validate **on commit** (primary button), not on every keystroke, unless live feedback is the point
  of the window (e.g. Multi-Rename preview).
- On failure: keep the window open, keep the user's input, move focus to the first bad field, and
  show the message in one of two places:
  1. a **status label** under the form/tabs (hidden until needed), `textColor = AppWindows.errorText`; or
  2. a **sheet alert** on the window via `Modal.sheet(_:for:)` when there is no status area.
- The message names the field in curly quotes and says what it needs, not what is wrong with the user:
  - ✅ `“File size” needs a number of 0 or more.`
  - ❌ `Invalid input!` / `Error: bad value`
- One message at a time: the first problem in visual order.
- Neutral results (e.g. "Connected in 0.4 s") use `.secondaryLabelColor`, never green.
- The primary button **MAY** be disabled while a required field is empty; then the reason **MUST**
  be obvious from the form (an empty required field next to it).

### 4.5 Window

- Title **MUST** be `AppWindows.title("<Name>")` → `"ClassicCommander - <Name>"` (window managers match on it).
- Background **MUST** be `AppWindows.Palette.surface` (`AppWindows.style(window)` does it).
- Position with `AppWindows.place(window)` (centred on the main window, kept on screen).
- Fixed-content dialogs: style mask `[.titled, .closable]`, height from `AppWindows.fitToContent(window)`.
  Tool windows with lists: add `.resizable, .miniaturizable`.
- `isReleasedWhenClosed = false` for windows kept by a controller.

---

## 5. Alerts

### 5.1 Always through `Modal`

- **MUST** show alerts with `Modal.run(alert)` (app-modal, our unified dialog) or
  `Modal.sheet(alert, for: window)` (attached to a window).
- **MUST NOT** call `alert.runModal()`, `beginSheetModal`, `NSOpenPanel.runModal()` or
  `NSWorkspace.shared.open` directly. Use `Modal.run`, `Modal.sheet`, `Modal.choose`, `Modal.open`.
- Expose the question as a replaceable closure on the controller when other code needs it
  (`FTPController.askTrust`), so tests can answer without UI.

### 5.2 Anatomy

`Modal.dialogWindow` builds every alert from a plain `NSAlert`. You control it through text:

```
┌──────────────────────────────────────────────┐
│ [app icon 48]  Title (messageText, 17 sb)    │
│                Subtitle (first line, 13 grey)│
│ ┌──────────────────────────────────────────┐ │
│ │ Key        value                         │ │  ← "Key: value" lines → detail panel
│ │ Problem    value in errorText, semibold  │ │
│ └──────────────────────────────────────────┘ │
│ ┌──────────────────────────────────────────┐ │
│ │ ⊗ Item title                              │ │  ← "• Title: detail" lines → error list
│ │   detail (mono if it starts with "/")     │ │
│ └──────────────────────────────────────────┘ │
│ Remaining text (14, grey)                    │
│ [accessory view: field / list]               │
│                        [Cancel] [ Primary ]  │
└──────────────────────────────────────────────┘
```

What each shape looks like:

| Shape | Light | Dark |
|---|---|---|
| Confirmation (`.informational`) | <img src="images/design-system/alert-confirm-light.png" alt="Move 4 files to the Trash? confirmation, light" width="360"> | <img src="images/design-system/alert-confirm-dark.png" alt="Move 4 files to the Trash? confirmation, dark" width="360"> |
| Irreversible (`.critical`) | <img src="images/design-system/alert-critical-light.png" alt="Delete 4 files permanently? with Delete as the active button, light" width="360"> | <img src="images/design-system/alert-critical-dark.png" alt="Delete 4 files permanently? with Delete as the active button, dark" width="360"> |
| Details panel with `Problem:` | <img src="images/design-system/alert-details-light.png" alt="Copy failed alert with File, Target and Problem rows, light" width="360"> | <img src="images/design-system/alert-details-dark.png" alt="Copy failed alert with File, Target and Problem rows, dark" width="360"> |
| `•` error list | <img src="images/design-system/alert-error-list-light.png" alt="Delete alert listing two items that could not be deleted, light" width="360"> | <img src="images/design-system/alert-error-list-dark.png" alt="Delete alert listing two items that could not be deleted, dark" width="360"> |
| Safe default (Cancel first) | <img src="images/design-system/alert-safe-default-light.png" alt="Unknown SSH host key alert with Cancel as the active button, light" width="360"> | <img src="images/design-system/alert-safe-default-dark.png" alt="Unknown SSH host key alert with Cancel as the active button, dark" width="360"> |
| Prompt (text field accessory) | <img src="images/design-system/prompt-light.png" alt="New Folder prompt with a name field, light" width="360"> | <img src="images/design-system/prompt-dark.png" alt="New Folder prompt with a name field, dark" width="360"> |

How `informativeText` is parsed:

| You write | You get |
|---|---|
| First line without `": "` | Grey subtitle under the title |
| `Key: value` lines (key ≤ 16 chars, no `.`) | Two-column detail panel on `Palette.panel` |
| Key `Problem` | Value in `AppWindows.errorText`, semibold |
| Key containing `SHA` / `fingerprint` | Value in monospaced font |
| Lines starting with `"• "` (optionally `Title: detail`) | Error list with red ⊗ icons |
| A sentence that merely contains a colon, and nothing else | Whole text as subtitle |

So: **write structured text, not custom alert views.** Use an `accessoryView` only for input
(a text field, a list of failures).

### 5.3 Content rules

- `messageText` (title): states the situation or the question in ≤ 8 words, sentence case, no
  trailing period. "Delete 3 files permanently?", "The server's certificate could not be verified".
- Subtitle: the one fact the user needs to decide. Further consequences go in the remaining text.
- **MUST NOT** blame the user, use exclamation marks, show raw error codes alone, or say "An error occurred".
  Say what failed and, when possible, what to do: "Only trust it if the fingerprint is right."
- File names and paths appear verbatim; long lists go in the `•` list or an accessory scroll view, never in the title.
- Use the typographic ellipsis `…` and curly quotes `“ ”` in user-visible text.

### 5.4 Buttons and severity

- The **first** `addButton` is the primary: rightmost, the active button when the alert opens (also when
  `alertStyle = .critical`: buttons are never red).
- Esc presses the button titled exactly `"Cancel"`, wherever it is (first included); in an alert
  with a single button, Esc presses that one. With neither, Esc does nothing: add a Cancel.
- `alertStyle`:
  - `.informational` — default; confirmations and results.
  - `.warning` — the action is risky but reversible or security-relevant.
  - `.critical` — irreversible (delete permanently, overwrite). Primary turns red.
- When the safe answer must be the default (trusting an unknown key), add **Cancel first** so it is
  the Return button, and the risky action second. Esc still cancels (`Modal.DialogWindow`).
- Delete confirmations keep the usual order (action rightmost) but open on **Cancel**:
  `Modal.defaultToCancel(alert)` makes Cancel the Return (active) button.
- Max three buttons. More choices → a dialog with radio buttons, not an alert.

### 5.5 Choosing the right surface

| Situation | Use |
|---|---|
| Confirmation before a destructive action | `Modal.run` alert, `.critical` if irreversible |
| One short value (rename, new folder) | Alert with a 21 pt `NSTextField` accessory, ~300 pt wide |
| Several related values | Form window (§4) run with `Modal.runWindow` or as a tool window |
| Validation failure inside an open window | Status label in `errorText`, or `Modal.sheet` |
| Batch operation finished with some failures | Alert with `•` list or scrolling accessory |
| Background progress / outcome that needs no decision | Status line in the window — not an alert |
| Every per-item failure during a batch | Collect, then report once at the end. Never one alert per file |

---

## 6. Status and feedback

- Long operations show progress in their own window/row with a Cancel; never block with a modal
  spinner.
- Status labels: one line, `.secondaryLabelColor` for neutral, `AppWindows.errorText` for errors.
  Extra detail goes in the tooltip (see Find Files: "… · 3 could not be read (hover for details)").
- Tooltips explain consequences, not names: "Binary keeps every byte; text mode converts line endings
  and can damage non-text files."

---

## 7. Testing and verification (required)

- Every new dialog path **MUST** be reachable in tests through `Modal` hooks (`answerAlert`,
  `answerWindow`, `answerPanel`, `pickedFromSelect`, …). No test may show a real window, open a
  real file or app, or leave a dialog behind.
- `make coverage` **MUST** pass with zero uncovered functions after the change.
- A change to how controls, forms or alerts look **MUST** re-run `make docs-screenshots` and commit
  the updated images.
- Every new window, dialog or alert **MUST** get an entry in `UIGallery.groups` so it can be inspected
  in light and dark themes side by side with the rest.
- Before finishing, check in the gallery: square corners, 21 pt boxes on one baseline, labels
  right-aligned, 20 pt margins, primary button rightmost and active when the window opens, one outline that follows Tab and the arrows, Esc closes, Tab loops.

---

## 8. Review checklist (copy into the PR)

- [ ] Every control comes from the library (`Components/`); `ComponentTests` passes.
- [ ] No hard-coded colours; only §2.1 tokens. No `.systemRed` for errors.
- [ ] No literal spacing; only `AppWindows.Layout` tokens.
- [ ] Plain AppKit controls; no custom bezels, corner radii, shadows, focus halos, control heights.
- [ ] Window title via `AppWindows.title`, placed with `AppWindows.place`, surface background.
- [ ] Every input has a right-aligned label ending in `:`.
- [ ] Pickers beside fields are `>>` buttons (40 pt, tooltip + accessibility label); dates are `DateField`s with a `DateFieldCalendar`, no button.
- [ ] One Return button (rightmost), Esc closes, Tab order set, initial first responder set.
- [ ] No coloured buttons (no `bezelColor`); destructive actions say so, or the safe choice is the default.
- [ ] Button titles are verbs; no Yes/No.
- [ ] Alerts go through `Modal`; body uses subtitle / `Key: value` / `•` structure.
- [ ] Validation message names the field in “quotes” and says what it needs; input kept; focus moved.
- [ ] `UIGallery` entry added; `make coverage` clean.

---

## 9. Known deviations

Migrated to the tokens: status and error text in `FTPProfileEditor`,
`MultiRenameWindowController`, `DiffWindowController`, `TransfersWindow`, `SyncWindowController` and
`CommandOutputWindowController` (`.systemRed` → `AppWindows.errorText` / `AppWindows.danger`, green
success text → `.secondaryLabelColor`). The remaining system colours are data colouring (§2.1 exception).

Fixed with the form-controls library: the Command Browser's form (standard right-aligned labels), the
command output status line (grey while running, done or cancelled; "Failed (exit N)" in `errorText`),
and Chmod's and the key pills' colours (now `AppWindows.Palette.rule`, `strongRule`, `band`, `pillText`,
`pillMute`).

Deliberate (not a button row):

- Synchronize's main window keeps **Close** and **Synchronize** at the bottom right without a
  `ButtonRow`: its Return button is **Compare** at the top, so Synchronize is not a primary.
- The Copy conflict dialog's choices are a grid with Cancel under its third column, not a button row.

If you find another deviation, fix it or list it here.
