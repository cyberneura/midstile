# AGENTS.md

Guidance for people and agents working on Midstile.

## Layout

- `Sources/MidstileCore/` — pure logic, no AppKit and no Accessibility. Geometry (coordinate conversion, placements, display ordering, moving between displays, clamping), off-screen detection, grid tiling, gentle arrange, the left/right Command chord state machine, the Split View menu title matching, the action list with default shortcuts, and the generated `Licenses.swift`. Everything here is covered by `Tests/MidstileCoreTests`.
- `Sources/MidstileApp/` — the menu bar app. `AX.swift` wraps the Accessibility C API, `WindowManager.swift` carries out actions, `SplitViewPresser.swift` walks the Window menu, `HotKeyCenter.swift` registers Carbon hot keys, `AppDelegate.swift` owns the status item, the menus and the ⌘+⌘ monitor.
- `packaging/Info.plist` — the Info.plist of the assembled `Midstile.app`. `Sources/MidstileApp/Info.plist` is a different, development-only file linked into the bare executable so `swift run` behaves as an agent.
- `scripts/make-app.sh` assembles `dist/Midstile.app`; `scripts/generate-third-party-notices.sh` writes the notices (run it after adding a dependency or changing LICENSE).
- `VERSION` is the app version (`make-app.sh` writes it into the bundle). There is no release workflow yet.

Keep new logic in Core whenever it can be expressed without AppKit, and test it there. The app layer should only read windows, ask Core, and write the answer back.

## The compiler is CI

Midstile is AppKit/Carbon/Accessibility code, so it only compiles on macOS. The agents that work on this repository run on Linux hosts without a Swift toolchain, so **the `test` job of `.github/workflows/test.yml` (macOS, `swift build` + `swift test`) is the compiler**: push, read the failure (`gh run view <id> --log-failed`), fix, push again. A green CI run means the code compiles and Core's tests pass; it says nothing about runtime behaviour, which needs a real Mac with the Accessibility permission granted.

The package uses swift-tools-version 5.10, so the Swift 5 language mode: concurrency diagnostics are warnings, not errors. Callbacks from C/AppKit that are known to arrive on the main thread hop into main-actor code with `MainActor.assumeIsolated`.

## Coordinate systems

Core works in **Accessibility coordinates**: origin at the top-left corner of the primary display (the one whose origin is (0, 0) in NSScreen, `NSScreen.screens[0]`), y growing downwards, spanning all displays. AXPosition/AXSize use this space, so Core's results go to AX unchanged.

NSScreen uses AppKit coordinates: origin at the bottom-left of the same primary display, y growing upwards. `CoordinateConverter.axRect(fromCocoa:primaryScreenHeight:)` flips about the primary display's height (`y_ax = H_primary - maxY_cocoa`). A display above the primary has a negative AX y; a display to the left has a negative x in both systems. Tests cover left/above/below layouts.

Halves and maximize use the display's `visibleFrame` (without menu bar and Dock), converted the same way. Odd widths give the left half the smaller part so the halves meet exactly.

## Left + right Command detection

A global `NSEvent` monitor for `.flagsChanged` (plus a local one for Midstile's own windows) feeds `event.modifierFlags.rawValue` to `ChordDetector`. The raw value carries the device-dependent bits that tell the keys apart: `NX_DEVICELCMDKEYMASK` (0x08) and `NX_DEVICERCMDKEYMASK` (0x10). The detector:

- triggers once when both bits are set and no Shift / Control / Option / Fn is held (Caps Lock is ignored);
- does not trigger again while both are held; releasing either re-arms it;
- if another modifier is held together with a Command key, cancels until both Command keys are up.

The menu is popped up on the next run-loop turn (not inside the monitor), Midstile activates itself so the menu takes the keyboard, and the target app (captured before activation) is re-activated before the action runs. The global monitor needs the Accessibility permission; the app installs it once `AXIsProcessTrusted` turns true (polled every 2 s).

## Moving a full-screen window to another display

1. Set `AXFullScreen` to false and poll (0.1 s, 3 s timeout) until it reads false.
2. Wait 0.7 s more: the attribute flips when the exit animation starts, and the frame is only the restored one after it ends.
3. Find the window's display (largest intersection), the next/previous display (`ScreenLayout.ordered`: left to right, then top to bottom, wrapping), and move the frame with `ScreenLayout.moveRect` (proportional to the visible frames, then clamped).
4. Wait 0.3 s, set `AXFullScreen` to true, and poll until it reads true (logged if not).

`AXFullScreen` is not in the AX headers but every AppKit window exposes it. Actions are serialised in `WindowManager`, so a second shortcut during this sequence waits.

## Split View mode

There is no public Split View API. `SplitViewPresser` reads the frontmost app's menu bar (only the "Window" menu when present; depth and item count are capped) and `SplitViewMenu.bestMatch` picks the leaf whose title path ends with a candidate path, in priority order (Full Screen Tile ▸ Left of Screen, Tile Window to Left of Screen, Move & Resize ▸ Left). It raises the window, makes it main, activates the app and presses the item with `AXPress`. On any failure it falls back to the normal half. English titles only.

## Accessibility hygiene

- Every app element gets `AXUIElementSetMessagingTimeout` of 0.5 s so a hung app cannot freeze Midstile.
- Every AX call checks its error; failures become nil/false and are logged under the `com.cyberneura.midstile` subsystem (`log stream --predicate 'subsystem == "com.cyberneura.midstile"'`).
- Multi-window actions skip minimized windows, non-standard windows (panels, sheets, helper windows: `AXSubrole != AXStandardWindow`), full-screen windows, hidden apps and Midstile itself.
- `setFrame` sets size, then position, then size again, so a window moving to a smaller display is not refused for hanging off every display.

## Conventions

- Public repository: README, this file, code comments and UI strings are in English.
- No third-party dependencies. If one is ever added, extend `scripts/generate-third-party-notices.sh` first.
- Commit to a feature branch and open a pull request; CI must be green.
