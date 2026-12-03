import AppKit

@main
enum MidstileMain {
    static func main() {
        // AppKit calls main() on the main thread; assumeIsolated says so to the
        // compiler so the main-actor delegate can be created here.
        MainActor.assumeIsolated {
            let app = NSApplication.shared
            let delegate = AppDelegate()
            app.delegate = delegate
            // No Dock icon even when run as a bare executable without the
            // bundle's LSUIElement.
            _ = app.setActivationPolicy(.accessory)
            withExtendedLifetime(delegate) {
                app.run()
            }
        }
    }
}
