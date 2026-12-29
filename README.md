<p align="center"><img src="Resources/icon.png" width="96" alt="Liana's app icon"></p>
<h1 align="center">Liana</h1>
<p align="center">Tabs for your VS Code windows on macOS, in place of the menu bar.</p>

![Four editor windows as tabs at the top of the screen, with Liana's menu open](Resources/screenshot.png)

Every editor window becomes a tab, and each window fills the rest of the screen. They all stay on one desktop, so
switching is instant. On a MacBook with a notch, the tabs go around it.

Made for VS Code and its forks. Tested with VSCodium and Antigravity on macOS 27; VS Code itself, other forks and older
macOS versions should work too, but haven't been tried yet.

## Why

I work in git worktrees, and one change often spans several repositories. VS Code can open them all in one window with a
multi-root workspace, but having everything in one place is too much for me to keep track of. I prefer one window per
repository, with all of them one click away while editing and reviewing.

## Why it works this way

macOS doesn't quite offer this itself:

- **Full screen** gives every window its own Space, with an animation each time you switch.
- **Built-in window tabs** (`window.nativeTabs` in VS Code) only group windows of the same app, bring back the standard
  title bar, and add a row below the menu bar.
- **The menu bar** can't be replaced by an app, and it takes up the space beside the notch.

So Liana is a workaround. It draws its own bar over the menu bar, and uses the Accessibility permission to line up your
editor windows below it. They stay ordinary windows, and go back to their old place when you hide the bar or quit. The
menu bar is still there too: click the eye button to show it.

## Install

Needs macOS 15 or later and Swift 6 (Xcode 16 or later). Clone this repository, then run:

    make install

Then allow Liana in System Settings → Privacy & Security → Accessibility. Liana uses this to read the titles and
positions of your editor windows, and to move, focus and close them. It also reads your editors' settings and list of
open folders. It never goes online.

To update, pull and run `make install` again. If you don't have an Apple signing certificate, macOS drops the permission
with every update. In that case, quit Liana first, run this, then allow Liana again:

    tccutil reset Accessibility com.exomoss.liana && make install

## Editor setup

Optional, but Liana works best with these.

To hide the editor's own title bar, add this to `settings.json`:

    "window.nativeFullScreen": false,
    "window.newWindowDimensions": "fullscreen",
    "window.restoreFullscreen": true

With no files open, ⌘W closes the whole window, and its tab with it. To stop that, add this to `keybindings.json`:

    { "key": "cmd+w", "command": "-workbench.action.closeWindow" }

⇧⌘W still closes the window.

## Shortcuts

| Shortcut | Action |
| --- | --- |
| ⌥⌘1 … ⌥⌘9 | Go to tab |
| ⌃⌘F | Hide or show the tab bar |

They only work while an editor window is in front.

## How it's made

I designed Liana around how I work: what it does, how it behaves and what it leaves out. The code, tests and icon were
made with AI tooling, under my direction. I use it every day.

## License

[0BSD](LICENSE): do whatever you want with it, no credit needed.
