# Side tag, right-click menu and updates

**Why:** the timer should keep the time visible without covering what is underneath it, and replacing the app by hand is a chore.

## Behaviour
- No ••• button. Right-click (or Control-click) the timer or tag for the menu.
- Drag the timer to the left/right edge of the primary display, or choose **Tuck to side**, to turn it into a small tag showing the running time, including seconds so it never looks frozen.
- Hovering over the tag slides the full timer out; it tucks back shortly after the pointer leaves.
- Clicking the tag or the time, dragging the timer away from the edge, or **Keep timer open** brings it back. Click and menu restore its previous position.
- Reminders pulse the tag but never expand it. Tucked state survives a restart.
- **Check for Updates…** contacts GitHub only when chosen. It verifies the download, replaces the app and relaunches. A running session resumes.

## Approaches
- **Tag at the edge (chosen):** frees the space and keeps the time visible.
- Fade / click-through: still covers content and makes play awkward.
- Hide completely: loses the time.
- Updates through Sparkle: adds a dependency and signing keys. A small updater using the existing GitHub releases is enough for a manual check.

## Limits
- The app is ad-hoc signed. An update is trusted because it comes from this repository's GitHub releases over HTTPS and matches GitHub's SHA-256 digest; there is no separate developer signature.
- No automatic or background update checks.
