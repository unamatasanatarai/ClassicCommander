# Instructions for coding agents and contributors

## UI: forms, alerts, inputs, dialogs, windows

Before adding or changing any window, dialog, alert, form, input, button or status message, read
[docs/DESIGN_SYSTEM.md](docs/DESIGN_SYSTEM.md) and follow it. Its MUST rules are not optional.
Short version:

- Build every control and list with the library in `Sources/App/Presentation/Components` (`UI.*`, `NumberField`,
  `PickerField`, `TextArea`, `ListView`); never construct `NSTextField`, `NSButton`, `NSStepper`, `NSPopUpButton`… in a
  window. A test fails when you do. Missing control: add it to the library, with a test and a showcase row.
- Plain AppKit controls only; they draw square via `SquareControls`. No custom bezels, radii, halos or heights.
- Colours and spacing only from `AppWindows.Palette`, `AppWindows.accent/danger/errorText`, `AppWindows.Layout`.
- Every alert, sheet, file panel, menu and launch goes through `Modal` (testable hooks; no real UI in tests).
- One Return button (rightmost), Esc closes, Tab order set. All buttons are white; the default one has an accent outline. Never colour a button.
- New dialogs get a `UIGallery` entry; `make coverage` must stay at 0 uncovered functions.
- Window titles go through `AppWindows.title` ("ClassicCommander - …"); list new windows in [docs/yabai.md](docs/yabai.md).
