# TermSpace Implementation Plan

> **For agentic workers:** REQUIRED: Use superpowers:subagent-driven-development (if subagents available) or superpowers:executing-plans to implement this plan. Steps use checkbox syntax for tracking.

**Goal:** Ship a native local Terminal.app sidebar for persistent, freely split shells with measured overhead.

**Architecture:** A Foundation adapter owns a private tmux server. AppKit coordinates state, window ownership and actions. Both run in a single app with no additional daemon beyond tmux.

**Tech Stack:** Swift 5 mode, AppleScript through NSAppleScript, AppKit, Homebrew tmux, swiftc.

---

## Chunk 1: Native sidebar and private local sessions

### Task 1: Session engine with app integration

Files: Sources/Engine.swift (tmux subprocess and session API), Sources/Layout.swift (snapshot conversion), Resources/tmux.conf, Tests/EngineTests.swift. Integration owner adds Sources/Store.swift (private atomic JSON), Sources/Terminal.swift (TTY and window pairing), Sources/Sidebar.swift (AppKit), Sources/App.swift and Sources/main.swift (lifecycle and commands), Sources/Keys.swift (optional keys), Tests/StoreTests.swift, build.sh, Resources/Info.plist, README.md.

- [ ] Write isolated tests first. Use a UUID socket and temporary directories. Run swiftc Sources/{Engine,Layout}.swift Tests/EngineTests.swift -o /tmp/ts-engine-tests and expect missing symbols. Cover splitting, directories with spaces and quotes, 7:3 and 1:2, zoom snapshot, resize, reattachment PID and restoration after stopping only the test server.
- [ ] Implement Engine(socket: String, config: String), Codable Equatable Snapshot, LiveSession and a throwing subprocess runner with explicit args. Run private tmux -L socket -f config and strip TMUX. Configure mouse, 2000 lines and no status. Use actual tmux layout data and cwd per pane, proportional sizing, no replay. Verify restored sizes to a cell and failed restore retains original snapshot. Run /tmp/ts-engine-tests and expect pass.
- [ ] Integration owner tests malformed JSON, safe paths, protected fallback and pairing via swiftc Sources/Store.swift Sources/{Engine,Layout}.swift Tests/StoreTests.swift -o /tmp/ts-store-tests. Implement UUID-backed workspaces, private atomic JSON and protected snapshots. Expect test binary success.
- [ ] Implement native sidebar list, group/favorite/search/edit, bottom buttons, recovery confirmations and states. Pair by Terminal window ID, selected TTY and live tmux client. Use fixed attach command only in new windows. Validate before focus and shortcuts, suspend following when inactive and handle permission denial. Support managed-only opt-in Cmd+D, Shift+D, arrows, Shift+Return, Shift+P. Test selection and error cases.
- [ ] Build via bash build.sh with swiftc -O, app bundle and ad hoc signing. Check codesign --verify and open the installed app in ~/Applications. Exercise real UI when permitted and isolated test fixtures otherwise. Record limits.
- [ ] Benchmark release using vmmap -summary on app, private server, clients and report shell/Terminal separately after 60 seconds at idle, single and four panes, output and switches. Document setup, shortcuts, privacy and results in README.md. Commit source and tests via git add Sources Resources Tests build.sh README.md then git commit -m 'Ship local TermSpace sidebar'.

### Shared contract and acceptance commands
- [ ] Engine(socket: String, config: String) nonthrowing. All of these throw on failure. sessions() -> [String:LiveSession] with LiveSession.count: Int, zoomed: Bool, ttys: [String]. Empty when server is absent. create(_ id:String, path:String, snapshot:Snapshot?, width:Int, height:Int) -> [String] returns missing directory warnings, removes only new session on failed restore. snapshot(_ id:String) -> Snapshot, action(_ id:String, _ op:String) supports right, down, zoom, L, R, U, D. attachCommand(_ id:String) -> String shell-quoted exec with validated UUID. EngineError.missing and EngineError.layout distinguish missing runtime and fallback. Store persists protected: Bool across restart. Unknown status on thrown query blocks creation or removal.
- [ ] After implementation compile and run using swiftc Sources/{Engine,Layout}.swift Tests/EngineTests.swift -o /tmp/ts-engine-tests && /tmp/ts-engine-tests and swiftc Sources/{Engine,Layout,Store,Terminal}.swift Tests/StoreTests.swift -o /tmp/ts-store-tests && /tmp/ts-store-tests. Both exit 0. Include duplicate names, missing binary and directory, protected layout across sync/restart, failure or ambiguity during matching, and unknown status.
- [ ] Desktop checklist: move docked window, switch focus to unmanaged tab and back, verify no interception outside managed windows, check splitting/navigation/zoom and denial fallbacks. Compare physical totals with 80 MiB budget, after over 2000 lines of output and repeated switches.
