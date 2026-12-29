# AGENTS.md

Guidance for people and agents working on Midstile.

## Layout

- `Sources/MidstileCore/` — pure logic, no AppKit and no Accessibility. Geometry (coordinate conversion, placements, display ordering, moving between displays, clamping), off-screen detection, grid tiling, what an action moved and how to put it back, the strip kept free for notifications, the settings and the order of automatic tiling, gentle arrange and the stacking order it asks for, the left/right Command chord state machine, the ⌘+⌘ panel's sections, its place on screen, its display map and its arrow-key navigation, the decision for the window under the pointer, the display mirroring toggle, the end and the menu text of the screen saver prevention, when hidden notifications come back, the Split View menu title matching, the login item's menu state, the About window's text, the ⌘Q recognition, the action list with default shortcuts, the shortcuts as the user changed them, and the generated `Licenses.swift`. Everything here is covered by `Tests/MidstileCoreTests`.
- `Sources/MidstileApp/` — the menu bar app. `AX.swift` wraps the Accessibility C API, `WindowManager.swift` carries out actions, `PointerWindow.swift` finds the window under the pointer, `SplitViewPresser.swift` walks the Window menu, `WindowList.swift` reads the window server's list, `WindowStacker.swift` puts windows in a stacking order, `AutoTile.swift` watches the windows of the automatically tiled displays, `AutoTileWindow.swift` lists the displays with their switches and the apps left alone, `HotKeyCenter.swift` registers Carbon hot keys, `Shortcuts.swift` keeps the shortcut settings and registers them, `ShortcutsWindow.swift` changes them, `ChordKeyboard.swift` handles the ⌘+⌘ chord and the panel's letter and digit keys, `ActionPanel.swift` shows the ⌘+⌘ panel, `PanelViews.swift` holds its buttons and display map, `PanelIcon.swift` draws the buttons' pictures, `DisplayNumbers.swift` shows display numbers, `Toast.swift` shows a short message in the middle of a display, `DisplayMirror.swift` mirrors the displays, `ScreenSaverBlocker.swift` holds the power assertion against the screen saver, `TimeLimitWindow.swift` asks how long to hold it, `NotificationHider.swift` hides the notifications, `StartAtLogin.swift` registers the login item, `AboutWindow.swift` shows the version and build time, `Updates.swift` holds Sparkle's updater behind Check for Updates…, `QuitConfirmation.swift` asks before ⌘Q quits, and `AppDelegate.swift` owns the status item and menus.
- `packaging/Info.plist` — the Info.plist of the assembled `Midstile.app`. `make-app.sh` fills in the version and `MidstileBuiltAt`; the Sparkle keys are written in it (see "Updates"). `Sources/MidstileApp/Info.plist` is a different, development-only file linked into the bare executable so `swift run` behaves as an agent.
- `packaging/Artwork/` holds the app icon masters for the large and small macOS icon sizes. `packaging/Resources/` holds the compiled icon and asset catalog. The separate menu bar templates live in `Sources/MidstileApp/Resources/` (`MenuBarIconAwake.png` while the screen saver is prevented); a new file there has to be added to `Package.swift` and to `scripts/make-app.sh`.
- `scripts/make-app.sh` assembles `dist/Midstile.app`; `scripts/local-deploy.sh` builds, notarizes and installs it as `/Applications/Midstile.app`; `scripts/generate-third-party-notices.sh` writes the notices (run it after adding a dependency or changing LICENSE).
- `VERSION` is the app version (`make-app.sh` writes it into the bundle). Pushing an unreleased `VERSION` to `main` releases it (see "Releases").
- `scripts/make-dmg.sh` packs the app into `dist/Midstile-<version>.dmg`; `scripts/notarize.sh` notarizes and staples an app or dmg; `scripts/make-appcast.sh` signs the dmg for Sparkle and writes `appcast.xml`, checked with `scripts/verify-update-signature.swift`; `scripts/release-decide.sh`, `scripts/check-release-tag.sh` and `scripts/release.sh` belong to the release workflow.

Keep new logic in Core whenever it can be expressed without AppKit, and test it there. The app layer should only read windows, ask Core, and write the answer back.

## Building and checking

Midstile is AppKit/Carbon/Accessibility code, so it only compiles on macOS.

- **On a Mac**: `swift build` and `swift test`. Claude Code's command sandbox blocks the Swift build system's writes (`Operation not permitted` on `manifest.json`, also with `--build-system native` and a scratch path in `$TMPDIR`), so they need the sandbox turned off. `.j-menu.yaml` has entries to run the debug build (optionally with a log stream) and to build and install `/Applications/Midstile.app` (`scripts/local-deploy.sh`).
- **On Linux** (no Swift toolchain): **the `test` job of `.github/workflows/test.yml` (macOS, `swift build` + `swift test`) is the compiler**: push, read the failure (`gh run view <id> --log-failed`), fix, push again.

