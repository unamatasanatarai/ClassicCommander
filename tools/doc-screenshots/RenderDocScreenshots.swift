import AppKit

/// Renders the screenshots in docs/DESIGN_SYSTEM.md from the real dialog code, light and dark.
/// Windows are built and drawn offscreen: nothing is shown, opened, launched or connected.
/// Run with `make docs-screenshots` (scripts/doc_screenshots.sh).
@main
struct RenderDocScreenshots {
    static func main() {
        _ = NSApplication.shared
        SquareControls.install()
        // Unbundled, the app takes its name from the process (the script names the binary after the
        // app) and has no icon: alerts show the app's icon, so load it.
        NSApp.applicationIconImage = NSImage(contentsOfFile: "Resources/AppIcon.icns")
        // As in the tests: no dialog may block and nothing may be opened or launched.
        Modal.answerAlert = { _ in .cancel }
        Modal.answerWindow = { _ in .cancel }
        Modal.answerPanel = { _ in [] }
        Modal.opened = { _ in }
        Modal.launched = { _ in }
        Modal.openedWith = { _, _ in }
        Modal.poppedUp = { _ in }
        Modal.copied = { _ in }
        Modal.terminated = {}

        let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "docs/images/design-system", isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

        for (suffix, name) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            NSApp.appearance = NSAppearance(named: name)
            for (file, make) in shots {
                let window = make()
                window.appearance = NSAppearance(named: name)
                AppWindows.style(window)
                AppWindows.styleButtons(in: window)
                let url = out.appendingPathComponent("\(file)-\(suffix).png")
                guard write(window, popup: popups[ObjectIdentifier(window)], to: url) else {
                    FileHandle.standardError.write(Data("could not render \(file)\n".utf8))
                    exit(1)
                }
                print("wrote \(url.path)")
                window.close()
            }
        }
    }

    /// Popups to draw over a shot's window (at their place on screen), by window.
    static var popups: [ObjectIdentifier: NSWindow] = [:]
    static var keepAlive: [AnyObject] = []

    static let shots: [(String, () -> NSWindow)] = [
        ("date-field", {
            // A date field clicked: the calendar opens right under it (placed, not shown).
            let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 260), styleMask: [.titled, .closable],
                               backing: .buffered, defer: false)
            win.title = AppWindows.title("Find Files")
            let dates = DateFieldCalendar()
            let from = DateField(), to = DateField()
            for p in [from, to] { dates.attach(p); p.dateValue = Date(timeIntervalSince1970: 1_796_428_800) }   // 5 Dec 2026
            let box = NSButton(checkboxWithTitle: "Date between:", target: nil, action: nil)
            box.state = .on
            let row = NSStackView(views: [box, from, NSTextField(labelWithString: "and"), to])
            row.spacing = AppWindows.Layout.controlSpacing
            let m = AppWindows.Layout.margin
            let root = NSStackView(views: [row])
            root.alignment = .top
            root.edgeInsets = NSEdgeInsets(top: m, left: m, bottom: 210, right: m)   // room for the calendar
            win.contentView = root
            AppWindows.styleButtons(in: win)
            win.setContentSize(root.fittingSize)
            root.layoutSubtreeIfNeeded()
            dates.calendar.dateValue = from.dateValue
            dates.popup.panel.appearance = NSApp.appearance
            dates.popup.place(below: from)
            popups[ObjectIdentifier(win)] = dates.popup.panel
            keepAlive.append(dates)
            return win
        }),
        ("alert-confirm", {
            alert("Move 4 files to the Trash?", "You can restore them from the Trash later.", ["Move to Trash", "Cancel"])
        }),
        ("alert-critical", {
            alert("Delete 4 files permanently?", "They will be removed immediately and can't be recovered.",
                  ["Delete", "Cancel"], style: .critical)
        }),
        ("alert-details", {
            alert("Copy failed", "The copy stopped before all files were written.\nFile: report-2026.pdf\nTarget: /Volumes/Backup\nProblem: The disk is full.",
                  ["OK"], style: .warning)
        }),
        ("alert-error-list", {
            alert("Delete", "2 items could not be deleted:\n• photo.jpg: /Users/me/Pictures/photo.jpg is locked\n• Archive: /Users/me/Archive is not empty",
                  ["OK"])
        }),
        ("alert-safe-default", {
            alert("Unknown SSH host key", "SHA256: 3f9a1c0e7b4d22a5c8e1f0b6d9a7c3e2\n\nOnly trust it if the fingerprint is right.",
                  ["Cancel", "Trust"])
        }),
        ("prompt", {
            let field = NSTextField(string: "New Folder")
            field.frame = NSRect(x: 0, y: 0, width: 300, height: 21)
            return alert("New Folder", "Create in ~/Documents/Projects", ["Create", "Cancel"], accessory: field)
        }),
        ("form-validation", {
            // An empty profile: "Test" stops at the first problem, shown in errorText; nothing connects.
            let editor = FTPProfileEditorController(profile: FTPProfile(), password: nil, folders: [], isNew: true)
            precondition(!FTPProfile().problems.isEmpty, "an empty profile must stop before connecting")
            editor.testConnection()
            return editor.window!
        }),
        ("form-transfer", {
            let entry = FileEntry(name: "holiday.mp4", url: URL(fileURLWithPath: "/Users/me/Movies/holiday.mp4"), kind: .file,
                                  size: 2_785_283_877, modified: Date(), permissions: 0o644)
            let question = FileCommands.question(verb: "Copy", items: [entry], target: "/Volumes/Backup/Movies/")
            return TransferDialogController(question: question, sizeFormat: .readable).window!
        }),
        ("controls", {
            let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 600), styleMask: [.titled, .closable],
                               backing: .buffered, defer: false)
            win.title = ControlsShowcase.title
            let root = ControlsShowcase.content(tabbed: false)   // all three sections side by side
            win.contentView = root
            AppWindows.styleButtons(in: win)
            win.setContentSize(root.fittingSize)
            return win
        }),
    ]

    static func alert(_ title: String, _ info: String, _ buttons: [String], style: NSAlert.Style = .informational,
                      accessory: NSView? = nil) -> NSWindow {
        let a = NSAlert()
        a.alertStyle = style
        a.messageText = title
        a.informativeText = info
        for b in buttons { a.addButton(withTitle: b) }
        a.accessoryView = accessory
        return Modal.dialogWindow(for: a) { _ in }
    }

    /// Draws the whole window (title bar included), and a popup over it, into a PNG.
    static func write(_ window: NSWindow, popup: NSWindow? = nil, to url: URL) -> Bool {
        guard let base = render(window) else { return false }
        guard let popup = popup, let over = render(popup) else { return save(base, to: url) }
        // The window's frame view is the window's frame: place the popup by their screen frames.
        let frame = window.frame, union = frame.union(popup.frame)
        let image = NSImage(size: union.size, flipped: false) { _ in
            base.draw(in: NSRect(x: frame.minX - union.minX, y: frame.minY - union.minY, width: frame.width, height: frame.height))
            NSGraphicsContext.current?.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowBlurRadius = 8
            shadow.shadowOffset = NSSize(width: 0, height: -2)
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
            shadow.set()
            over.draw(in: NSRect(x: popup.frame.minX - union.minX, y: popup.frame.minY - union.minY,
                                 width: popup.frame.width, height: popup.frame.height))
            NSGraphicsContext.current?.restoreGraphicsState()
            return true
        }
        let scale = base.pixelsWide / max(1, Int(frame.width))
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(union.width) * scale, pixelsHigh: Int(union.height) * scale,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return false }
        rep.size = union.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: union.size))
        NSGraphicsContext.restoreGraphicsState()
        return save(rep, to: url)
    }

    static func save(_ rep: NSBitmapImageRep, to url: URL) -> Bool {
        guard let png = rep.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: url)) != nil
    }

    /// The window drawn offscreen, title bar included, after it has grown to fit its content.
    static func render(_ window: NSWindow) -> NSBitmapImageRep? {
        guard let content = window.contentView else { return nil }
        // Shown, a window grows to what its constraints need; offscreen it keeps its first size.
        content.layoutSubtreeIfNeeded()
        let size = window.contentRect(forFrameRect: window.frame).size, fit = content.fittingSize
        window.setContentSize(NSSize(width: max(size.width, fit.width), height: max(size.height, fit.height)))
        let view = content.superview ?? content
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        // Twice: some controls settle their look on the first draw, as on screen.
        view.cacheDisplay(in: view.bounds, to: rep)
        view.layoutSubtreeIfNeeded()
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }
}
