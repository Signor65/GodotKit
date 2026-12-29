# Interface on Windows

With `ui.md`. The player sits 50 to 70 cm from a monitor with a mouse and keyboard, or holds a controller further away. There is room, precision and hover, and a phone's layout on a monitor wastes all three: huge buttons, one thing per screen, everything at the bottom edge.
Judge only for the devices in this target's `input` (`.gamekit.json`). Without `keyboard-mouse` skip hover, shortcuts, wheel and pointer: focus has to carry all of it. Without `gamepad` skip the controller's prompts, buttons and the sofa.

## What to look at in a picture
- **Room**: is what belongs together visible at once, or behind pages and taps that a monitor doesn't need? Lists, comparison and details side by side.
- **Hover and selection**: does each control show normal, hover, focus, pressed and disabled, all different? Focus has to be clear from across the room, not only a thin line or a slightly other colour.
- **Without a mouse**: is there one obvious focused control, and an obvious way to each other one?
- **Prompts**: the right ones for the device in use, near what they do. Shortcuts beside the commands of a game that is played by keyboard.
- **Middle of the view**: free for play. State at the edges, but not in the far corners of an ultrawide screen.
- **Text**: read at arm's length on a 1080p monitor, and at the smallest window the game allows.

## Numbers to start from
At a base of 1920x1080.
- Text: body 20 to 24 units, never under 16; headings 1.5 to 2 times that. For a sofa or a handheld PC 28 or more, or a setting for the interface's size.
- Buttons: 40 to 56 units high, small icon buttons at least 32, with 4 to 8 between them. Mouse targets may be small, never thin.
- Hover answers at once; a tooltip after 0.3 to 0.5 s, beside the pointer, inside the window, and also reachable by focus.
- Lines of reading text: 45 to 80 characters. Don't let them grow with the window.
- Contrast and spacing: as in `ui.md`.

## Conventions players expect
Escape goes back or pauses. The wheel scrolls or zooms. Right click is the second action. Tab or the shoulder buttons change pages. Enter or the lower face button confirms. Double click never is the only way. Dragging has another way too, for the controller.
Quit is in the main menu. A choice that loses something asks first, with the focus on the safe answer.

## Check
Pictures at 1280x720, 1920x1080, 2560x1080 (21:9) and 1280x800 (16:10). With focus on a control, and the longest text. In the build itself: `windows-test.ps1 -Steps start,shot -Size 2560x1080`.
Pictures don't show whether focus moves well: drive `ui_down`, `ui_right` and so on through every menu in a window, and read `get_viewport().gui_get_focus_owner()` after each.
Code for all of this: `<kit>/skills/game-build/references/desktop.md`.