A passing build and test run means the code compiles and Core's tests pass; it says nothing about runtime behaviour, which needs a real Mac with the Accessibility permission granted. When logic depends on how macOS reports windows (AX hit tests, the window list, window levels), measure it with a small script before building on it: `swift some.swift` run from a terminal that has the Accessibility permission. AppKit calls such as `NSWindow.windowNumber(at:belowWindowWithWindowNumber:)` need `_ = NSApplication.shared` first, or they return 0.

The package uses swift-tools-version 5.10, so the Swift 5 language mode: concurrency diagnostics are warnings, not errors. Callbacks from C/AppKit that are known to arrive on the main thread hop into main-actor code with `MainActor.assumeIsolated`.

## Coordinate systems

Core works in **Accessibility coordinates**: origin at the top-left corner of the primary display (the one whose origin is (0, 0) in NSScreen, `NSScreen.screens[0]`), y growing downwards, spanning all displays. AXPosition/AXSize use this space, so Core's results go to AX unchanged.

NSScreen uses AppKit coordinates: origin at the bottom-left of the same primary display, y growing upwards. `CoordinateConverter.axRect(fromCocoa:primaryScreenHeight:)` flips about the primary display's height (`y_ax = H_primary - maxY_cocoa`). A display above the primary has a negative AX y; a display to the left has a negative x in both systems. Tests cover left/above/below layouts.

Halves and maximize use the display's `visibleFrame` (without menu bar and Dock), converted the same way. Odd widths give the left half the smaller part so the halves meet exactly.

## Left + right Command detection

A session event tap feeds the raw flags of `.flagsChanged` events to `ChordDetector`. The raw value carries the device-dependent bits that tell the keys apart: `NX_DEVICELCMDKEYMASK` (0x08) and `NX_DEVICERCMDKEYMASK` (0x10). The detector:

- triggers once when both bits are set and no Shift / Control / Option / Fn is held (Caps Lock is ignored);
- does not trigger again while both are held; releasing either re-arms it;
- if another modifier is held together with a Command key, cancels until both Command keys are up.

The panel is opened on the next main run-loop turn (see "The ⌘+⌘ panel"). The event tap is installed once `AXIsProcessTrusted` turns true (polled every 2 s). It runs on a separate thread so slow AX lookups do not delay keyboard input. From the chord until `finishMenu()`, the tap takes the panel's letter and digit keys and accepts them with or without Command held. A key pressed while the target is looked up is applied to the captured target, and the panel is not shown.

Displays are numbered using `ScreenLayout.ordered`. A menu item or a display on the panel's map captures the display ID so it still targets the same display after a layout change. The number overlays use click-through panels, dismissed by a mouse-down anywhere or after five seconds.

### The ⌘+⌘ panel's target window

The panel acts on the window under the pointer, captured before the panel opens (`PointerWindow`). The pointer comes from `CGEvent(source: nil).location` (AX coordinates), read once: the panel opens around that point too, even if the pointer moves during the lookup.

The window server's list alone cannot say what is under the pointer: the system keeps invisible, click-through windows over the screen (Notification Center has one covering the primary display on layer 21). Two hit tests that skip click-through windows are asked, and `WindowHitTest.decide` (Core, tested) combines them:

- **Accessibility**: `AXUIElementCopyElementAtPosition`. The element's window is the element itself if it is one, its `AXWindow`, or the nearest window among its parents (over a sheet: the sheet's parent, which is the one to move). Over the menu bar it returns `AXMenuBar` / `AXMenuBarItem`.
- **Click target**: `NSWindow.windowNumber(at:belowWindowWithWindowNumber:)` gives the window a click would reach, looked up by number in `CGWindowListCopyWindowInfo(.optionOnScreenOnly, .excludeDesktopElements)` for its pid, layer and bounds (no Screen Recording permission needed for these keys). It needs an `NSApplication`; in a bare script it returns 0.

Decision:

0. The pointer on one of Midstile's own windows (About, licenses) means no window, by either hit test: the window hidden behind it is not acted on.
1. AX found a window: it is the target if its frame contains the pointer, the list has a visible window of that app there (any layer, so panels are targets themselves), and the click target, if any, belongs to the same app (the two disagree only when one is wrong, e.g. AX looking through a Quick Look preview on some releases; then `unresolved`). Not in the list means Finder's desktop: no window. In the list but not confirmed: `unresolved`.
2. AX found an element with no window: the menu bar or a status item means no window; a click target of the same app is matched by frame when it is ordinary (layer 0; content that does not lead to its window; `WindowHitTest.matchingIndex`: all four edges within 2 pt, exactly one candidate), means no window if it is the Dock's or the menu bar's own window (by layer and by owner: Dock, Window Server), and is `unresolved` otherwise (a panel, or an app window on one of those layers, which Electron allows); a click target of another app, or none, means no window (the Dock).
3. AX did not answer (a hung app): a layer-0 click target is matched by frame; the Dock's or menu bar's own window, or no click target, mean no window; anything else (a panel, including one on the status item layer, which apps also use) is `unresolved`, so the window behind it is never picked.
4. With no window under the pointer the frontmost app's focused window is used, as for the shortcuts. An `unresolved` target shows "window not found" in the header and switches off the buttons that need the window (`PanelItem.needsWindow`) and the displays on the map, leaving Rescue, Numbers, Mirror, the screen saver and the notifications; the keys of the ones switched off beep instead of acting on another window or display. Tile and Gentle Arrange fall back to the display under the mouse only for the frontmost-app target; for a picked window whose frame cannot be read at run time they beep.

