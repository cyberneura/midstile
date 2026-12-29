# Midstile

Midstile is a window organizer for macOS 14+, living in the menu bar. It is named after the vertical bar between two window panes: left and right halves, and macOS Split View, are what it is mainly about.

> **Status: early.** It is compiled and unit tested, but its behaviour against real windows has seen little testing. Expect rough edges.

Website: https://www.cyberneura.com/app/midstile

![A new window is sent to the right half and then to the left half with Control + Option + arrow keys](docs/images/demo.gif)

## What it can do

![The Command panel opened with both Command keys: window halves, Split View, screen saver, and a map of the displays to send the window to](docs/images/command-panel.png)

**[See every feature with screenshots →](docs/features.md)**

- **A panel on both Command keys.** Press the left and right Command keys together; a panel opens at the pointer and
  acts on the window under it. From there, send the window to another display, use Split View, or keep the Mac from
  locking itself while you are away.
- **One shortcut per move.** Left half, right half, maximize and full screen with Control + Option, also from the
  menu bar menu.
- **Split View halves.** Ask macOS itself to tile the window (apps with English menus; others get a normal half).
- **Other displays.** Send a window to another display, keeping its relative size and place, also from full screen.
  Show Display Numbers puts each number on its screen.
- **Rescue, Tile, Gentle Arrange.** Bring back windows that are off the screen, tile the windows into a grid, or
  spread them to the corners and edges without resizing.
- **Restore Previous Position.** Put back everything the last action moved, one window or all of them.
- **Auto Tile.** Keep the windows of the displays you choose tiled: a new window gets its place, and the others fill
  the space of a closed one. Drag a window onto another tile to change places.
- **Keep the screen awake.** Stop the screen saver and display sleep for some minutes, hours, or until a time.
- **Hide notifications for now.** Take macOS's notifications off the screen without dismissing them, and bring them
  back later.
- **Mirror for screen sharing.** Make every display a copy of the main one while you share your screen.

## Install

```sh
brew install --cask cyberneura/tap/midstile
```

