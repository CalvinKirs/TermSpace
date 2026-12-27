# TermSpace 2.2

TermSpace is a native macOS terminal that keeps local sessions running when you close the window. Switch workspaces in the sidebar, split any pane, and drag dividers to adjust the layout. The sidebar collapses, and the window supports full screen. SwiftTerm handles rendering and input. A dedicated tmux server manages processes and layouts. TermSpace runs without Accessibility access or permission to control Terminal.app.

![TermSpace showing three nested terminal panes](docs/TermSpace.png)

## Getting started

TermSpace opens your home directory on first launch. Click **+** to choose another folder. Click a workspace to switch to it. Use the **…** menu to rename, group, or favorite it. Workspaces have unique IDs, so names can repeat.

| Action | Control |
| --- | --- |
| Split the active pane to the right | **Right** or ⌘D |
| Split the active pane below | **Down** or ⇧⌘D |
| Resize panes | Drag a divider. It snaps to character cells. |
| Select a pane | Click it or press ⌘ and an arrow key |
| Zoom or restore a pane | Double-click it, click the zoom button, or press ⇧⌘Return |
| Create or find a workspace | ⌘N or ⇧⌘P |
| Toggle the sidebar | ⌘B |
| Increase, decrease, or reset font size | ⌘+, ⌘−, or ⌘0 |
| Copy and paste | Shift-drag to select text, then use ⌘C or ⌘V |
| Close one pane | Click **×** at the top right of that pane and confirm. This ends its shell and running tasks. |
| Save the layout | ⌘S or the Save button in the toolbar |

The sidebar shows a miniature of each workspace’s pane layout. The active map updates after splits and divider drags. Use the gear menu to switch between **Graphite** (default) and **Phosphor**. In Phosphor, the wireframe illustration leaves room for longer lists. The sidebar choice is saved separately from your terminal profile.

Type `exit` to end a pane's shell. Closing the window or quitting TermSpace leaves background tasks running and using memory. Reopening the app reconnects to the last local session. After a Mac restart, TermSpace restores pane proportions and working directories with fresh shells. Running processes and unsaved edits cannot be recovered. If the window is too small, you can open a single pane and keep the saved layout until you choose to replace it.

## Themes

Right-click or Control-click in the terminal to pick a theme. Option-click with the secondary mouse button to open the tmux menu. You can also use the **Themes** menu or the palette button in the sidebar. **Follow Terminal Default** checks the default Terminal.app profile when TermSpace opens or becomes active. Pick a specific profile to pin it, or choose **TermSpace Dark** for the original colors. The selection applies to all workspaces and persists across launches. After adding or editing profiles, choose **Reload Terminal Themes**.

TermSpace reads profile names, fonts, foreground, background, cursor and selection colors, and the 16 ANSI colors. Terminal.app settings stay unchanged. Basic follows the system appearance when its colors are unspecified. Missing fonts fall back to the system monospaced font at the same size. Backgrounds are opaque. Background images, blur, startup commands, and key mappings are ignored. Changing font size adjusts the terminal grid. Press ⌘0 to reset the size for the current theme.

## Sessions and local data

- Your login shell keeps its existing configuration. SwiftTerm rendering may differ slightly from Terminal.app. Local tmux keeps local processes running. Recovery after an SSH disconnect depends on the remote host.
- Upgrading from the paired version leaves existing Terminal.app windows open. Two clients attached to one workspace share input and output. To detach the old client and keep its processes running, press Ctrl+B, release, then press D in the old window.
- TermSpace saves workspace metadata, directories, and layouts in `~/Library/Application Support/TermSpace/spaces.json`. The file excludes terminal output. Each tmux pane keeps up to 2,000 lines of scrollback. Global tmux and shell settings stay unchanged.
- Run `tmux -L termspace ls` to list sessions on the dedicated server. TermSpace reconnects to one workspace at launch and renders one client at a time.

## Build and test

You need macOS 14 or later, Swift 6.2, and tmux from Homebrew. This build was tested with tmux 3.7c. Run `./build.sh` to create `.build/TermSpace.app`. The first build downloads and verifies a pinned SwiftTerm v1.99.6 archive. Later builds reuse the static library. The app includes the SwiftTerm license and runs without a development server.

Run `./test.sh` for isolated tests. Leave the test window untouched. `Tests/Embedded.swift` drives an AppKit window and a temporary PTY with keyboard and mouse events to check UTF-8 output, rendering, divider dragging in both directions, double-click zoom, workspace switching, and shell continuity across window closure. `Tests/EngineTests.swift` verifies layout recovery, multiple clients, and unavailable directories on an isolated tmux server.

After building, run `python3 Tests/Benchmark.py 4` for a four-pane benchmark. It starts the release client on a separate server, waits 60 seconds, and uses the physical footprint reported by `vmmap` for the app, tmux server, and client. Shell usage is reported separately.

## Memory measurements

A short TermSpace 2.2 check with Graphite and four idle panes measured 65.05 MiB after five seconds (59.5 MiB for the app and 5.55 MiB for tmux). The four shells used another 16.8 MiB.

The earlier baseline below was measured on Apple Silicon running macOS 27.0.1 on December 27, 2026. Each scenario used an isolated workspace and settled for 60 seconds. Values are steady-state physical memory in MiB. They exclude the four zsh processes (about 15.5 MiB combined) and other workloads. Peak usage may be higher.

| Scenario | TermSpace | tmux server and client | Total |
| --- | ---: | ---: | ---: |
| Four idle panes | 50.6 | 5.55 | 56.15 |
| After 30 round trips between two sessions | 50.9 | 5.55 | 56.45 |
| After 6,500 lines per pane and switching panes | 51.0 | 6.58 | 57.58 |

Workspace switches averaged about 54 ms on this machine, excluding final frame latency. The screenshot uses temporary workspaces and a short prompt. Prompts, font rendering, and output depend on local settings. The tests cover UTF-8 echo. Candidate window placement may vary with third-party input methods.

## License

TermSpace is licensed under the [Apache License 2.0](LICENSE). [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) uses the MIT license. The build copies both licenses into the app's `Contents/Resources` directory.