The focus is not moved to the target: the panel does not activate Midstile, and the action works on the window through AX wherever it is in the stacking order (Gentle Arrange can move the focus to the lowest window, see "Gentle arrange"; Split View still activates the target app, because the Window menu needs it, and falls back to the plain half when the window does not read back as main after `raise()` or stops being main before the menu item is pressed). The shortcuts and the menu bar menu keep acting on the frontmost app's focused window.

## The ⌘+⌘ panel

`ActionPanel` is a borderless `NSPanel` with `.nonactivatingPanel` that overrides `canBecomeKey`: it takes the keyboard without activating Midstile. Measured on macOS 27 with the panel key: `NSWorkspace.frontmostApplication` stays the app the user was in and gets the keyboard back when the panel closes, real key presses reach the panel, `NSApp.isActive` is true and the system-wide `AXFocusedApplication` is Midstile. So the target is taken from the frontmost app, never from the AX focus. `hidesOnDeactivate` has to be false, or a panel of an app that is not active never shows.

- **Content**: `PanelLayout.rows` (Core, tested) gives the rows of sections; `PanelContentView` lays them out with fixed frames in a flipped view. The left column is four buttons wide, the right one two. Previous and Next Display have no button, since the map replaces them, but their keys work.
- **Pictures**: `PanelIcon` draws them (a display outline with the windows as the action leaves them). They are not SF Symbols, so they are the same on every macOS release.
- **Text**: the labels, the key hints and the display names use `labelColor`. `secondaryLabelColor` is too pale to read at 9 to 10 pt on the translucent panel.
- **Display map**: `DisplayMap` (Core, tested) scales the displays' AX frames into the map's area and maps the target window's frame onto it. The window mark lies under the display buttons, which are translucent, so the numbers stay readable.
- **Place**: `ScreenLayout.panelFrame` (Core, tested) centres the panel on the pointer and moves it into the visible frame of the pointer's display. The button the panel opens under, if any, takes no click until the pointer moves or a first click is over (`PanelControl.isArmed`), so a click that follows the chord by accident presses nothing.
- **Keys**: letters and digits are taken by the event tap, not by the panel, so they also work before the panel is on screen. The panel handles Escape, the arrow keys (`PanelNavigation`, Core, tested: Left and Right walk a row in reading order, with the displays in number order; Up and Down go to a display straight above or below on the map, else to the nearest button of the next row) and Return, Enter or Space, in `keyDown` and in `performKeyEquivalent`, which is where a key arrives while Command is still down.
- **Hold menu**: holding the mouse button on Auto Tile, Maximize or Tile, or clicking its bottom right corner, opens an `NSMenu`: for Auto Tile the modes of the display under the pointer (`AutoTileSettings.Mode`, Core, tested) and leaving the app in the header alone, for the other two the action with the notification strip left free. Letting go of the button can close the menu, depending on how long it was held; it is then opened again. Closing the panel closes the menu.
- **Toast**: a change of Auto Tile from the panel is confirmed for 2 s in the middle of its display (`Toast`), since the panel closes at once and the windows may already be where they belong. The toast is never key; a click closes it. Changes in the Auto Tile window show in its switches and have no toast.
- **Highlight**: one for the pointer and the arrow keys. `PanelContentView` tracks the mouse for all buttons with `.activeAlways`. Nothing is highlighted when the panel opens.
- **Closing**: Escape, the panel resigning key, a mouse-down in another app (a global monitor, for a panel that does not resign key over the click or never became key), the menu bar menu opening, or a change of the displays. The panel must not stay open unattended: until `finishMenu()` the tap takes letter keys from every app. Every way goes through `AppDelegate.finishChord`, which calls `ChordKeyboard.finishMenu()` exactly once per chord; without that call the tap never opens a panel again. `ActionPanel.close` forgets the panel before ordering it out, because that makes it resign key and would come back in.
- **While open**: the content is what was true at the chord. A time limit that ends meanwhile leaves the Allow button, which then does nothing.

To look at the panel without the chord, compile `ActionPanel.swift`, `PanelViews.swift`, `PanelIcon.swift` and `Displays.swift` with a small `main.swift` against `.build/debug/MidstileCore.o` (`swiftc -I .build/debug`): `PanelContentView` renders off screen with `cacheDisplay(in:to:)`, and `ActionPanel.show` works from any accessory process. The off-screen render has a flat background, so it shows the layout but not how a colour reads on the real, translucent panel. A panel shown with `ActionPanel.show` is key: it takes whatever is typed on the Mac until it closes.