Or download `Midstile-<version>.dmg` from [Releases](https://github.com/cyberneura/midstile/releases) and drag Midstile to Applications. Releases are signed with a Developer ID and notarized. Then grant the Accessibility permission (see [Permissions](#permissions)).

## Features

- **Halves, maximize and full screen** from global shortcuts. Only left half, right half, maximize and full screen — no quarters, by design.
- **Two ways to make halves:**
  - *Normal*: Midstile moves and resizes the window to that half of the display's visible area (below the menu bar, beside the Dock).
  - *Split View*: Midstile presses the frontmost app's own tiling menu item, so macOS itself tiles the window (Split View on full screen, or the native tiling of macOS 15+). This is **best effort**: it looks for these English menu titles, best first —
    1. Window ▸ Full Screen Tile ▸ Left of Screen / Right of Screen (macOS 15+)
    2. Window ▸ Tile Window to Left of Screen / Right of Screen (macOS 13–14)
    3. Window ▸ Move & Resize ▸ Left / Right (macOS 15+, tiling without full screen)

    If none is found (non-AppKit apps, apps without a standard Window menu, or a non-English system language), it falls back to the normal half and writes a line to the log.
- **Move a window to another display**, keeping its relative position and size. Choose a display on the panel's map or from the menu bar menu, or use the next/previous shortcuts. This also works for **full-screen windows**: Midstile takes the window out of full screen, waits for macOS to report it has left, moves it, and puts it back into full screen on the new display. Displays are numbered from 1, left to right and then top to bottom. Next/previous wraps around.
- **Show Display Numbers** displays each number on its corresponding screen for five seconds or until you click anywhere.
- **Mirror All Displays to Main** makes every other display a copy of the main one, so a screen sharing (VNC) client sees one display instead of a very wide desktop. Choose it again to go back to the previous arrangement. No display is disabled, and the mirroring is temporary: macOS undoes it when Midstile quits.
- **Prevent Screen Saver** keeps the screen saver and display sleep away, either until you turn it off or for a limited time: a number of minutes, hours or days, or until a date and time. While it is on, the menu bar icon has a lightning bolt, and the menu shows the end and the time left; choose **Allow Screen Saver** there to turn it off. The Mac does not lock itself for being idle during that time, also on battery power. Closing the lid still puts it to sleep, and quitting Midstile turns the prevention off.
- **Hide Notifications** takes the notifications on the screen out of sight without dismissing them: they are not closed or marked as read. **Show Notifications**, the same button, brings back those that stay until you answer them; the ones that go away by themselves do so as usual meanwhile. The hidden ones also come back when a new notification arrives, so that you do not miss it, when you open Notification Center, and when Midstile quits.
- **Check for Updates…** in the menu bar menu looks for a newer release and, if there is one, offers to download and install it, then relaunches Midstile. It only checks when you choose it; nothing checks in the background. Updates are verified with an EdDSA signature before they are installed. The first version with this item is 0.8.0: from an earlier version, update once by hand (the dmg, or `brew upgrade --cask midstile`).
- **⌘Q asks before quitting**, while one of Midstile's windows (About, Third-Party Licenses, the screen saver time limit) has the keyboard: press ⌘Q again or choose Quit. **Quit Midstile** in the menu bar menu quits at once.
- **Start at Login** in the menu bar menu opens Midstile when you log in. macOS remembers the app by its location, so turn it on from the copy in Applications. If you turn Midstile off under System Settings ▸ General ▸ Login Items, the menu item takes you back there.
- **Left + right Command panel**: press both Command keys together (and nothing else) to open a panel around the mouse pointer. The actions are buttons with a picture of what they do, grouped by kind: Window, Split View, All Windows, Screen Saver, Displays, Notifications and Undo. **Move to Display** is a map of your displays as they are arranged, with the window drawn where it is now; click a display to send the window there. Click a button, press its key (shown in its corner), or move with the arrow keys and press Return. Escape or a click elsewhere closes the panel. The action applies to the window under the pointer (or, when the pointer is on the desktop, the Dock or the menu bar, to the frontmost window); the panel's first line names its app. Tile and Gentle Arrange use that window's display. The focus stays where it was, except for Split View, which has to bring the target app to the front, Gentle Arrange, which makes the lowest window the active one when the windows have to be stacked anew, and Rescue, which makes a rescued window the active one when the active app would still cover it.
- **Rescue off-screen windows**: every window that reaches even partly past the visible area (off the edge of the displays, under the menu bar, behind the Dock) is moved by the least amount that makes it entirely visible, onto the display holding most of it (the nearest display for a window on none, such as one left behind by an unplugged monitor). It is shrunk only if it is larger than that display. A window spanning two displays is left alone as long as every part of it is visible. With "Displays have separate Spaces" turned on (the macOS default), macOS draws a window on one display only, so a spanning window is moved onto one of them. A window that macOS draws nowhere, although its app reports a place on a display, is brought back too. The rescued windows come to the front; the focus moves to the frontmost of them only when the active app would still cover one.
- **Tile windows**: one shot — the visible standard windows on the current display are tiled into a grid. Three windows are one on the left and two on the right.
- **Maximize and Tile beside the notifications**: on the left + right Command panel, hold down **Maximize** or **Tile**, or click the mark in its corner, and choose **Keeping Notification Area Free**. A 370 pt strip along the display's right edge (at most half of a narrow display), where macOS shows notifications, then stays free. A window that cannot be made small enough can still reach into it. It works once, for that click; the keys and shortcuts use the whole area.
- **Auto Tile**: keeps a display tiled in the same grid, switched on and off per display. The **Auto Tile** button on the left + right Command panel switches the display under the pointer; hold it down, or click the mark in its corner, for a menu with **On**, **On, Keeping Notification Area Free**, **Off** and **Leave … Alone**. A short message in the middle of the display confirms the change. **Auto Tile…** in the menu bar menu lists all displays, with **All On** and **All Off**. The settings are kept when Midstile quits.
  - A new window goes last; when a window closes, is minimized or goes into full screen, the others fill its space.
  - Drag a window by its title bar onto another tile and the two change places. Drop it on another display with Auto Tile and it is put in at that tile.
  - **Keep the notification area free** (per display) leaves a 370 pt strip along the right edge without tiles, where macOS shows notifications.
  - A window that is moved or resized in another way goes back to its tile. That includes Left Half, Maximize, Tile and Gentle Arrange: on a display with Auto Tile they do not last. Full screen does.
  - **Apps left alone**: the windows of the apps on this list, in the **Auto Tile…** window, are neither moved nor counted, on any display; the others share the space. Add a running app there, or choose **Leave … Alone** in the menu of the panel's **Auto Tile** button for the app named in the panel's first line. Choose it again, or **Remove** in the window, to tile the app's windows again. Tile Windows and Gentle Arrange still include them.
  - Windows that cannot be resized are left alone. A window that cannot be made as small as its tile keeps its smallest size and covers part of its neighbours.
  - Midstile does not look at the windows on a timer: it waits for their apps to report a change, so it uses next to no CPU while nothing changes.
- **Gentle arrange**: moves the windows on the current display to its corners and edges so that as much of every one as possible can be seen. Windows are moved, never resized. Two to four windows go to the corners nearest to them (two windows to opposite corners); when that leaves the middle of the display empty, they are pulled together and centred. From five windows on, the others are spread along the edges, wherever the title bars stay visible best. The lower a window is, the further in front it is, so that no window hides the title bar of one below it. When that changes the stacking, the lowest window becomes the active one.
- **Restore Previous Position**: puts the windows the last action moved back to the position and size they had before it, all of them together after Tile, Gentle Arrange or Rescue. Use it again to go back to the arrangement. Only the last action that moved something is remembered, and not after Midstile quits. Midstile beeps when there is nothing to put back.
  - Left alone are windows that were closed, that are in full screen, minimized or hidden, that you moved or resized yourself after the action, and those Auto Tile keeps on a tile.
  - When the displays have changed since, a window that would be out of sight is moved to where it is entirely visible.
  - The stacking order is not restored, and full screen and Split View are not undone.

"The current display" is the display of the focused window, or the one under the mouse pointer when there is no focused window.

## Keyboard shortcuts

The global window shortcuts are built on ⌃⌥ (Control + Option). To use a key in the left + right Command panel, press both Command keys together, then press the listed key. You can keep holding Command or release it. Previous and Next Display have no button on the panel, since the display map does their job, but their keys work.

| Action | Global shortcut | Key in the Command panel |
| --- | --- | --- |
| Left Half | ⌃⌥← | L |
| Right Half | ⌃⌥→ | R |
| Maximize | ⌃⌥↩ | M |
| Toggle Full Screen | ⌃⌥F | F |
| Split View Left | ⌃⌥⇧← | A |
| Split View Right | ⌃⌥⇧→ | D |
| Move to Previous Display | ⌃⌥⌘← | P |
| Move to Next Display | ⌃⌥⌘→ | N |
| Rescue Off-Screen Windows | ⌃⌥R | E |
| Tile Windows | ⌃⌥T | T |
| Gentle Arrange | ⌃⌥G | G |
| Restore Previous Position | ⌃⌥⌫ | Z |
| Show Display Numbers | | I |
| Mirror All Displays to Main | | O |
| Hide / Show Notifications | | H |
| Move to a numbered display | | 1–9 |

These are the defaults. **Keyboard Shortcuts…** in the menu bar menu lists the actions with their global shortcuts:

- Click a shortcut and type the new keys. They need Control, Option or Command. Keys another action already has are refused, naming that action.
- Clear the checkbox to switch a shortcut off; the keys then reach the frontmost app. **Restore Defaults** puts everything back.
- A shortcut that could not be registered says so in its row, and the menu bar menu does not show it. The action itself is still available from the menus. macOS reports keys as taken only when the other app holds them exclusively; when both apps react to the same keys, change or switch off one of them.

Changes take effect at once and are kept when Midstile quits. The two Command keys that open the panel and the panel's own keys cannot be changed.

## Permissions

Midstile moves other apps' windows through the Accessibility API, so it needs **System Settings ▸ Privacy & Security ▸ Accessibility**. It asks on first launch, and the menu bar menu has **Open Accessibility Settings…** until access is granted. The left + right Command panel starts working once access is granted (Midstile notices within a couple of seconds; no relaunch needed).

Midstile does not need Screen Recording or Input Monitoring.

## Build

```sh
swift build                  # debug build
swift test                   # MidstileCore unit tests
swift run midstile-app       # runs as a menu bar agent (LSUIElement)
scripts/make-app.sh          # dist/Midstile.app, universal, ad-hoc signed; About shows its build time
scripts/make-dmg.sh          # dist/Midstile-<version>.dmg from that app
```

A bare `swift run` binary gets its Accessibility permission as whatever launched it (Terminal, for example); `Midstile.app` from `make-app.sh` gets its own entry. An ad-hoc signed build changes its signature on every build, so after rebuilding you may have to remove and re-add Midstile in the Accessibility list.

`scripts/local-deploy.sh` (also the j-menu entry **Build and install to /Applications**) signs with the Cyberneura Developer ID, notarizes through the `cyberneura-notary` Keychain profile, and validates the stapled app with Gatekeeper before installing it. Set `MIDSTILE_SIGNING_IDENTITY` and `NOTARY_PROFILE` to select a different signing identity and Keychain profile.

Besides Apple frameworks (Foundation, AppKit, CoreGraphics, ApplicationServices, Carbon, IOKit), Midstile uses one package: [Sparkle](https://sparkle-project.org) for Check for Updates, embedded as `Contents/Frameworks/Sparkle.framework`. `scripts/generate-third-party-notices.sh` regenerates `THIRD-PARTY-NOTICES.txt` and the copy compiled into the app; CI checks they are current.

## Releases

A release is the `VERSION` file on `main`: when it holds a version that has not been released yet, `.github/workflows/release.yml` builds the app, signs it with the Developer ID and the hardened runtime, notarizes the app and the dmg, signs the dmg for Sparkle, and publishes `Midstile-<version>.dmg` and `appcast.xml` as the GitHub Release `v<version>`. The `cyberneura/homebrew-tap` cask picks up the new release by itself within the hour. Bump `VERSION` in a pull request and merge it, or run `scripts/release.sh [patch|minor|major]` on a clean `main`, which bumps, pushes and watches the run. A failed run leaves a draft release; re-run its failed jobs (`gh run rerun <run-id> --failed`), or, when `main` has not moved on, start a new run with `gh workflow run release.yml --ref main`.

## Not done yet / future

- Localized menu titles for the Split View mode.

## License

MIT. See [LICENSE](LICENSE).
