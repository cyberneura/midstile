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
        case hideNotifications
        case showNotifications
        /// The display by its settings key.
        case toggleAutoTile(String)
        case setAutoTile(String, AutoTileSettings.Mode)
        case toggleLeftAlone(AutoTileSettings.App, displayKey: String?)
        case showAutoTileSettings
        case showShortcuts
    }

    /// Captured before the panel opens: the panel covers the window it is
    /// about, and reading it again later could find another one.
    private struct ChordSession {
        let target: WindowTarget
        let displays: [Displays.Numbered]
        /// The settings key of the display under the pointer.
        let displayKey: String?
        /// What the panel offers, so the key does the same as its button.
        let notificationsHidden: Bool
    }

    private var statusItem: NSStatusItem?
    private let windowManager = WindowManager()
    private lazy var autoTile = AutoTile(windowManager: windowManager)
    private lazy var autoTileWindow = AutoTileWindow(autoTile: autoTile)
    private lazy var shortcuts = Shortcuts { [weak self] action in
        guard let self else { return }
        self.windowManager.perform(.action(action), target: .focusedWindow(pid: self.frontmostTargetPID()))
    }
    private lazy var shortcutsWindow = ShortcutsWindow(shortcuts: shortcuts)
    private let chordKeyboard = ChordKeyboard()
    private let displayNumbers = DisplayNumbers()
    private let toast = Toast()
    private let screenSaverBlocker = ScreenSaverBlocker()
    private let notificationHider = NotificationHider()
    private lazy var timeLimitWindow = TimeLimitWindow { [weak self] end in
        self?.screenSaverBlocker.start(.until(end))
    }
    /// The item in the menu that was built last.
    private weak var screenSaverItem: NSMenuItem?
    private let actionPanel = ActionPanel()
    private let quitConfirmation = QuitConfirmation()
    private let updates = Updates(isPackagedApp: AppDelegate.isPackagedApp)
    /// What the ⌘+⌘ panel acts on, from the chord until the panel is done.
    private var chordSession: ChordSession?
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
        quitConfirmation.install()
        setUpStatusItem()
        screenSaverBlocker.onChange = { [weak self] in
            guard let self else { return }
            self.updateStatusIcon()
            // The time limit can end while a menu is open.
            if let item = self.screenSaverItem { self.updateScreenSaverItem(item) }
        }
        trackFrontmostApp()
        autoTile.onChange = { [weak self] in self?.autoTileWindow.reload() }
        autoTile.refresh()

        shortcuts.register()

        // Prompts on first launch. The ⌘+⌘ monitor only receives key events
        // once access is granted, so it is installed when it is.
        let isTrusted = AX.isTrusted(prompt: true)
        // Left hidden by a run that ended without bringing them back.
        if isTrusted { notificationHider.show() }
        if !isTrusted || !installChordKeyboard() {
            waitForTrust()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        chordKeyboard.stop()
        notificationHider.showBeforeQuitting()
        displayNumbers.hide()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        displayNumbers.hide()
        toast.hide()
        // Its display map no longer shows the displays there are.
        finishChord(choosing: nil)
        autoTile.displaysChanged()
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
        addActionItems(to: menu)
        addDisplayItems(to: menu, displays: Displays.numbered())
        addScreenSaverItem(to: menu)
        let isHidden = notificationHider.isHidden
        let notifications: PanelItem = isHidden ? .showNotifications : .hideNotifications
        menu.addItem(commandItem(title: notifications.title, command: isHidden ? .showNotifications : .hideNotifications, key: ""))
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
        menu.addItem(commandItem(title: "Keyboard Shortcuts…", command: .showShortcuts, key: ""))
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
        let about = NSMenuItem(title: "About Midstile", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)
        let licenses = NSMenuItem(title: "Third-Party Licenses", action: #selector(showLicenses), keyEquivalent: "")
        licenses.target = self
        menu.addItem(licenses)
        if let updates {
            menu.addItem(updates.menuItem())
        }

        menu.addItem(.separator())
        // No key equivalent: ⌘Q goes through QuitConfirmation, and a click
        // quits without asking.
        let quit = NSMenuItem(title: "Quit Midstile", action: #selector(quit), keyEquivalent: "")
        quit.target = self
        menu.addItem(quit)
    }

    private func addActionItems(to menu: NSMenu) {
        var lastGroup: Int?
        for action in WindowAction.allCases {
            if let lastGroup, lastGroup != action.group {
                menu.addItem(.separator())
            }
            lastGroup = action.group
            let hotKey = shortcuts.workingHotKey(for: action)
            let item = commandItem(
                title: action.title,
                command: .window(.action(action)),
                key: hotKey?.menuKeyEquivalent ?? ""
            )
            item.keyEquivalentModifierMask = Self.modifierFlags(hotKey?.modifiers ?? [])
            menu.addItem(item)
            if action == .tileWindows {
                let settings = commandItem(title: "Auto Tile…", command: .showAutoTileSettings, key: "")
                settings.state = autoTile.isAnyDisplayOn ? .on : .off
                menu.addItem(settings)
            }
        }
    }

    private func addDisplayItems(to menu: NSMenu, displays: [Displays.Numbered]) {
        guard !displays.isEmpty else { return }
        menu.addItem(.separator())
        menu.addItem(commandItem(
            title: PanelItem.showDisplayNumbers.title,
            command: .showDisplayNumbers,
            key: ""
        ))
        for display in displays {
            guard let id = display.id else { continue }
            menu.addItem(commandItem(
                title: "Move to Display \(display.number) — \(display.screen.localizedName)",
                command: .window(.moveToDisplay(id)),
                key: ""
            ))
        }
        let online = DisplayMirror.displays()
        guard online.count > 1 else { return }
        let mirror = commandItem(
            title: PanelItem.toggleDisplayMirroring.title,
            command: .toggleDisplayMirroring,
            key: ""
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
            // A click on Midstile's own status item is not one in another
            // app, which is what the panel watches for.
            finishChord(choosing: nil)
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
            timeLimitWindow.show()
        case .allowScreenSaver:
            screenSaverBlocker.stop()
        case .hideNotifications:
            hideNotifications()
        case .showNotifications:
            notificationHider.show()
        case .toggleAutoTile(let key):
            autoTile.update { $0[key].isOn.toggle() }
            showAutoTileToast(for: key)
        case .setAutoTile(let key, let mode):
            autoTile.update { $0[key].mode = mode }
            showAutoTileToast(for: key)
        case .toggleLeftAlone(let app, let displayKey):
            let isLeftAlone = !autoTile.settings.leavesAlone(app.id)
            autoTile.update { $0.setLeftAlone(isLeftAlone, app) }
            showAutoTileToast(isLeftAlone ? "Leaves \(app.name) Alone" : "Includes \(app.name)", for: displayKey)
        case .showAutoTileSettings:
            autoTileWindow.show()
        case .showShortcuts:
            shortcutsWindow.show()
        }
    }

    private func hideNotifications() {
        let message: String
        switch notificationHider.hide() {
        case .hidden: return
        case .nothingToHide: message = "No Notifications to Hide"
        case .failed: message = "Notifications Could Not Be Hidden"
        }
        if let screen = NSScreen.main { toast.show(message, on: screen) }
    }

    /// The panel closes with the choice, and with few windows on the display
    /// nothing else may be seen to change.
    private func showAutoTileToast(for key: String) {
        showAutoTileToast(autoTile.settings[key].mode.title, for: key)
    }

    private func showAutoTileToast(_ text: String, for key: String?) {
        guard let screen = NSScreen.screens.first(where: { Displays.key(of: $0) == key }) else { return }
        toast.show("Auto Tile: \(text)", on: screen)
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
                guard let self, AX.isTrusted(prompt: false) else { return }
                if !self.autoTile.isRunning { self.autoTile.refresh() }
                if !self.notificationHider.isHidden { self.notificationHider.show() }
                guard self.installChordKeyboard() else { return }
                timer.invalidate()
                self.trustTimer = nil
            }
        }
    }

    private func installChordKeyboard() -> Bool {
        guard chordKeyboard.install(
            onChord: { [weak self] in self?.showChordPanel() },
            onSelection: { [weak self] in
                guard let self, self.chordKeyboard.hasSelection else { return }
                self.finishChord(choosing: nil)
            }
        ) else {
            logger.error("left+right Command keyboard monitor could not be installed")
            return false
        }
        logger.info("left+right Command keyboard monitor installed")
        return true
    }

    /// The panel the ⌘+⌘ chord opens around the mouse pointer: every window
    /// action, applied to the window under the pointer, or to the frontmost
    /// window when the pointer is not over one (desktop, Dock, menu bar).
    private func showChordPanel() {
        let frontmost = frontmostTargetPID()
        let displays = Displays.numbered()
        // Read once: the window is chosen at this point and the panel opens
        // around it, even if the pointer moves while Accessibility is queried.
        let pointer = PointerWindow.location()
        let target: WindowTarget
        switch pointer.map(PointerWindow.find(at:)) ?? .unresolved(pid: nil) {
        case .window(let window): target = .window(window)
        case .nothing: target = .focusedWindow(pid: frontmost)
        case .unresolved(let pid): target = .unresolved(pid: pid)
        }
        let session = ChordSession(
            target: target,
            displays: displays,
            displayKey: Displays.key(at: pointer),
            notificationsHidden: notificationHider.isHidden
        )
        chordSession = session
        // A key pressed while the window was looked up chooses right away,
        // without the panel. Asked again after the content is made, which
        // reads the window's frame and can take as long.
        guard !chordKeyboard.hasSelection else {
            finishChord(choosing: nil)
            return
        }
        let content = panelContent(for: session)
        guard !chordKeyboard.hasSelection else {
            finishChord(choosing: nil)
            return
        }
        // The panel does not activate Midstile, so the app that was frontmost
        // keeps the focus: acting on a window under the pointer does not move
        // it away from where the user was typing.
        actionPanel.show(
            content,
            centeredOn: pointer,
            onChoose: { [weak self] choice in self?.finishChord(choosing: choice) },
            onDismiss: { [weak self] in self?.finishChord(choosing: nil) }
        )
    }

    /// What the panel shows, as it is now: the panel is not kept up to date
    /// while it is open.
    private func panelContent(for session: ChordSession) -> ActionPanel.Content {
        // Names the app, since the target is not necessarily the frontmost one.
        let app = session.target.pid.flatMap { NSRunningApplication(processIdentifier: $0) }
        let online = DisplayMirror.displays()
        var windowFound = true
        if case .unresolved = session.target { windowFound = false }
        return ActionPanel.Content(
            appName: app?.localizedName,
            appIcon: app?.icon,
            windowFound: windowFound,
            rows: PanelLayout.rows(screenSaver: screenSaverBlocker.session, canMirror: online.count > 1, notificationsHidden: session.notificationsHidden, now: Date()),
            shortcuts: Dictionary(uniqueKeysWithValues: WindowAction.allCases.compactMap { action in
                shortcuts.workingHotKey(for: action).map { (action, $0) }
            }),
            isMirroring: DisplayMirroring.isMirroring(online),
            autoTile: session.displays.first { Displays.key(of: $0.screen) == session.displayKey }
                .map { ($0.number, autoTile.settings[Displays.key(of: $0.screen)].mode) },
            autoTileApp: app.flatMap { AutoTile.app($0) }.map { ($0, autoTile.settings.leavesAlone($0.id)) },
            displays: session.displays.compactMap { display in
                display.id.map {
                    ActionPanel.Display(number: display.number, name: display.screen.localizedName, id: $0, frame: display.frame)
                }
            },
            windowFrame: session.target.window?.frame
        )
    }

    /// Ends what a chord began, with the pressed button if there is one. It
    /// has to run once for every chord, panel or not: the keyboard monitor
    /// opens nothing new until `finishMenu` is called.
    private func finishChord(choosing choice: ActionPanel.Choice?) {
        // Closing the panel makes it resign key, which comes back here.
        guard let session = chordSession else { return }
        chordSession = nil
        actionPanel.close()
        let pendingShortcut = chordKeyboard.finishMenu()
        if let choice {
            if let command = command(for: choice, displayKey: session.displayKey) {
                run(command, target: session.target)
            }
            return
        }
        guard let pendingShortcut else { return }
        switch pendingShortcut {
        case .action(let action):
            run(.window(.action(action)), target: session.target)
        case .displayNumber(let number):
            guard let id = session.displays.first(where: { $0.number == number })?.id else {
                NSSound.beep()
                return
            }
            run(.window(.moveToDisplay(id)), target: session.target)
        case .showDisplayNumbers:
            run(.showDisplayNumbers, target: session.target)
        case .toggleDisplayMirroring:
            run(.toggleDisplayMirroring, target: session.target)
        case .toggleNotifications:
            run(session.notificationsHidden ? .showNotifications : .hideNotifications, target: session.target)
        }
    }

    private func command(for choice: ActionPanel.Choice, displayKey: String?) -> MenuCommand? {
        switch choice {
        case .display(let id): return .window(.moveToDisplay(id))
        case .item(.action(let action)): return .window(.action(action))
        case .avoidingNotifications(let action): return .window(.avoidingNotifications(action))
        case .item(.showDisplayNumbers): return .showDisplayNumbers
        case .item(.toggleDisplayMirroring): return .toggleDisplayMirroring
        case .autoTile(let mode): return displayKey.map { .setAutoTile($0, mode) }
        case .toggleLeftAlone(let app): return .toggleLeftAlone(app, displayKey: displayKey)
        case .item(.toggleAutoTile): return displayKey.map(MenuCommand.toggleAutoTile)
        case .item(.preventScreenSaver): return .preventScreenSaver
        case .item(.preventScreenSaverForLimitedTime): return .preventScreenSaverForLimitedTime
        case .item(.allowScreenSaver): return .allowScreenSaver
        case .item(.hideNotifications): return .hideNotifications
        case .item(.showNotifications): return .showNotifications
        }
    }
}