## Moving a full-screen window to another display

1. Set `AXFullScreen` to false and poll (0.1 s, 3 s timeout) until it reads false.
2. Wait 0.7 s more: the attribute flips when the exit animation starts, and the frame is only the restored one after it ends.
3. Find the window's display (largest intersection), the next/previous display (`ScreenLayout.ordered`: left to right, then top to bottom, wrapping), and move the frame with `ScreenLayout.moveRect` (proportional to the visible frames, then clamped).
4. Wait 0.3 s, set `AXFullScreen` to true, and poll until it reads true (logged if not).

`AXFullScreen` is not in the AX headers but every AppKit window exposes it. Actions are serialised in `WindowManager`, so a second shortcut during this sequence waits.

## Mirroring all displays to the main one

`DisplayMirror` sets the mirror source of every other online display to the main one with `CGConfigureDisplayMirrorOfDisplay`, completed with `.forAppOnly`: macOS restores the arrangement when the process ends, also on a crash. Never disable displays instead: a disabled DisplayLink display is destroyed and needs a restart to come back.

`DisplayMirroring.toggle` (Core, tested) treats any mirroring as "on", whoever set it up, and turns it off by setting the mirror source of the mirroring displays to null; macOS then restores their previous positions and resolutions. This is `.forAppOnly` too, so mirroring set up in System Settings returns when Midstile quits. `CGRestorePermanentDisplayConfiguration` is not used: measured on macOS 27, it left a session-only layout unchanged. `NSScreen.screens` leaves out mirroring displays; use the online display list to see them. A display connected while mirroring is not mirrored until the toggle is turned off and on.

## Preventing the screen saver

`ScreenSaverBlocker` holds one `PreventUserIdleDisplaySleep` power assertion; macOS releases it when the process ends, also on a crash. The end is a `DispatchSourceTimer` with a wall-clock deadline: a `Timer` stops counting while the Mac sleeps (closing the lid still does that) and ignores changes of the system clock. It fires on the main queue, which the main run loop also serves while a menu is open (measured in the event tracking mode). `ScreenSaverPrevention` (Core, tested) computes the end and the menu text. The end is limited to less than a year because the menu shows it without the year. `pmset -g assertions` shows whether the assertion is held. Measured on macOS 27: `loginwindow`, which starts the screen saver, sees the assertion and logs "PMNoDisplaySleepEnabled so do not launch screen saver" (`/usr/bin/log show --info --debug`). It then looks again only after another full idle period, so the screen saver can start later than expected once the prevention ends.

`TimeLimitWindow` is a non-activating panel, like the ⌘+⌘ panel. Measured on macOS 27: an accessory app's `NSApp.activate()` only works right after a click on one of its own windows or menus. After the Return key on the ⌘+⌘ panel, or with no input at all, the app stays inactive and an ordinary window opens without the keyboard, behind the active app. A non-activating panel becomes key in both cases. About and the licenses are still ordinary windows.

## Hiding notifications

`NotificationHider` moves the window with the notifications 30000 pt up and left with `AXPosition`, and back; `NotificationHiding` (Core, tested) decides when. There is no public API for notifications of other apps. The `Close` action every banner has in Accessibility dismisses it and is not used: hidden notifications have to come back. Measured on macOS 27.0 with banners:

- They are in one window of `com.apple.notificationcenterui` (`AXSystemDialog`, as large as the primary display, layer 21), which exists only while there are some. Each is an element with an `AXNotificationCenter…` subrole and a UUID as its `AXIdentifier`.
- One that arrives while the window is away is put into it, unseen. `AXLayoutChanged` is reported, and an identifier that was not there when they were hidden brings the window back. Notification Center is observed only while its window is away.
- When the last hidden one expires the window closes, and the next one opens in its usual place. Opening Notification Center puts the window back too.
- One that stays until it is answered keeps the window open, so a window left away would swallow every later notification. The observer therefore stays until the window is seen back in place, a read that is not complete counts as no answer and is made again after 1 s, and a launch brings back what a crash left away.
- Desktop widgets are windows of the same process: only windows with notifications in them are moved.
- Not measured: alerts that stay, and stacks of them. A stack is compared by its texts as well as its identifier.

## Start at login

`StartAtLogin` uses `SMAppService.mainApp`; `LoginItem` (Core, tested) maps the status to the menu item's check mark, title and next step. `requiresApproval` means the user turned Midstile off in System Settings ▸ General ▸ Login Items: registering again is refused, so the item opens those settings instead. The item is only in the menu bar menu of the assembled app: the service belongs to the bundle, and a bare `swift run` executable has none.

## About window

The About window is Midstile's own, because the standard About panel has no second line under the version. The second line is the build time: `make-app.sh` writes Unix seconds into `MidstileBuiltAt` (`SOURCE_DATE_EPOCH` if set, else the clock), and `AboutText` (Core, tested) turns them into the local time of the Mac showing it, so a release built on a UTC runner still reads in the user's zone. The zone abbreviation comes from `localtime_r` (`tm_zone`), not Foundation: measured with English as the display language in Asia/Tokyo, `DateFormatter` gives "GMT+9". A `swift run` build has no build time and shows "Development build" alone.

