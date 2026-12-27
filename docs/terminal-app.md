# Terminal.app companion edition

This edition docks an AppKit sidebar next to Terminal.app. Each workspace has a session on the private `termspace` tmux server. The sidebar manages only the local sessions it starts.

## Open and split

Click **+**, choose a directory, and enter a name. Click a row to reconnect. Use **…** to edit, favorite, or remove a stopped workspace. Allow Automation access to Terminal on first connection. If denied, enable access in **System Settings → Privacy & Security → Automation** and reconnect.

Select a pane and use the three buttons at the bottom to split right, split down, or toggle zoom. Drag dividers inside Terminal to resize panes in character cells. tmux handles scrolling.

Enable optional shortcuts in Settings after granting Accessibility access. Press ⌘D to split right, ⇧⌘D to split down, ⌘ and an arrow key to select a pane, ⇧⌘Return to toggle zoom, or ⇧⌘P to search. Shortcuts may take half a second to activate after a tab switch.

## Exit and recover

Press Ctrl+B, release, then press D to detach and keep local tasks running. Type `exit` to end the current shell. After a restart, snapshots restore panes and directories with new processes. Replacing a protected layout requires manual confirmation.

TermSpace stores names, directories, groups, and layouts in `~/Library/Application Support/TermSpace/spaces.json`. It excludes commands and terminal output. Each tmux pane keeps up to 2,000 lines of scrollback. The sidebar and Terminal occupy separate windows. Following pauses in full screen. Global tmux configuration and shell startup scripts stay unchanged.

## Build and verification

Install the Swift toolchain and Homebrew tmux on macOS. Run `./build.sh` to create `.build/TermSpace.app` and `./test.sh` to check isolated sessions, snapshots, AppleScript compilation, and sidebar rendering. Run `python3 Tests/Benchmark.py 4` for a four-pane PTY benchmark. Leave the test windows untouched. Use 0 for an empty sidebar or 1 for a single pane.

Measurements used a release build on Apple Silicon and summed physical footprints from `vmmap -summary`. The isolated PTY test disabled window following and excluded Terminal.app and shells. The empty sidebar used about 21.5 MiB, one pane 29.3 MiB, and four panes 28.9 MiB. After 30 round trips between two sessions, the four-pane configuration used 29.7 MiB. With a real Terminal.app connection, the sidebar and tmux together used about 46 MiB. These figures vary by system.
