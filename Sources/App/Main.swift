import AppKit

@main
struct AppMain {
    // Retain strong reference to delegate for the lifetime of NSApp.run()
    private static var appDelegate: AppDelegate?

    static func main() {
        UserDefaults.standard.set(4, forKey: "AppleAccentColor")
        let app = NSApplication.shared
        SquareControls.install()   // before any window is built: every control has square corners
        autoreleasepool {
            let delegate = AppDelegate()
            appDelegate = delegate
            app.delegate = delegate
        }
        app.run()
    }
}