## Gentle arrange

`GentleArrange.arrange` (Core, tested) returns a frame for every window of the display. Windows keep their size; `WindowManager` moves them with `AXWindow.setPosition`. A window larger than the area in one direction starts at the area's edge in that direction and reaches past the far one.

- **Places**: a `Slot` is a share of the free space left of and above the window, so (0, 0) is the top-left corner for a window of any size and (0, 0.5) the middle of the left edge. Two windows get the two diagonals to choose from, three the four sets of three corners, four the corners. From five on the corners are taken and the rest is split over the four edges in every possible way (evenly only, for more than 12 on one pair of edges). One window is only moved into the area.
- **Who goes where**: within a layout the windows take the slots so that they move least in total (`assignment`, the Hungarian algorithm).
- **Which layout**: up to four windows the one that moves them least, so each goes to a corner near it, also when other corners would overlap less. From five on the one that hides the least of the title bars (a 28 pt strip, under the windows in front of it), then the least overlap, then the least movement. In that layout two windows then change places as long as that brings at least a twentieth of a title bar into sight (`exchanged`): the nearest place is not always the best one for a window's size. Less overlap alone does not make windows change places. Arranging the same display again often moves windows again; it settles after a few runs.
- **Pulling together**: only up to four windows, per direction, and only when the widest window of the left column and the widest of the right one fit next to each other (the same for top and bottom). The inner edges then meet at one line and the group is centred. A direction is left alone when pulling would hide more of the title bars.
- **Stacking** (`stackingOrder`): by top edge, the higher window behind; at the same height the wider one behind. `WindowManager` asks for it with the frames the windows have after the move, not the ones it asked for.

`WindowStacker` applies the stacking order. Measured on macOS 27 with test windows of two apps:

- `AXRaise` on a window of the active app puts it in front of everything. On a window of another app it puts it behind the active app's frontmost window and in front of the windows of the other apps. With two helper apps it landed right behind that window, in front of the active app's second window; with a browser as the active app it landed behind two of the browser's windows.
- So the frontmost window has to belong to the active app: its app is activated with `NSRunningApplication.activate(options: [])`, which brings only the main window forward, and the focus moves there. Setting `AXFrontmost` on the app brings all its windows forward and is not used.
- A raise is not always in effect when the next one is made: several raises without a pause ended in another order in two of five runs. The order is therefore read back from the window list and the raises are made again with pauses, up to three times. When the windows are in order already nothing is raised and the focus stays. When they cannot be brought in order (an app that keeps several windows in front), they stay as the last try left them.
- Reading back (`WindowStacking`, Core, tested): a window is found in the list by its pid and frame. Only windows that overlap have to be in order. Not compared are windows that are not in the list (they are raised all the same) and two windows of one app on the same spot, which the list cannot tell apart.
- `NSWorkspace.frontmostApplication` is only kept up to date while the main run loop runs, so a script that blocks it reads an old value.

To try `WindowStacker` without touching other apps' windows, compile `AX.swift`, `WindowList.swift` and `WindowStacker.swift` with a `main.swift` against `.build/debug/MidstileCore.o` and give it windows of small helper apps. The helper windows take the keyboard while the test runs.

## Auto Tile

`AutoTile` observes, `AutoTiler` (Core, tested) decides, and `GridTiling.frames` gives the tiles, the same ones as for Tile Windows. `AutoTileSettings` (Core, tested) is stored as JSON under `autoTile` in the user defaults, by display UUID, because display IDs can change.

