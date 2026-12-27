import Cocoa

@main
struct TestMain {
    static func main() {
        // One line at a time even into a pipe (CI), so a log shows the last test that ran.
        setvbuf(stdout, nil, _IOLBF, 0)
        // Initialize NSApplication for AppKit UI components
        _ = NSApplication.shared
        InvisibleWindows.install()   // every window opens invisible and the app never takes focus
        SquareControls.install()   // as the app does: tests build the same square controls
        // No dialog may block and nothing may be launched while testing: every dialog answers
        // "Cancel", panels choose nothing; tests that need an answer set these themselves.
        Modal.answerAlert = { _ in .cancel }
        Modal.answerPanel = { _ in [] }
        Modal.opened = { _ in }
        Modal.launched = { _ in }
        Modal.workspace = FakeWorkspace()   // even a direct launch opens nothing: no apps, no Finder dialogs
        Modal.terminated = {}
        Modal.policySet = { _ in }
        Modal.dragged = { _ in }
        Modal.copied = { _ in }
        Modal.answerWindow = { _ in .cancel }
        Modal.openedWith = { _, _ in }
        Modal.poppedUp = { _ in }
        // Nothing may drive the real Terminal: "run in Terminal" scripts succeed without running.
        TerminalAppRunner.executeAppleScript = { _ in nil }
        // Nothing may drive the real Finder: its "delete" event goes to an app that does not exist,
        // so moving to the Trash always falls back to FileManager.
        FileCommandsCore.finderBundleID = "invalid.classiccommander.no-such-finder"
        // Running curl/sftp are polled often, so progress reporting runs even for quick transfers.
        RemoteTiming.pollInterval = 0.01
        // The command line's history goes to a scratch file, not the user's Application Support.
        let historyDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cc-history-\(UUID().uuidString)", isDirectory: true)
        CommandHistoryStore.storageDirectoryOverride = historyDir

        print("==================================================")
        print("         Running Swift Native Test Suite          ")
        print("==================================================")

        var passed = 0
        var failed = 0
        let totalStart = CFAbsoluteTimeGetCurrent()

        let runTest: (String, () throws -> Void) -> Void = { name, block in
            let start = CFAbsoluteTimeGetCurrent()
            do {
                // Objects AppKit autoreleases (menus, delegates, views) go away with their test, so no
                // test leaves windows or folder watchers running into the next ones.
                try autoreleasepool { try block() }
                let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
                print(String(format: "  ✔ PASS: %@ (%.2fms)", name, elapsedMs))
                passed += 1
            } catch {
                print("  ❌ FAIL: \(name) - \(error)")
                failed += 1
            }
        }

        print("\n--- Application Configuration & State Suite ---")
        AppTests.run(testRunner: runTest)

        print("\n--- Two-Pane Commander Suite ---")
        CommanderTests.run(testRunner: runTest)

        print("\n--- Find Files Suite ---")
        SearchTests.run(testRunner: runTest)

        print("\n--- Synchronize Directories Suite ---")
        SyncTests.run(testRunner: runTest)

        print("\n--- FTP Suite ---")
        FTPTests.run(testRunner: runTest)

        print("\n--- SFTP Suite ---")
        SFTPTests.run(testRunner: runTest)

        print("\n--- Multi-Rename Suite ---")
        MultiRenameTests.run(testRunner: runTest)

        print("\n--- Copy / Move Queue Suite ---")
        TransferTests.run(testRunner: runTest)

        print("\n--- Select Menu and Quick Locations Suite ---")
        SelectTests.run(testRunner: runTest)

        print("\n--- Dialog Margin Suite ---")
        DialogMarginTests.run(testRunner: runTest)

        print("\n--- Windows and Drag & Drop Suite ---")
        WindowAndDragTests.run(testRunner: runTest)

        print("\n--- Security Regression Suite ---")
        SecurityTests.run(testRunner: runTest)

        print("\n--- Form Controls Library Suite ---")
        ComponentTests.run(testRunner: runTest)

        print("\n--- Coverage Suite ---")
        CoverageTests.run(testRunner: runTest)

        print("\n--- ZipArchive Suite ---")
        ZipArchiveTests.run(testRunner: runTest)

        print("\n--- Integrated Command Line Suite ---")
        CommandLineTests.run(testRunner: runTest)

        print("\n--- Command Line UI and Coverage Gaps Suite ---")
        CommandLineUITests.run(testRunner: runTest)

        print("\n--- ccmd Command Line Tool Suite ---")
        CommandLineToolTests.run(testRunner: runTest)

        print("\n--- Look and Filter Suite ---")
        LookAndFilterTests.run(testRunner: runTest)

        print("\n--- Colour Schemes Suite ---")
        SchemeTests.run(testRunner: runTest)
        OptionsFeaturesTests.run(testRunner: runTest)

        let totalElapsedMs = (CFAbsoluteTimeGetCurrent() - totalStart) * 1000.0
        try? FileManager.default.removeItem(at: historyDir)   // the run leaves nothing behind

        print("\n--------------------------------------------------")
        print(String(format: "  Summary: %d Passed | %d Failed (Total: %.2fms)", passed, failed, totalElapsedMs))
        print("==================================================")

        if failed > 0 {
            exit(1)
        }
    }
}
