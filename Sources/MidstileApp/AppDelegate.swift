import AppKit
import MidstileCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private let windowManager = WindowManager()
    private let hotKeys = HotKeyCenter()
    private var chord = ChordDetector()
    private var flagsMonitors: [Any] = []
    private var trustTimer: Timer?
    private var accessibilityItem: NSMenuItem?

    /// The app whose window an action applies to. Captured when a menu opens,
    /// before anything Midstile does can change which app is frontmost.
    private var menuTargetPID: pid_t?
    /// The last app other than Midstile to be frontmost. Used when Midstile
    /// itself is frontmost (its About or licenses window is open).
    private var lastExternalPID: pid_t?
    private var activationObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpStatusItem()
        trackFrontmostApp()

        hotKeys.onPress = { [weak self] action in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.windowManager.perform(action, targetPID: self.frontmostTargetPID())
            }
        }
        let failed = hotKeys.registerDefaults()
        if !failed.isEmpty {
            logger.error("shortcuts not registered: \(failed.map(\.rawValue).joined(separator: ", "), privacy: .public)")
        }

        // Prompts on first launch. The ⌘+⌘ monitor only receives key events
        // once access is granted, so it is installed when it is.
        if AX.isTrusted(prompt: true) {
            installChordMonitors()
        } else {
            waitForTrust()
        }
    }

    // MARK: - Target app

    private func trackFrontmostApp() {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        if let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != ownPID {
            lastExternalPID = app.processIdentifier
        }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let pid = app?.processIdentifier, pid != ownPID else { return }
            MainActor.assumeIsolated {
                self?.lastExternalPID = pid
            }
        }
    }

    private func frontmostTargetPID() -> pid_t? {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        if let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != ownPID {
            return app.processIdentifier
        }
        return lastExternalPID
    }

    // MARK: - Status item and menus

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: "Midstile")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "Midstile"
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
        rebuildStatusMenu(menu)
    }

    private func rebuildStatusMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        addActionItems(to: menu)
        menu.addItem(.separator())

        let trusted = AX.isTrusted(prompt: false)
        let access = NSMenuItem(
            title: trusted ? "Accessibility Access Granted" : "Open Accessibility Settings…",
            action: #selector(openAccessibilitySettings),
            keyEquivalent: ""
        )
        access.target = self
        if trusted { access.state = .on }
        menu.addItem(access)
        accessibilityItem = access

        menu.addItem(.separator())
        let about = NSMenuItem(title: "About Midstile", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)
        let licenses = NSMenuItem(title: "Third-Party Licenses", action: #selector(showLicenses), keyEquivalent: "")
        licenses.target = self
        menu.addItem(licenses)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Midstile", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    /// The window actions, grouped, each showing its global shortcut.
    private func addActionItems(to menu: NSMenu) {
        var lastGroup: Int?
        for action in WindowAction.allCases {
            if let lastGroup, lastGroup != action.group {
                menu.addItem(.separator())
            }
            lastGroup = action.group
            let hotKey = action.defaultHotKey
            let item = NSMenuItem(title: action.title, action: #selector(runMenuAction(_:)), keyEquivalent: hotKey.menuKeyEquivalent)
            item.keyEquivalentModifierMask = Self.modifierFlags(hotKey.modifiers)
            item.representedObject = action.rawValue
            item.target = self
            menu.addItem(item)
        }
    }

    private static func modifierFlags(_ modifiers: HotKey.Modifiers) -> NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if modifiers.contains(.control) { flags.insert(.control) }
        if modifiers.contains(.option) { flags.insert(.option) }
        if modifiers.contains(.shift) { flags.insert(.shift) }
        if modifiers.contains(.command) { flags.insert(.command) }
        return flags
    }

    nonisolated func menuWillOpen(_ menu: NSMenu) {
        MainActor.assumeIsolated {
            // Clicking a status item does not activate an LSUIElement app, so
            // the frontmost app is still the one the user was working in.
            menuTargetPID = frontmostTargetPID()
            if menu === statusItem?.menu {
                rebuildStatusMenu(menu)
            }
        }
    }

    @objc private func runMenuAction(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let action = WindowAction(rawValue: raw) else { return }
        let pid = menuTargetPID ?? frontmostTargetPID()
        windowManager.perform(action, targetPID: pid)
    }

    @objc private func openAccessibilitySettings() {
        _ = AX.isTrusted(prompt: true)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func showAbout() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development build"
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Midstile",
            .applicationVersion: version,
            .version: ""
        ])
    }

    @objc private func showLicenses() {
        LicenseWindow.show()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - Left + right Command chord

    private func waitForTrust() {
        trustTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, AX.isTrusted(prompt: false) else { return }
                timer.invalidate()
                self.trustTimer = nil
                self.installChordMonitors()
            }
        }
    }

    private func installChordMonitors() {
        guard flagsMonitors.isEmpty else { return }
        // The global monitor sees keys typed into other apps (which needs the
        // Accessibility permission); the local one covers Midstile's own
        // windows, which the global monitor never sees.
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: { [weak self] event in
            let flags = event.modifierFlags.rawValue
            MainActor.assumeIsolated {
                self?.handleFlags(flags)
            }
        }) {
            flagsMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged, handler: { [weak self] event in
            let flags = event.modifierFlags.rawValue
            MainActor.assumeIsolated {
                self?.handleFlags(flags)
            }
            return event
        }) {
            flagsMonitors.append(local)
        }
        logger.info("left+right Command monitor installed")
    }

    private func handleFlags(_ flags: UInt) {
        guard chord.update(flags: flags) else { return }
        // Deferred to the next turn of the run loop: popping a menu up blocks
        // in a tracking loop, which must not happen inside the event monitor.
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.showChordMenu()
            }
        }
    }

    /// The menu the ⌘+⌘ chord opens at the mouse pointer: every window
    /// action, applied to the window that was frontmost before it opened.
    private func showChordMenu() {
        let target = frontmostTargetPID()
        let menu = NSMenu(title: "Midstile")
        menu.autoenablesItems = false
        let header = NSMenuItem(title: "Midstile", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        addActionItems(to: menu)

        // Activating Midstile lets the menu take the keyboard (arrow keys and
        // Return). The target was captured above, and the chosen action
        // re-activates it before moving its window.
        menuTargetPID = target
        NSApp.activate()
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        // The modifiers were consumed by the menu; start the chord afresh.
        chord.reset()
        if let target {
            NSRunningApplication(processIdentifier: target)?.activate(options: [])
        }
    }
}