- **No polling**: an `AXObserver` per regular app reports created, focused, moved and resized windows (added on the app element) and destroyed and minimized ones (added on each window); the workspace reports apps and Spaces. A report marks its app, and a timer 0.15 s after the last one (1 s after the first at most) reads the marked apps only, each window in one `AXUIElementCopyMultipleAttributeValues`. With no display on there are no observers. Measured on macOS 27: 0.3 ms of CPU time in 6 s without changes.
- **Order**: each display has a list of its windows. A new window goes last. After a change of Space the list is made anew from the tiles the windows are in, which is the order they had. When a window is replaced by one of the same app at the same place, the new one takes its tile: the tabs of a tabbed window are windows of their own, and only the selected one is in `AXWindows`.
- **Not placed again**: what a window's frame was after it was placed is remembered. As long as the tile and that frame are the same, a window that did not take its tile's size is left. A window its app keeps moving away is given up on after 5 placements on one tile, however slowly it does so; a drag, another tile or a minute in which it stays in place starts the count again.
- **Larger than its tile**: such a window is moved back inside the display's area, over its neighbour, so it reaches neither into the notification strip nor onto the next display.
- **Which display**: the one holding most of the window, but a window that is where it was placed stays on its display, unless the displays were rearranged.
- **Dragging**: while the mouse button is down, a moved window is only noted, and nothing is tiled. A global monitor for the button going up exists just during a drag; it does not see one over Midstile's own windows, so a pending tiling also looks at the button every 0.5 s. `AutoTiler.drop` compares the window with the frame it was placed at, or had before if it was not tiled: the same size and another place is a drag, and the tile under the pointer changes places with it; another size is a resize and goes back. An app that reports a quick drag only after the button is up is recognised by the age of the last mouse events.
- **Other actions**: nothing is tiled while `WindowManager` is busy (`isBusy`, `onIdle`), or a full-screen window on its way to another display would be tiled in between.
- **An app that does not answer** keeps the windows it had, or all others would be tiled anew twice, but they are not moved by their old frames. It is asked again after 1, 2, 4 and 8 s, as is one that refuses to be observed, which is common right after a launch.
- **Apps left alone**: by bundle identifier, for all displays (`AutoTileSettings.appsLeftAlone`; what older versions stored has no such key). Their windows are kept out of `AutoTiler` altogether, but still read, so that they can be tiled as soon as the app is taken off the list; they then go last, like new ones.
- **Notification strip**: `NotificationStrip` (Core, tested) is a banner's usual width plus margins, not read from the system. Maximize and Tile use it too, from their buttons' menus on the panel (`NotificationAvoidingAction`); these variants are not `WindowAction`s, which all need a shortcut, a key and a menu bar item.

## Keyboard shortcuts

`ShortcutSettings` (Core, tested) holds what the user changed and is stored as JSON under `shortcuts` in the user defaults, by `WindowAction` raw value; actions left alone follow their `defaultHotKey`. It refuses keys another action has. Should a new default collide with a shortcut the user chose, the user's one wins and the default is off. While `ShortcutsWindow` waits for keys, all hot keys are unregistered, or the ones in use would never reach it.

Measured on macOS (a CI runner) with a second process: `RegisterEventHotKey` fails with -9878 for keys another app has only when both registrations use `kEventHotKeyExclusive`; in all other cases both succeed. Within one process a second registration always fails. So Midstile registers exclusively, and an app that does not still goes unnoticed. System shortcuts such as those of Mission Control were not measured.

## Restoring the previous position

`RestorePoint` (Core, tested) holds where each window was before the last action and where it ended up, and decides which windows go back. `WindowManager.remember` makes one at the end of every action that moves windows; a new such action has to call it too. It reads the frames 0.1 s after the move, since a window that is not where the action left it (2 pt) counts as moved by the user. An action that moved nothing keeps the earlier restore point. Restoring is itself remembered, which makes the second one go back.

The old frame is restored as it was, also when it is partly off the screen (undoing Rescue). Only when the displays differ from those at the time of the action is it made visible with `OffscreenRescue.rescuedFrame`. The window of a move out of and back into full screen is remembered with its frames outside full screen, so it can be put back once it has left full screen.

## Rescuing off-screen windows

`OffscreenRescue.isOffscreen` flags a window when any part of it, inset by 1 pt for rounding, is outside the union of the visible frames. With separate Spaces (`NSScreen.screensHaveSeparateSpaces`) it has to be inside one visible frame: macOS draws a window only on the display of its Space, so the part on another display is not drawn. `rescuedFrame` clamps the rounded frame into the whole-point interior of the visible frame holding most of it (`ScreenLayout.bestIndex`, nearest by centre for a window on none), so the result is never a fraction of a point outside.

**Displaced windows**: the window server can have a window somewhere else than its app says. Measured on macOS 27 with separate Spaces: AX had a window at x 2600, mostly on the display of its Space, the window list had it at x 1662 on the display next to it, and it was drawn nowhere, although the list called it on-screen and in front. Setting `AXPosition` to the value it already had returned success and did nothing; 1 pt further, both agreed within 0.1 s. So `OffscreenRescue.rescues` (Core, tested) also compares the reported frames with the window list, and `WindowManager` moves such a window 1 pt beside its target first, waits 0.1 s, and then sets the target.

- A window counts as displaced when no entry of its app is at its frame and a left-over entry of its app has its size. One without such an entry is not judged by the list. The list does not tell which of several windows of one size a left-over entry belongs to, or which of several windows reported at one spot is there, so all of them are moved.
- It is rescued only when the list has it outside the visible frames or, with separate Spaces, on another display than AX has it on. The public API does not tell a window's Space.
- Only a window found twice, 0.1 s apart, is moved, because a window that is just moving is in two places as well.

`WindowManager` reads the frames, the list and the displays back, up to three times, and counts a window only if it needs no rescue any more; one whose frame cannot be read does not count, nor does a displaced one that the list does not have at its frame. It compares all windows of the app, not only the moved ones, or the entry of a window that was not moved could be taken for the moved one's. It beeps when none was rescued.

