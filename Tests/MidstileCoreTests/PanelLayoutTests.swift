import XCTest
@testable import MidstileCore

final class PanelLayoutTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let utc = TimeZone(identifier: "UTC")!

    private func items(in rows: [[PanelSection]]) -> [PanelItem] {
        rows.flatMap { $0 }.flatMap { section -> [PanelItem] in
            if case .buttons(let items) = section.content { return items }
            return []
        }
    }

    func testEveryActionHasOneButtonExceptTheTwoTheDisplayMapReplaces() {
        // Arrange
        let rows = PanelLayout.rows(screenSaver: nil, canMirror: true, notificationsHidden: false, now: now)

        // Act
        let actions = items(in: rows).compactMap { item -> WindowAction? in
            if case .action(let action) = item { return action }
            return nil
        }

        // Assert
        let expected = Set(WindowAction.allCases).subtracting([.previousDisplay, .nextDisplay])
        XCTAssertEqual(Set(actions), expected)
        XCTAssertEqual(actions.count, expected.count, "an action has two buttons")
    }

    func testSectionsFitTheirColumns() {
        // Arrange
        let sessions: [ScreenSaverPrevention.Session?] = [nil, .indefinite, .until(now.addingTimeInterval(60))]

        for session in sessions {
            // Act
            let rows = PanelLayout.rows(screenSaver: session, canMirror: true, notificationsHidden: false, now: now)

            // Assert
            for row in rows {
                XCTAssertTrue((1...2).contains(row.count))
                for (section, capacity) in zip(row, [PanelLayout.leftColumnButtons, PanelLayout.rightColumnButtons]) {
                    guard case .buttons(let items) = section.content else { continue }
                    XCTAssertFalse(items.isEmpty, section.title)
                    XCTAssertLessThanOrEqual(items.count, capacity, section.title)
                }
            }
        }
    }

    func testTheDisplayMapIsThereOnce() {
        // Arrange
        let rows = PanelLayout.rows(screenSaver: nil, canMirror: false, notificationsHidden: false, now: now)

        // Act
        let maps = rows.flatMap { $0 }.filter { $0.content == .displayMap }

        // Assert
        XCTAssertEqual(maps.count, 1)
    }

    func testMirrorButtonNeedsASecondDisplay() {
        // Arrange / Act
        let single = items(in: PanelLayout.rows(screenSaver: nil, canMirror: false, notificationsHidden: false, now: now))
        let several = items(in: PanelLayout.rows(screenSaver: nil, canMirror: true, notificationsHidden: false, now: now))

        // Assert
        XCTAssertFalse(single.contains(.toggleDisplayMirroring))
        XCTAssertTrue(single.contains(.showDisplayNumbers))
        XCTAssertTrue(several.contains(.toggleDisplayMirroring))
    }

    func testScreenSaverButtonsFollowTheSession() {
        // Arrange
        let prevent: Set<PanelItem> = [.preventScreenSaver, .preventScreenSaverForLimitedTime]
        let end = now.addingTimeInterval(90 * 60)

        // Act
        let off = PanelLayout.rows(screenSaver: nil, canMirror: true, notificationsHidden: false, now: now)
        let on = PanelLayout.rows(screenSaver: .indefinite, canMirror: true, notificationsHidden: false, now: now)
        let limited = PanelLayout.rows(screenSaver: .until(end), canMirror: true, notificationsHidden: false, now: now, timeZone: utc)

        // Assert
        XCTAssertTrue(prevent.isSubset(of: items(in: off)))
        XCTAssertFalse(items(in: off).contains(.allowScreenSaver))
        for rows in [on, limited] {
            XCTAssertTrue(items(in: rows).contains(.allowScreenSaver))
            XCTAssertTrue(prevent.isDisjoint(with: items(in: rows)))
        }
        XCTAssertEqual(on.flatMap { $0 }.compactMap(\.note), [])
        XCTAssertEqual(
            limited.flatMap { $0 }.compactMap(\.note),
            [ScreenSaverPrevention.untilText(end, now: now, timeZone: utc)]
        )
    }

    func testNotificationButtonFollowsWhetherTheyAreHidden() {
        // Act
        let shown = items(in: PanelLayout.rows(screenSaver: nil, canMirror: true, notificationsHidden: false, now: now))
        let hidden = items(in: PanelLayout.rows(screenSaver: nil, canMirror: true, notificationsHidden: true, now: now))

        // Assert
        XCTAssertTrue(shown.contains(.hideNotifications) && !shown.contains(.showNotifications))
        XCTAssertTrue(hidden.contains(.showNotifications) && !hidden.contains(.hideNotifications))
    }

    func testLabelsAreDistinctAndKeysMatchTheChordShortcuts() {
        // Arrange
        let all = items(in: PanelLayout.rows(screenSaver: nil, canMirror: true, notificationsHidden: false, now: now)) + [.allowScreenSaver, .showNotifications]

        // Act
        let labels = all.map(\.label)

        // Assert
        XCTAssertEqual(Set(labels).count, labels.count)
        XCTAssertEqual(ChordMenuShortcut(key: PanelItem.showDisplayNumbers.key ?? "", flags: 0), .showDisplayNumbers)
        XCTAssertEqual(ChordMenuShortcut(key: PanelItem.toggleDisplayMirroring.key ?? "", flags: 0), .toggleDisplayMirroring)
        for item in [PanelItem.hideNotifications, .showNotifications] {
            XCTAssertEqual(ChordMenuShortcut(key: item.key ?? "", flags: 0), .toggleNotifications)
        }
        for action in WindowAction.allCases {
            XCTAssertEqual(ChordMenuShortcut(key: PanelItem.action(action).key ?? "", flags: 0), .action(action))
        }
        XCTAssertNil(PanelItem.preventScreenSaver.key)
    }

    func testOnlyWindowActionsNeedAWindow() {
        // Rescue walks every window, and Restore the ones it remembers, so
        // both work without a target.
        let withoutTarget: Set<WindowAction> = [.rescueOffscreenWindows, .restorePreviousPosition]
        for action in withoutTarget {
            XCTAssertFalse(PanelItem.action(action).needsWindow, action.rawValue)
        }
        XCTAssertFalse(PanelItem.showDisplayNumbers.needsWindow)
        XCTAssertFalse(PanelItem.toggleDisplayMirroring.needsWindow)
        XCTAssertFalse(PanelItem.toggleAutoTile.needsWindow)
        XCTAssertFalse(PanelItem.preventScreenSaver.needsWindow)
        XCTAssertFalse(PanelItem.hideNotifications.needsWindow)
        XCTAssertFalse(PanelItem.showNotifications.needsWindow)
        for action in WindowAction.allCases where !withoutTarget.contains(action) {
            XCTAssertTrue(PanelItem.action(action).needsWindow, action.rawValue)
        }
    }
}
