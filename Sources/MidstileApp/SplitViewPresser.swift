import ApplicationServices
import MidstileCore

/// Presses the system's own tiling item in an app's Window menu. Best effort:
/// it depends on the app having the standard AppKit Window menu and on the
/// English titles listed in MidstileCore's SplitViewMenu.
enum SplitViewPresser {
    /// A ceiling on how many menu items are read, so an app with an enormous
    /// or self-generating menu cannot stall the action.
    private static let maximumItems = 1500
    private static let maximumDepth = 3

    /// Returns true when a matching, enabled item was found and pressed.
    /// `stillTargeted` is asked right before pressing, after the menu walk,
    /// so the press does not land on a window that became main meanwhile.
    static func press(side: SplitSide, pid: pid_t, stillTargeted: () -> Bool) -> Bool {
        let app = AX.application(pid)
        guard let menuBar = AX.element(app, kAXMenuBarAttribute as String) else {
            logger.info("Split View: no menu bar for pid \(pid, privacy: .public)")
            return false
        }
        let topItems = AX.children(menuBar)
        // Only the Window menu is read when there is one, which keeps the walk
        // short; any other menu is read only when it is missing (an app that
        // renamed it, or a non-English system where nothing will match anyway).
        let windowMenus = topItems.filter { AX.string($0, kAXTitleAttribute as String) == "Window" }
        var leaves: [(path: [String], element: AXUIElement)] = []
        for item in (windowMenus.isEmpty ? topItems : windowMenus) {
            let title = AX.string(item, kAXTitleAttribute as String) ?? ""
            collect(item, path: [title], depth: 0, into: &leaves)
        }
        guard let index = SplitViewMenu.bestMatch(among: leaves.map(\.path), side: side) else {
            logger.info("Split View: no tiling menu item among \(leaves.count, privacy: .public) items")
            return false
        }
        let item = leaves[index].element
        if AX.bool(item, kAXEnabledAttribute as String) == false {
            logger.info("Split View: \(leaves[index].path.joined(separator: " > "), privacy: .public) is disabled")
            return false
        }
        guard stillTargeted() else {
            logger.info("Split View: the target is no longer the main window")
            return false
        }
        let pressed = AX.perform(item, kAXPressAction as String)
        logger.info("Split View: pressed \(leaves[index].path.joined(separator: " > "), privacy: .public): \(pressed, privacy: .public)")
        return pressed
    }

    /// Walks menu bar item -> AXMenu -> AXMenuItem (-> AXMenu -> AXMenuItem ...)
    /// and records each leaf item with the titles leading to it.
    private static func collect(
        _ element: AXUIElement,
        path: [String],
        depth: Int,
        into leaves: inout [(path: [String], element: AXUIElement)]
    ) {
        for menu in AX.children(element) {
            for item in AX.children(menu) {
                guard leaves.count < maximumItems else { return }
                let title = AX.string(item, kAXTitleAttribute as String) ?? ""
                if title.isEmpty { continue }
                let itemPath = path + [title]
                let submenus = AX.children(item)
                if submenus.isEmpty {
                    leaves.append((itemPath, item))
                } else if depth < maximumDepth {
                    collect(item, path: itemPath, depth: depth + 1, into: &leaves)
                }
            }
        }
    }
}