The rescued windows are then brought to the front (`WindowStacker.bringToFront`), because a window put behind a maximized one is still not visible. They are raised without activating their apps; one that is not in the list is left alone, because activating its app could switch to another Space. When a window of the active app still covers one (`WindowStacking.entries(covering:in:)`, Core, tested), or a rescued window of the active app has come in front of one it was behind, `WindowStacker.stack` activates the frontmost rescued window's app (see "Gentle arrange"); only the covering windows take part in that, so the active app's other windows are not brought forward. A window that still covers a rescued one at the end, such as of an app that refuses the raise, is logged. Windows on higher layers (always on top) are not looked at.

## Split View mode

There is no public Split View API. `SplitViewPresser` reads the frontmost app's menu bar (only the "Window" menu when present; depth and item count are capped) and `SplitViewMenu.bestMatch` picks the leaf whose title path ends with a candidate path, in priority order (Full Screen Tile ▸ Left of Screen, Tile Window to Left of Screen, Move & Resize ▸ Left). It raises the window, makes it main, activates the app and presses the item with `AXPress`. On any failure it falls back to the normal half. English titles only.

## Updates

Check for Updates… sits in the status item's menu after About Midstile and Third-Party Licenses (Midstile has no app menu). It is the only check: `packaging/Info.plist` sets `SUEnableAutomaticChecks` to false, so Sparkle neither checks on a schedule nor asks on the second launch whether it may, and `SUAllowsAutomaticUpdates` to false, which hides the update alert's "automatically download and install" choice. The appcast itself is not signed (`SURequireSignedFeed` is off): it carries no release notes, only versions and the enclosure, whose signature is checked. `Updates` creates an `SPUStandardUpdaterController` at launch and the item calls its `checkForUpdates:`; the controller disables the item while a check or an update runs. Sparkle's standard windows do the rest: "You're up to date", or the new version with Install Update / Remind Me Later / Skip This Version, then the download, the signature check, the replacement of the app and the relaunch. The bare `swift run` executable has no bundle and therefore no feed or key, so it gets no updater and no item (Sparkle would otherwise show an error at every launch).

- **Feed**: `SUFeedURL` is `https://github.com/cyberneura/midstile/releases/latest/download/appcast.xml`, so it follows the release marked Latest. `appcast.xml` holds one item: `sparkle:version` (CFBundleVersion), `sparkle:shortVersionString`, `sparkle:minimumSystemVersion`, and the enclosure (that release's dmg by its tag URL, its length, `sparkle:edSignature`). Sparkle installs from the dmg itself. It compares CFBundleVersion, which is `VERSION` and only ever grows, since a release older than the Latest one is refused (`release-decide.sh`).
- **Keys**: `SUPublicEDKey` is the public half of an EdDSA (Ed25519) key pair made with Sparkle's `generate_keys --account midstile`. The private half is the `SPARKLE_ED_PRIVATE_KEY` repository secret (as `generate_keys -x` exports it) and is kept in 1Password. Installed copies check every update with the key they were built with, and `SUVerifyUpdateBeforeExtraction` makes them check it before the dmg is even opened. A lost or replaced key can only be recovered through Sparkle's key rotation: an update signed with a new key is accepted when its dmg is Developer ID signed by the same team, notarized and stapled, which every release dmg is; the key and the certificate cannot both change in one update. `make-app.sh` refuses a `SUPublicEDKey` that is not a 32-byte key.
- **Signing**: `make-app.sh` copies `Sparkle.framework` from the build products into `Contents/Frameworks` (the executable has `@executable_path/../Frameworks` as an rpath, from `Package.swift`), removes its XPC services (only sandboxed apps need them), and signs `Autoupdate`, `Updater.app`, the framework and then the app, each on its own with the same identity, hardened runtime and timestamp. No `--deep` signing; `codesign --verify --deep --strict` checks the result. Sparkle also checks the code signature of the downloaded app, besides the EdDSA signature of the dmg.
- **CI**: after the dmg is notarized and stapled (stapling changes its bytes), `make-appcast.sh` mounts it, reads the version, minimum macOS and `SUPublicEDKey` from the app inside, signs the dmg with `sign_update --ed-key-file -` (the key on stdin only), writes the appcast, reads it back and verifies the signature against that `SUPublicEDKey` with CryptoKit. `sign_update --verify` cannot do that check: it verifies against the private key it is given, so a key pair that does not match the app would pass.
- **Trying it locally**: make a throwaway key pair (for example with CryptoKit: `Curve25519.Signing.PrivateKey()`, its `rawRepresentation` base64-encoded is what `sign_update --ed-key-file` reads) and put its public key in `packaging/Info.plist`. Build the newer version (raise `VERSION`), `make-dmg.sh`, and `make-appcast.sh` with any https URL. Then build the older version with `SUFeedURL` at `http://127.0.0.1:<port>/appcast.xml`, change the enclosure URL in the appcast to the same server, and serve the appcast and the dmg (`python3 -m http.server`). An ad-hoc signed pair updates as well. To skip the UI, a small program can drive `SPUUpdater(hostBundle:applicationBundle:userDriver:delegate:)` on a copy of the old app with a user driver that answers Install and a delegate that declines the relaunch. Do not commit the throwaway key.

## Quit

⌘Q does not quit at once. `QuitConfirmation` installs an `NSEvent` local monitor for key-down at launch; AppKit runs it inside `sendEvent:` before key equivalents reach any menu, and it consumes ⌘Q. The first press asks "Quit Midstile?" (Quit / Cancel): as a sheet on the key window when that window has a title bar (About, Third-Party Licenses, the screen saver time limit), otherwise as an app-modal alert after activating the app. A second ⌘Q while it is open answers Quit; key repeats are ignored, so holding ⌘Q does not answer it, and two questions never stack. When the key window already has a sheet, or a modal window is up, ⌘Q is consumed without asking, because the question would queue unseen behind it. `QuitShortcut` (Core, tested) recognises ⌘Q by the character ⌘ produces, as the menu does ("Dvorak - QWERTY ⌘" differs from the unmodified character), or by the Q key position when that character is not ASCII; Shift-, Option- and Control-⌘Q pass through.

As a menu bar app without a Dock icon, Midstile only receives ⌘Q while one of its windows has the keyboard. While the status item's menu is open, menu tracking takes the keys and the monitor sees nothing, so **Quit Midstile** has no key equivalent: ⌘Q then does nothing instead of quitting unasked. Clicking the item quits at once (`NSApp.terminate`). ⌘Q while the ⌘+⌘ panel has the keyboard asks with the app-modal alert: the panel has no title bar for a sheet, and it closes as it loses the keyboard to the alert (Q is not one of the panel's letter keys, which its keyboard tap takes first).

