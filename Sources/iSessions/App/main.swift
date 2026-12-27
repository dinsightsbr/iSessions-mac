import AppKit

// Top-level code in main.swift runs on the main thread, but the compiler (Swift 6.x in Swift 5
// mode) does not treat it as @MainActor. assumeIsolated makes that explicit.
MainActor.assumeIsolated {
    let application = NSApplication.shared
    let appDelegate = AppDelegate()
    application.delegate = appDelegate
    application.run()
}
