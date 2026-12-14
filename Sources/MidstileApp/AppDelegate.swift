import AppKit
import MidstileCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private enum MenuCommand {
        case window(WindowCommand)
        case showDisplayNumbers
        case toggleDisplayMirroring
        case preventScreenSaver
        case preventScreenSaverForLimitedTime
        case allowScreenSaver
    }

    private var statusItem: NSStatusItem?
    private let windowManager = WindowManager()
    private let hotKeys = HotKeyCenter()
    private let chordKeyboard = ChordKeyboard()
    private let displayNumbers = DisplayNumbers()
    private let screenSaverBlocker = ScreenSaverBlocker()
    private lazy var timeLimitWindow = TimeLimitWindow { [weak self] end in
        self?.screenSaverBlocker.start(.until(end))
    }
    /// The item in the menu that was built last.
    private weak var screenSaverItem: NSMenuItem?
    private var chordMenu: NSMenu?
    private var trustTimer: Timer?
    private var accessibilityItem: NSMenuItem?

    /// The window a menu action applies to. Captured when a menu opens,
    /// before anything Midstile does can change which app is frontmost.
    private var menuTarget: WindowTarget?
    /// The last app other than Midstile to be frontmost. Used when Midstile
    /// itself is frontmost (its About or licenses window is open).
    private var lastExternalPID: pid_t?
    private var activationObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpStatusItem()
        screenSaverBlocker.onChange = { [weak self] in
            guard let self else { return }
            self.updateStatusIcon()
            // The time limit can end while a menu is open.
            if let item = self.screenSaverItem { self.updateScreenSaverItem(item) }
        }
        trackFrontmostApp()

        hotKeys.onPress = { [weak self] action in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.windowManager.perform(.action(action), target: .focusedWindow(pid: self.frontmostTargetPID()))
            }
        }
        let failed = hotKeys.registerDefaults()
        if !failed.isEmpty {
            logger.error("shortcuts not registered: \(failed.map(\.rawValue).joined(separator: ", "), privacy: .public)")
        }

        // Prompts on first launch. The ⌘+⌘ monitor only receives key events
        // once access is granted, so it is installed when it is.
        if !AX.isTrusted(prompt: true) || !installChordKeyboard() {
            waitForTrust()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        chordKeyboard.stop()
        displayNumbers.hide()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        displayNumbers.hide()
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
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
        updateStatusIcon()
        rebuildStatusMenu(menu)
    }

    /// False for the bare executable of `swift run`.
    private static let isPackagedApp =
        Bundle.main.object(forInfoDictionaryKey: "CFBundlePackageType") as? String == "APPL"

    private func updateStatusIcon() {
        guard let button = statusItem?.button else { return }
        let isAwake = screenSaverBlocker.session != nil
        let description = isAwake ? "Midstile — Screen Saver Prevented" : "Midstile"
        let resources = Self.isPackagedApp ? Bundle.main : Bundle.module
        let image = resources.url(forResource: isAwake ? "MenuBarIconAwake" : "MenuBarIcon", withExtension: "png")
            .flatMap { NSImage(contentsOf: $0) }
            ?? NSImage(systemSymbolName: isAwake ? "bolt.fill" : "rectangle.split.2x1", accessibilityDescription: nil)
        image?.size = NSSize(width: 18, height: 18)
        image?.accessibilityDescription = description
        image?.isTemplate = true
        button.image = image
        button.toolTip = description
    }

    private func rebuildStatusMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        let about = NSMenuItem(title: "About Midstile", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)
        let licenses = NSMenuItem(title: "Third-Party Licenses", action: #selector(showLicenses), keyEquivalent: "")
        licenses.target = self
        menu.addItem(licenses)
        menu.addItem(.separator())
        addActionItems(to: menu)
        addDisplayItems(to: menu, displays: Displays.numbered(), chordMenu: false)
        addScreenSaverItem(to: menu)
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
        if Self.isPackagedApp {
            let status = StartAtLogin.status
            let login = NSMenuItem(
                title: LoginItem.menuTitle(for: status),
                action: #selector(toggleStartAtLogin),
                keyEquivalent: ""
            )
            login.target = self
            login.state = LoginItem.isOn(status) ? .on : .off
            menu.addItem(login)
        }

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Midstile", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    private func addActionItems(to menu: NSMenu, chordMenu: Bool = false) {
        var lastGroup: Int?
        for action in WindowAction.allCases {
            if let lastGroup, lastGroup != action.group {
                menu.addItem(.separator())
            }
            lastGroup = action.group
            let hotKey = action.defaultHotKey
            let item = commandItem(
                title: action.title,
                command: .window(.action(action)),
                key: chordMenu ? action.chordMenuKey : hotKey.menuKeyEquivalent
            )
            if !chordMenu { item.keyEquivalentModifierMask = Self.modifierFlags(hotKey.modifiers) }
            menu.addItem(item)
        }
    }

    private func addDisplayItems(to menu: NSMenu, displays: [Displays.Numbered], chordMenu: Bool) {
        guard !displays.isEmpty else { return }
        menu.addItem(.separator())
        menu.addItem(commandItem(
            title: "Show Display Numbers",
            command: .showDisplayNumbers,
            key: chordMenu ? ChordMenuShortcut.showDisplayNumbersKey : ""
        ))
        for display in displays {
            guard let id = display.id else { continue }
            menu.addItem(commandItem(
                title: "Move to Display \(display.number) — \(display.screen.localizedName)",
                command: .window(.moveToDisplay(id)),
                key: chordMenu ? ChordMenuShortcut.key(forDisplayNumber: display.number) ?? "" : ""
            ))
        }
        let online = DisplayMirror.displays()
        guard online.count > 1 else { return }
        let mirror = commandItem(
            title: "Mirror All Displays to Main",
            command: .toggleDisplayMirroring,
            key: chordMenu ? ChordMenuShortcut.toggleDisplayMirroringKey : ""
        )
        mirror.state = DisplayMirroring.isMirroring(online) ? .on : .off
        menu.addItem(mirror)
    }

    private func addScreenSaverItem(to menu: NSMenu) {
        let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        item.submenu = NSMenu()
        updateScreenSaverItem(item)
        menu.addItem(.separator())
        menu.addItem(item)
        screenSaverItem = item
    }

    private func updateScreenSaverItem(_ item: NSMenuItem) {
        guard let submenu = item.submenu else { return }
        submenu.removeAllItems()
        if #available(macOS 14.4, *) { item.subtitle = nil }
        if let session = screenSaverBlocker.session {
            item.title = "Screen Saver Prevented"
            if case .until(let end) = session {
                let until = ScreenSaverPrevention.untilText(end, now: Date())
                if #available(macOS 14.4, *) {
                    item.subtitle = until
                } else {
                    item.title += " — \(until)"
                }
            }
            submenu.addItem(commandItem(title: "Allow Screen Saver", command: .allowScreenSaver, key: ""))
        } else {
            item.title = "Prevent Screen Saver"
            submenu.addItem(commandItem(title: "Indefinitely", command: .preventScreenSaver, key: ""))
            submenu.addItem(commandItem(title: "For a Limited Time…", command: .preventScreenSaverForLimitedTime, key: ""))
        }
    }

    private func commandItem(title: String, command: MenuCommand, key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(runMenuAction(_:)), keyEquivalent: key)
        item.keyEquivalentModifierMask = []
        item.representedObject = command
        item.target = self
        return item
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
            menuTarget = .focusedWindow(pid: frontmostTargetPID())
            if menu === statusItem?.menu {
                rebuildStatusMenu(menu)
            }
        }
    }

    @objc private func runMenuAction(_ sender: NSMenuItem) {
        guard let command = sender.representedObject as? MenuCommand else { return }
        let target = menuTarget ?? .focusedWindow(pid: frontmostTargetPID())
        run(command, target: target)
    }

    private func run(_ command: MenuCommand, target: WindowTarget) {
        switch command {
        case .window(let command):
            windowManager.perform(command, target: target)
        case .showDisplayNumbers:
            displayNumbers.show()
        case .toggleDisplayMirroring:
            DisplayMirror.toggle()
        case .preventScreenSaver:
            screenSaverBlocker.start(.indefinite)
        case .preventScreenSaverForLimitedTime:
            // The ⌘+⌘ menu gives the focus back to the previous app after its
            // action has run; the window has to take it after that.
            DispatchQueue.main.async { self.timeLimitWindow.show() }
        case .allowScreenSaver:
            screenSaverBlocker.stop()
        }
    }

    @objc private func openAccessibilitySettings() {
        _ = AX.isTrusted(prompt: true)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func showAbout() {
        AboutWindow.show()
    }

    @objc private func toggleStartAtLogin() {
        StartAtLogin.toggle()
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
                guard let self, AX.isTrusted(prompt: false), self.installChordKeyboard() else { return }
                timer.invalidate()
                self.trustTimer = nil
            }
        }
    }

    private func installChordKeyboard() -> Bool {
        guard chordKeyboard.install(
            onChord: { [weak self] in self?.showChordMenu() },
            onSelection: { [weak self] in
                guard let self, self.chordKeyboard.hasSelection else { return }
                self.chordMenu?.cancelTrackingWithoutAnimation()
            }
        ) else {
            logger.error("left+right Command keyboard monitor could not be installed")
            return false
        }
        logger.info("left+right Command keyboard monitor installed")
        return true
    }

    /// The menu the ⌘+⌘ chord opens at the mouse pointer: every window
    /// action, applied to the window under the pointer, or to the frontmost
    /// window when the pointer is not over one (desktop, Dock, menu bar).
    private func showChordMenu() {
        let frontmost = frontmostTargetPID()
        let displays = Displays.numbered()
        // Read once: the window is chosen at this point and the menu opens
        // here, even if the pointer moves while Accessibility is queried.
        let pointer = PointerWindow.location()
        let target: WindowTarget
        switch pointer.map(PointerWindow.find(at:)) ?? .unresolved(pid: nil) {
        case .window(let window): target = .window(window)
        case .nothing: target = .focusedWindow(pid: frontmost)
        case .unresolved(let pid): target = .unresolved(pid: pid)
        }
        let menu = NSMenu(title: "Midstile")
        menu.autoenablesItems = false
        // Names the app, since the target is no longer necessarily the
        // frontmost one.
        var title = "Midstile"
        if let name = target.pid.flatMap({ NSRunningApplication(processIdentifier: $0)?.localizedName }) {
            title += " — \(name)"
        }
        if case .unresolved = target {
            title += " (window not found)"
        }
        let header = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        addActionItems(to: menu, chordMenu: true)
        addDisplayItems(to: menu, displays: displays, chordMenu: true)
        addScreenSaverItem(to: menu)

        // Activating Midstile lets the menu take the keyboard (arrow keys and
        // Return). The target was captured above; afterwards the app that was
        // frontmost gets the focus back, so acting on a window under the
        // pointer does not move the focus away from where the user was typing.
        let selected = !chordKeyboard.hasSelection && presentChordMenu(menu, at: pointer, target: target, frontmost: frontmost)
        let pendingShortcut = chordKeyboard.finishMenu()
        guard !selected, let chordShortcut = pendingShortcut else { return }
        switch chordShortcut {
        case .action(let action):
            run(.window(.action(action)), target: target)
        case .displayNumber(let number):
            guard let id = displays.first(where: { $0.number == number })?.id else {
                NSSound.beep()
                return
            }
            run(.window(.moveToDisplay(id)), target: target)
        case .showDisplayNumbers:
            run(.showDisplayNumbers, target: target)
        case .toggleDisplayMirroring:
            run(.toggleDisplayMirroring, target: target)
        }
    }

    private func presentChordMenu(_ menu: NSMenu, at pointer: CGPoint?, target: WindowTarget, frontmost: pid_t?) -> Bool {
        menuTarget = target
        NSApp.activate()
        defer {
            menuTarget = nil
            chordMenu = nil
            if let frontmost {
                NSRunningApplication(processIdentifier: frontmost)?.activate(options: [])
            }
        }
        var menuLocation = NSEvent.mouseLocation
        if let pointer, let primary = NSScreen.screens.first {
            menuLocation = CoordinateConverter.cocoaRect(
                fromAX: CGRect(origin: pointer, size: .zero),
                primaryScreenHeight: primary.frame.maxY
            ).origin
        }
        guard !chordKeyboard.hasSelection else { return false }
        chordMenu = menu
        return menu.popUp(positioning: nil, at: menuLocation, in: nil)
    }
}
