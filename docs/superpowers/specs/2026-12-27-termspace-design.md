# TermSpace for Mac — native Terminal sidebar

December 27, 2026 · Local edition

## Workflow

Open TermSpace on the Mac to see workspaces on the left and Terminal.app in an adjacent window on the right. Manage only local workspaces created through the sidebar. Leave existing terminals and remote machines alone.

- Start with **New Workspace** and the home directory. Let users change the name and folder. Support search, renaming, favorites, and collapsible groups. Display session status, pane count, and selection.
- Clicking a workspace brings its paired window forward or reopens the window and reattaches to the session. Each workspace has a separate window. Follow one window at a time and avoid creating duplicates on repeated clicks.
- Offer **Split Right**, **Split Down**, **Toggle Zoom**, and **Save Layout** in the sidebar footer. New panes inherit the active directory. Support click selection and draggable dividers. Return focus to Terminal after each action.
- Keep local tasks running when the user closes a window or quits the sidebar. Typing `exit` ends that shell. Only allow removal of stopped workspaces after confirmation. Keep directories and files intact.

## Splitting and resizing panes

- Click a pane to split it repeatedly along either axis. Allow mixed directions and unequal sizes while keeping other areas in place. For example, give the left pane 70% of the width and divide the right column into a short top pane and a taller bottom pane.
- Drag horizontal or vertical dividers inside the terminal to resize adjacent regions in real time. Resize nested panes within those regions. Align tiled panes to rows and columns without overlap. If space runs out, preserve the layout and suggest enlarging the window or moving a divider.
- Zoom the active pane to fill the terminal while the other tasks keep running. Toggle again to restore the layout. Saving while zoomed preserves the original pane tree and proportions. Restore the tree before splitting a zoomed pane.
- Record the split direction, relative sizes, and directories at each level. Restore the original layout at the same size. At other sizes, distribute rows and columns proportionally while reserving space for borders and minimum pane sizes.

## Windows and permissions

Swift and AppKit draw the sidebar and manage its window. Ask for macOS Automation access to Terminal when opening the first workspace. Use AppleScript `do script` only to launch a fixed local attach command in a new window. Verify ownership with window IDs, tab TTYs, and tmux clients. Ignore titles and never simulate input into existing shells. On sidebar restart, match sessions, client TTYs, and tabs again. Reuse a unique match or let the user choose among several windows. Create a window only after confirming there is no client. On a failed query or lost association, stop controlling the window and prompt for reconnection.

Reserve about 250 points on the left for new windows. Follow normal foreground Terminal windows as they move and resize. Keep the sidebar visible near screen edges, floating independently if necessary. Let other applications come forward. Keep reconnection available when Terminal is minimized or closed. Pause following in native full screen, on unmanaged tabs, or when ownership is uncertain. Offer **Dock Again**.

Keep Accessibility access optional. With permission, handle shortcuts only when a managed Terminal tab is frontmost. Use ⌘D to split right, ⇧⌘D to split down, ⌘ and an arrow key to change panes, ⇧⌘Return to toggle zoom, and ⇧⌘P to focus search. Pass events through if the target is uncertain. Keep buttons working without shortcut permissions. If Automation access is denied, offer Settings and Retry without repeated prompts.

## Sessions and recovery

- Use a dedicated local tmux server named `termspace` with its own configuration. Preserve shell startup files, Terminal defaults, and global tmux settings. Check common Homebrew paths and PATH. If tmux is missing, explain how to install it and offer a retry.
- Map each workspace UUID to a session and manage its current tmux window. Pass arguments as arrays to keep user names and paths out of shell commands. Reattach to live sessions without replaying startup commands. Label failed status queries as unknown.
- Store workspace details, the last selection, the current layout, and pane directories in a private JSON file under `~/Library/Application Support/TermSpace`. Write changes atomically, sync periodically, and allow manual saves. Exclude terminal output, commands, credentials, and input history. On read failure, preserve the file and offer recovery instructions.
- After a reboot or tmux shutdown, reopen a workspace from its latest layout and directories with a fresh shell in each pane. Running processes and unsaved edits cannot be restored. Fall back to the home directory with a warning for missing folders. If the layout cannot fit, offer one pane and protect the snapshot. Keep this protection across launches. Automatic sync and shutdown must preserve the snapshot until the user explicitly replaces it. SSH reconnection, cross-machine sync, and internal application state are outside the scope.

## Memory and idle overhead

- Share one AppKit sidebar process and one tmux server across workspaces. Cache only metadata and layouts. Query status on demand. Avoid duplicating terminal output, loading a browser engine, or taking live screenshots. Prefer system events for window switching. Poll less often when idle and suspend following in the background.
- Limit scrollback to the most recent 2,000 lines per pane. Background tasks still consume memory after a window closes. Distinguish running and stopped workspaces in the sidebar.
- Target at most 80 MiB of combined physical memory for the sidebar, dedicated tmux server and client, and resident helpers with one workspace and four idle shell panes. Verify this target by measurement. Report Terminal.app, shells, and their workloads separately.

## Acceptance tests

1. Use temporary data and an isolated server. Verify that identically named workspaces operate independently and directories with spaces, Unicode characters, and quotes work.
2. Reopen a managed window and check shell PIDs, working directories, and panes. Verify that unrelated windows stay untouched. Restart the sidebar with Terminal open and confirm it reuses the window without adding clients.
3. Stop only the test server. Restore three panes and directories from a snapshot without replaying processes. Test missing folders, corrupt files, and missing dependencies. Check that single-pane fallback preserves recovery through automatic sync and restart.
4. On an authorized desktop, test docking, switching, focus changes, shortcuts, and fallback after permission denial. Identify any untested cases.
5. Split the window 7 to 3 horizontally, then divide the right column 1 to 2 vertically. Dragging the right divider must preserve the left pane's size. Zoom the lower right pane, save, and restore. Check divider positions and shell PIDs. Stop the test server and restore at the original and a larger size. Check split directions and allow at most one cell of rounding error per level.
6. Test a release build with an empty sidebar, one pane, four panes, and four panes after repeated switches. After 60 seconds per scenario, record individual and total physical memory with macOS `footprint` or `vmmap`. Repeat after exceeding scrollback in all four panes. Compare with idle memory and check for sustained growth during switching. Explain any excess over the target.
