# TermSpace

A native macOS terminal for local workspaces. Split a shell into panes, drag the dividers, and close the window without stopping your work. When you reopen TermSpace, it reconnects to your last session.

![TermSpace 2.5.0 with the Graphite sidebar and three terminal panes](docs/TermSpace.png)

**Pane names** · Right-click any pane and choose **Rename Pane…**, or press **⇧⌘R** to rename the active pane. Click its name beside **×** to edit it again. Save an empty name to remove the label. Hold **Shift** to temporarily hide pane labels and close buttons while reading or selecting text. Pane names are saved with the layout and stay separate from workspace names.

## Install on Apple Silicon

[Download TermSpace 2.5.0 for macOS](https://github.com/CalvinKirs/TermSpace/releases/download/v2.5.0/TermSpace-2.5.0-macOS-arm64.zip) · [Release notes and checksum](https://github.com/CalvinKirs/TermSpace/releases/tag/v2.5.0)

Requires macOS 14 or later and tmux. Run `brew install tmux`, unzip the download, and move TermSpace.app to Applications. The binary is ad hoc signed and has not been notarized by Apple. If macOS blocks it, you can build from source below.

## Build and run

You need macOS 14 or later, the Swift 6.2 toolchain, Git, and Homebrew. TermSpace was tested with tmux 3.7c.

```sh
brew install tmux
git clone https://github.com/CalvinKirs/TermSpace.git
cd TermSpace
./build.sh
open .build/TermSpace.app
```

The first build downloads and verifies a pinned [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) v1.99.6 source archive. Subsequent builds reuse the static library. You can move `.build/TermSpace.app` to your Applications folder.

TermSpace uses AppKit for the window, SwiftTerm for rendering and input, and a dedicated tmux server for local sessions. It works without Accessibility access or permission to control Terminal.app.

## Try a three-pane layout

1. Click **+** in the sidebar and choose a project folder. The first launch opens your home directory.
2. Press **⌘D** to open a pane on the right. With that pane selected, press **⇧⌘D** to split it again. New panes inherit the active pane’s working directory.
3. Drag either divider to resize the panes. Watch the layout preview beside the workspace name update.
4. Double-click a pane to zoom in. Double-click again to restore the split. Press **⌘S** to save the layout.

Click a workspace to switch to it. Use **…** to rename, group, or favorite it. Each workspace has its own ID, so names can repeat.

## Closing and restoring sessions

| What you do | What happens |
| --- | --- |
| Click **×** in a pane and confirm | Ends that pane’s shell and running tasks. Other panes keep running. |
| Close the last pane | The workspace stays in the sidebar. Click it to start a fresh shell. |
| Close the window with **⌘W** or quit with **⌘Q** | Local sessions keep running in tmux and continue to use memory. Reopen TermSpace to reconnect. |
| Restart your Mac | TermSpace restores the saved layout and working directories with fresh shells. Running processes and unsaved edits cannot be recovered. |

You can also type `exit` to end a shell. If a saved layout is too large for the current window, open a single pane temporarily. TermSpace keeps the original layout until you confirm a replacement.

## Sidebar and terminal themes

**Graphite** is the default sidebar. Three [pixel cats](docs/PixelCats.gif) chase a spark below the workspace list. Click one to make it roll, or choose **Hide Pixel Cats** from the gear menu. The cats yield to a long list and stay still when macOS Reduce Motion is on.

**Phosphor** adds [animated code rain](docs/CodeRain.gif) behind a wireframe landscape. To switch, open the gear menu at the bottom of the sidebar and choose **Use Phosphor Sidebar**. Choose **Use Graphite Sidebar** to switch back. The sidebar choice persists across launches and leaves the terminal profile unchanged. Both animations pause when the window is fully obscured, the sidebar is collapsed, or the workspace list needs the space.

![The same three-pane workspace with the Phosphor sidebar](docs/Phosphor.png)

Right-click or Control-click inside the terminal to select a profile. The **Themes** menu and the palette button open the same list. Hold **Option** while right-clicking for the tmux menu.

- **Follow Terminal Default** checks the default Terminal.app profile at launch and when TermSpace becomes active.
- Pick a named profile to use it across all workspaces, or choose **TermSpace Dark** for the built-in colors.
- Choose **Reload Terminal Themes** after adding or editing a profile in Terminal.app.

TermSpace reads fonts, foreground, background, cursor and selection colors, and the 16 ANSI colors. Terminal.app settings stay unchanged. Basic follows the system appearance when its colors are unspecified. Missing fonts fall back to the system monospaced font at the same size. Backgrounds are opaque. Background images, blur, startup commands, and key mappings are ignored.

## Shortcuts

| Action | Shortcut |
| --- | --- |
| Create a workspace | ⌘N |
| Search workspaces | ⌘F or ⇧⌘P |
| Toggle the sidebar | ⌘B |
| Split right or down | ⌘D or ⇧⌘D |
| Rename the active pane | ⇧⌘R |
| Focus a neighboring pane | ⌘ and an arrow key |
| Zoom or restore the active pane | ⇧⌘Return |
| Save the layout | ⌘S |
| Increase, decrease, or reset font size | ⌘+, ⌘−, or ⌘0 |
| Select, copy, and paste | Shift-drag to select, ⌘C to copy, ⌘V to paste |

## Local data and tmux

- TermSpace stores workspace metadata, preferences, working directories, and layouts in `~/Library/Application Support/TermSpace/spaces.json`. This file excludes terminal output. Each tmux pane keeps up to 2,000 lines of scrollback.
- Run `tmux -L termspace ls` to list sessions on the dedicated server. TermSpace renders one client at a time and leaves global tmux and shell settings unchanged.
- Local sessions survive window closure. Recovery from an SSH disconnect depends on the remote host.
- If you upgraded from the earlier Terminal.app companion, both clients may show the same session. To detach the old client while leaving its tasks running, press **Ctrl+B**, release, then press **D** in the old window.

## Tests and memory use

Run `./test.sh` in a macOS desktop session. The suite opens a temporary AppKit window and uses isolated tmux servers. Leave the test window untouched while it checks keyboard and mouse input, nested splits, sidebar switching, targeted pane closure, and session recovery.

The following measurements are from the TermSpace 2.5.0 release on Apple Silicon. Each sample used a five-second settling period. The totals include the app, tmux server, and client. The four shells used another 13–16 MiB. These are snapshots of physical memory on one Mac. Peak usage and workloads will vary.

| Scenario | App (MiB) | tmux (MiB) | Total (MiB) |
| --- | ---: | ---: | ---: |
| Four idle panes, Graphite | 60.20 | 5.60 | 65.80 |
| Four idle panes, Phosphor | 72.80 | 5.54 | 78.34 |
| Graphite after 30 round trips between two sessions | 57.90 | 5.53 | 63.43 |
| Graphite after 6,500 lines per pane and 60 pane switches | 58.80 | 6.84 | 65.64 |

To repeat the short run after building, use `SETTLE=5 python3 Tests/Benchmark.py 4`. Add `PHOSPHOR=1` to measure the green sidebar. Omit `SETTLE=5` for the default 60-second settling period. The script reads each process’s physical footprint with `vmmap`.

## License

TermSpace uses the [Apache License 2.0](LICENSE). SwiftTerm uses the MIT license. The build copies both licenses into the app’s `Contents/Resources` directory.
