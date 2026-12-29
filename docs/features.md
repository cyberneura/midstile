# What Midstile can do

Midstile is a menu bar app for macOS 14+ that moves windows: to the left or right half, to the full screen, or to
another display. This page shows what you can do with it.

![A new window is sent to the right half and then to the left half with Control + Option + arrow keys](images/demo.gif)

- [Open a panel with both Command keys](#open-a-panel-with-both-command-keys)
- [Move a window with one shortcut](#move-a-window-with-one-shortcut)
- [Use macOS Split View for halves](#use-macos-split-view-for-halves)
- [Send a window to another display](#send-a-window-to-another-display)
- [See which number each display has](#see-which-number-each-display-has)
- [Bring back windows that are off the screen](#bring-back-windows-that-are-off-the-screen)
- [Tile the windows, or spread them so you can see each one](#tile-the-windows-or-spread-them-so-you-can-see-each-one)
- [Put the windows back where they were](#put-the-windows-back-where-they-were)
- [Keep the screen awake for a set time](#keep-the-screen-awake-for-a-set-time)
- [Hide notifications for now](#hide-notifications-for-now)
- [Mirror every display while you share your screen](#mirror-every-display-while-you-share-your-screen)
- [Update from the menu](#update-from-the-menu)

Midstile moves other apps' windows, so it needs the Accessibility permission (System Settings ▸ Privacy & Security ▸
Accessibility). It does not need Screen Recording or Input Monitoring.

## Open a panel with both Command keys

![The Command panel: the Window, Split View, All Windows, Screen Saver and Displays groups, and a map of five displays under Move to Display](images/command-panel.png)

This is the main way to use Midstile. Press the left and right Command keys together (and nothing else), and a panel
opens around the mouse pointer. From there you can quickly:

- **Move the window to another display.** Move to Display is a map of your displays as they are arranged. Click a
  display, or press its number (1–9), to send the window there.
- **Split View.** Split Left (A) and Split Right (D) tile the window with macOS's own Split View (for apps whose menus
  are in English; other apps get a normal half).
- **Keep the Mac from locking itself while you are away.** Prevent stops the screen saver and display sleep until you
  turn it off, so the Mac does not lock itself for being idle. For a Time… opens a window where you choose how long,
  or until when.

The actions are buttons with a picture of what they do, in groups: Window, Split View, All Windows, Screen Saver,
Displays, Notifications and Undo. Click a button, press the key shown in its corner, or move with the arrow keys and press Return.

The action works on the window under the pointer, not only on the front window. The first line of the panel names
its app, so you can see which window will move. The panel opens only after the Accessibility permission is given.

## Move a window with one shortcut

![The menu bar menu with every action and its shortcut](images/menu.png)

Every action is in the menu bar menu, and the window actions have a global shortcut. These are the defaults:

| Action | Shortcut |
| --- | --- |
| Left Half / Right Half | ⌃⌥← / ⌃⌥→ |
| Maximize | ⌃⌥↩ |
| Toggle Full Screen | ⌃⌥F |
| Split View Left / Right | ⌃⌥⇧← / ⌃⌥⇧→ |
| Previous / Next Display | ⌃⌥⌘← / ⌃⌥⌘→ |
| Rescue Off-Screen Windows | ⌃⌥R |
| Tile Windows | ⌃⌥T |
| Gentle Arrange | ⌃⌥G |
| Restore Previous Position | ⌃⌥⌫ |

There are only halves, not quarters, by design. A half is the half of the area below the menu bar and beside the
Dock.

**Keyboard Shortcuts…** in the menu bar menu changes these shortcuts. Click one and type the new keys, or clear its
checkbox to switch it off. The window tells you when another action already has the keys, and when macOS
refuses them because another app holds them for itself alone. **Restore Defaults** puts everything back. The keys of the Command panel stay as they are.

## Use macOS Split View for halves

Split View Left and Right ask the app itself to tile the window, through its Window menu, so that macOS makes the
halves (Split View in full screen, or the tiling of macOS 15+). This works only for apps whose menus are in English
and have a standard Window menu. For other apps, Midstile makes a normal half instead.

## Send a window to another display

A window moves to another display with the same relative position and size. Choose the display in the menu, on the
map of your displays in the Command panel, or with the next and previous shortcuts. A full-screen window is taken
out of full screen, moved, and put back into full screen on the new display.

## See which number each display has

![A large number 1 shown in the middle of the display, over two windows side by side](images/display-numbers.png)

Displays are numbered from 1, left to right and then top to bottom. **Show Display Numbers** shows each number on
its display for five seconds, or until you click. In the Command panel, the keys 1–9 send the window to that
display.

## Bring back windows that are off the screen

**Rescue Off-Screen Windows** (⌃⌥R) finds every window that is even partly outside the visible area (past the edge of
the displays, under the menu bar, behind the Dock) and moves it by the smallest amount that makes all of it visible.
A window left on a monitor that was unplugged comes back to the nearest display. A window is made smaller only when
it is larger than the display.

## Tile the windows, or spread them so you can see each one

**Tile Windows** (⌃⌥T) puts the windows of the current display into a grid. Three windows are one on the left and two
on the right.

**Auto Tile** keeps a display in that grid as windows open and close. Turn it on for the display under the pointer with
the **Auto Tile** button of the Command panel (hold it down, or click its corner, to keep the notification area free as well), or for any display with **Auto Tile…** in the menu bar menu. Drag a
window by its title bar onto another tile to make the two change places. **Keep the notification area free** leaves a
strip along the right edge for macOS's notifications.

To keep the windows of an app out of it, such as a calculator or a music player, add the app under **Apps left alone** in
the **Auto Tile…** window, or point at its window and choose **Leave … Alone** in the menu of the **Auto Tile** button.
The other windows then share the space.

**Gentle Arrange** (⌃⌥G) moves the windows to the corners and edges of the display without changing their size, so
that as much of each window as possible can be seen. Two to four windows go to the corners nearest to them; with
more, the others are spread along the edges where their title bars stay visible. No window hides the title bar of
another one.

## Put the windows back where they were

**Restore Previous Position** (⌃⌥⌫, or Z in the Command panel) puts back everything the last action moved: one window
after Left Half, all of them after Tile Windows. Use it again to go back to the arrangement. Windows you moved
yourself after the action stay where they are, and so do windows in full screen and those Auto Tile keeps on a tile.

## Keep the screen awake for a set time

![The Prevent Screen Saver window, set to keep the screen awake for 30 minutes](images/prevent-screen-saver.png)

**Prevent Screen Saver** keeps the screen saver and display sleep away, either until you turn it off, or for some
minutes, hours or days, or until a date and time. The Mac does not lock itself for being idle in that time, also on
battery. Closing the lid still puts it to sleep.

![The menu bar icon with a lightning bolt, and the menu showing when the prevention ends and the time left](images/screen-saver-prevented.png)

While it is on, the menu bar icon has a lightning bolt, and the menu shows the end and the time left. **Allow Screen
Saver** turns it off. Quitting Midstile turns it off too.

## Hide notifications for now

**Hide** under Notifications in the Command panel (H), or **Hide Notifications** in the menu bar menu, takes the
notifications on the screen out of sight. They are not closed or marked as read. **Show** brings back those that stay
until you answer them; the ones that go away by themselves do so as usual meanwhile.

The hidden ones also come back when a new notification arrives, so that you do not miss it, when you open
Notification Center, and when Midstile quits.

## Mirror every display while you share your screen

**Mirror All Displays to Main** makes every other display a copy of the main one, so a screen sharing (VNC) viewer
sees one display instead of a very wide desktop. Choose it again to go back. No display is turned off, and macOS
undoes the mirroring when Midstile quits. The item is in the menu only when more than one display is connected.

## Update from the menu

**Check for Updates…** in the menu bar menu looks for a newer release. When there is one, Midstile names the new version
and offers to install it; it downloads the update, checks its signature, replaces itself and opens again. Nothing
checks in the background: only choosing the item does. Versions before 0.8.0 do not have the item, so update those
once by hand (download the dmg, or `brew upgrade --cask midstile`).