## Accessibility hygiene

- Every element gets `AXUIElementSetMessagingTimeout` of 0.5 s so a hung app cannot freeze Midstile. The timeout is per element, so `AX.element` / `AX.elements` set it on every element they return, not only on the app element.
- Every AX call checks its error; failures become nil/false and are logged under the `com.cyberneura.midstile` subsystem (`log stream --predicate 'subsystem == "com.cyberneura.midstile"'`).
- Multi-window actions skip minimized windows, non-standard windows (panels, sheets, helper windows: `AXSubrole != AXStandardWindow`), full-screen windows, hidden apps and Midstile itself.
- `setFrame` sets size, then position, then size again, so a window moving to a smaller display is not refused for hanging off every display.

## Releases

`.github/workflows/release.yml` runs on every push to `main` (and on dispatch from `main`):

1. **plan** (Linux): `scripts/release-decide.sh` answers whether `v<VERSION>` still needs releasing: not published (a draft counts as unreleased) and newer than the latest release. Only 404 counts as "not found"; any other API failure fails the run rather than guessing.
2. **test**: the same checks as `test.yml`, as a gate in the same run.
3. **draft**: refuses a tag that already exists at another commit (`check-release-tag.sh`; GitHub ignores `target_commitish` for an existing tag), then finds or creates the one draft release for the tag, moving it to this run's commit.
4. **build**: imports the certificate into a temporary keychain, `make-app.sh` with `MIDSTILE_SIGNING_IDENTITY` (hardened runtime, timestamp), notarizes and staples the app, `make-dmg.sh` (signed), notarizes and staples the dmg, then `make-appcast.sh` signs the dmg for Sparkle and writes `appcast.xml` (see "Updates"). Before uploading it checks that the release is still this tag's draft (a re-run of an old run keeps its release id), deletes every asset on it, uploads the dmg and the appcast and outputs their asset ids and SHA-256s.
5. **publish**: decides again and checks the tag again (a re-run reuses the earlier jobs' answers), requires the draft to hold exactly those two assets with those digests, and publishes it as latest. The decision never lets an older version become Latest, which is what the appcast URL follows.

A failed run leaves the draft; re-run it, or dispatch the workflow on `main`. If `.github/workflows/` changes on `main` while a release of an older commit is pending, GitHub may refuse that release to `GITHUB_TOKEN`; bump the version again so the release is built from the new commit.

Secrets: `APPLE_CERTIFICATE` (base64 p12), `APPLE_CERTIFICATE_PASSWORD`, `APPLE_SIGNING_IDENTITY`, `APPLE_ID`, `APPLE_PASSWORD` (app-specific), `APPLE_TEAM_ID`, and `SPARKLE_ED_PRIVATE_KEY` (the update signing key, see "Updates"). The build fails up front when one is missing: an empty identity would quietly give an ad-hoc signed app. The app needs no entitlements under the hardened runtime: Accessibility is a TCC permission, not an entitlement.

## Conventions

- Public repository: README, this file, code comments and UI strings are in English.
- The only third-party dependency is Sparkle, pinned exactly in `Package.swift`. Adding a package, or moving Sparkle to another version, means adding it to `KNOWN` in `scripts/generate-third-party-notices.sh` with that version's license text in `vendor-licenses/<name>@<version>/`, regenerating the notices, and checking that the helpers `make-app.sh` signs are still where it expects them.
- Commit to a feature branch and open a pull request; CI must be green.
