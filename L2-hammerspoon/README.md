# L2 · OS Control Center (Hammerspoon)

[English](README.md) | [中文](README-zh.md)

[← Part 0 · The seven-layer map](../README.md)

![Hammerspoon as a deterministic desktop control hub](assets/01-cover-en.png)

L2 is the deterministic execution layer that grew out of daily Mac use long before AI agents entered the workflow. Karabiner decides which key chord was pressed; Hammerspoon decides what that chord actually does: compute a window frame, move a window to another display, focus an app, route the input source, or run a guard rail. It is a small, boring, testable desktop control hub.

The layer boundary is deliberate. L1 owns trigger keys and calls L2 through a URL scheme. L2 owns execution, geometry math, multi-display policy, application routing, input-source switching, and the offline Lua unit tests around those behaviors. Neither side duplicates the other's responsibilities.

## Design principle: triggers in Karabiner, execution in Hammerspoon

- **Karabiner defines trigger keys.** The `Tab + W` window sublayer, application launch keys, and input-source keys live in L1. They send `hammerspoon://window?action=...`, `hammerspoon://app?name=...`, `hammerspoon://switch-to-english`, or `hammerspoon://switch-to-chinese`.
- **Hammerspoon executes actions.** `window.lua` calculates frames and displays; `input_source.lua` applies the input-source policy; `utils.lua` and feature modules expose the remaining URL events.
- **Every module stays small and independently testable.** Pure Lua tests mock the Hammerspoon runtime (`hs.screen`, `hs.window`, `hs.task`, `hs.timer`, `hs.canvas`, `hs.axuielement`) instead of requiring the Hammerspoon app to run.

| Role | Responsibility | Location |
| --- | --- | --- |
| Karabiner-Elements + TypeScript DSL (L1) | Trigger keys, `Tab + W` window sublayer, input-source triggers | L1 archive; keeps only the calling contract |
| Hammerspoon (L2) | URL event dispatch, window engine, app and input routing, verification | [`hammerspoon/`](hammerspoon/) |
| Lua unit tests (L2) | Offline behavior checks against mocked Hammerspoon APIs | [`tests/`](tests/) |
| Verification script (L2) | Lua syntax and tests, PNG checks, README refs, privacy scan | [`verify.sh`](verify.sh) |

## URL scheme contract

L2 registers **16 URL events**. The `window` event exposes **23 actions**. The contract is stable and intentionally small:

| Event | Parameters | Owner module | Behavior |
| --- | --- | --- | --- |
| `window` | `action=<action>` | `window.lua` | Run one of the 23 window actions and center the pointer on the focused window |
| `app` | `name=<application>` | `window.lua` | Launch or focus an app, center the pointer, then apply the input-source policy |
| `reload` | — | `window.lua` | Reload the Hammerspoon configuration |
| `switch-to-english` | — | `utils.lua` → `input_source.lua` | Switch to the English input source with a refresh handshake |
| `switch-to-chinese` | — | `utils.lua` → `input_source.lua` | Switch to the Chinese input source with a refresh handshake |
| `toggle-dock` | — | `utils.lua` → `dock.lua` | Toggle Dock auto-hide on the left edge and adjust window layouts |
| `copy-bundle-id` | — | `utils.lua` | Copy the frontmost app bundle ID to the clipboard |
| `copy-app-name` | — | `utils.lua` | Copy the frontmost app name to the clipboard |
| `toggle-lid-sleep` | — | `utils.lua` | Toggle display and system sleep assertions together |
| `toggle-show-keypress` | — | `utils.lua` | Toggle the live keypress canvas overlay |
| `show-app-shortcuts` | — | `app_shortcuts.lua` | Show a chooser of menu shortcuts for the frontmost app |
| `toggle-cheatsheet` | — | `cheatsheet.lua` | Toggle the searchable shortcut cheatsheet |
| `move-lark-windows` | — | `lark.lua` | Move floating Lark Meetings windows to the next display |
| `clean-keyboard` | — | `keyboard_cleaner.lua` | Lock the keyboard, switch Karabiner to Clean, and suspend Mouseless |
| `profile-sync` | — | `watchers.lua` | Run `sync.sh` from the configured sync directory |
| `profile-pull` | — | `watchers.lua` | Run `pull.sh` from the configured sync directory |

The `window` actions are: `left-half`, `right-half`, `top-half`, `bottom-half`, `top-left`, `top-right`, `bottom-left`, `bottom-right`, `maximize`, `center`, `restore`, `wider`, `narrower`, `taller`, `shorter`, `side-toggle`, `next-display`, `previous-display`, `display-1`, `display-2`, `display-3`, `toggle-fullscreen`, and `close`.

![Modular architecture and URL scheme contract](assets/02-architecture-en.png)

## What L2 covers

L2 contains **14 Lua modules**, one shell helper, and two shortcut data files:

| Module | Responsibility |
| --- | --- |
| [`hammerspoon/init.lua`](hammerspoon/init.lua) | Entry point: disables window animation, enables `hs.ipc`, watches Lua files for reload, loads all modules, and installs Spoons when `SpoonInstall` is available (missing `SpoonInstall` is skipped safely) |
| [`hammerspoon/window.lua`](hammerspoon/window.lua) | Window geometry engine, 23 actions, multi-display routing, pointer centering, and URL bindings |
| [`hammerspoon/input_source.lua`](hammerspoon/input_source.lua) | English/Chinese switching with a refresh handshake and per-app keep/switch policy |
| [`hammerspoon/utils.lua`](hammerspoon/utils.lua) | Clipboard helpers, keypress overlay, sleep assertion toggle, and shared URL bindings |
| [`hammerspoon/cheatsheet.lua`](hammerspoon/cheatsheet.lua) | Searchable shortcut chooser. Reads optional sources from `configdir/sources/` (`karabiner.json`, `rex-guide.md`, `neovim-keymaps.lua`) and keeps built-in macOS, Karabiner, Vimium, Neovim and app shortcuts |
| [`hammerspoon/app_shortcuts.lua`](hammerspoon/app_shortcuts.lua) | Frontmost-app menu shortcut chooser with AppleScript fallback and optional JSON/CSV shortcut sets from `configdir/shortcuts/` |
| [`hammerspoon/dock.lua`](hammerspoon/dock.lua) | Dock hide/show layout reconciliation: reserves the same left inset on every display, protects maximized windows, and never stores window layouts |
| [`hammerspoon/keyboard_cleaner.lua`](hammerspoon/keyboard_cleaner.lua) | Keyboard lock mode with a three-key unlock chord, Karabiner Clean/Default recovery, and Mouseless suspend/reopen |
| [`hammerspoon/lark.lua`](hammerspoon/lark.lua) | Moves Lark Meetings floating windows to the next display |
| [`hammerspoon/orca_bots.lua`](hammerspoon/orca_bots.lua) | Enables `Command+1`–`9` bot switching only while Orca is frontmost, with AXPress and pointer-click fallback |
| [`hammerspoon/watchers.lua`](hammerspoon/watchers.lua) | Screen and battery watchers plus asynchronous profile sync scripts (`HAMMERSPOON_SYNC_DIR`, default `configdir/sync`) with coalescing and timeout cleanup |
| [`hammerspoon/quota_menubar.lua`](hammerspoon/quota_menubar.lua) | Menu bar quota summary, stale-data handling, scheduled refresh, and public quota links |
| [`hammerspoon/quota_rex.lua`](hammerspoon/quota_rex.lua) | Serialized coroutine driver for quota CLI probes through the local and remote Rex routes |
| [`hammerspoon/quota_tui.lua`](hammerspoon/quota_tui.lua) | Pure parsers and state guards for the quota CLI terminal output |
| [`hammerspoon/quota_shell.sh`](hammerspoon/quota_shell.sh) | Expiring-token shell wrapper used by the quota probe panes |
| [`hammerspoon/shortcuts/chrome.json`](hammerspoon/shortcuts/chrome.json) | Generic Chrome shortcut catalogue used by `app_shortcuts.lua` |
| [`hammerspoon/shortcuts/obsidian.json`](hammerspoon/shortcuts/obsidian.json) | Generic Obsidian shortcut catalogue used by `app_shortcuts.lua` |

### 1. Window engine and multi-display policy

`window.lua` computes every action from the focused window's `frame()` and screen's usable `frame()` rather than the full display rectangle. That keeps centering and side layouts clear of the menu bar and Dock. Key behaviors:

- **Half and third cycling.** `left-half`, `right-half`, `top-half`, and `bottom-half` cycle between `1/2` and `1/3` of the usable screen on repeated presses. Switching sides or orientation resets to `1/2`.
- **Corners, center, restore, resize.** Four corners divide the usable frame in halves; `center` uses the usable frame; `restore` centers a `60% × 60%` window; `wider` / `narrower` / `taller` / `shorter` resize from the bottom-right edge with a 5% step and clamp to the visible screen bounds.
- **Side layout.** `side-toggle` cycles left → center → right on landscape displays and top → middle → bottom on portrait displays.
- **Physical display order.** `sortedScreens()` sorts by full-frame `x`, `y`, then screen `id`. `next-display` / `previous-display` wrap around that order; `display-1` / `display-2` / `display-3` jump directly and ignore out-of-range or same-screen targets.
- **Maximize on target.** Moving displays calls `moveToScreen()` and then sets the target screen's usable frame. Every successful action also recenters the pointer on the focused window.

![Window engine and multi-display policy](assets/03-window-engine-en.png)

### 2. Input sources, app routing, and shortcuts

- **Input-source policy.** `input_source.lua` sets `com.apple.keylayout.ABC` for English and `com.tencent.inputmethod.wetype.pinyin` for Chinese. Switching away and back forces macOS to rebind the input context; a harmless Right Control flags event refreshes the active app. Chat apps in `KEEP_INPUT_SOURCE_BUNDLE_IDS` keep their current source; all other apps switch to English after `app` focus.
- **Shortcut cheatsheet.** `cheatsheet.lua` builds a searchable chooser from built-in shortcuts plus optional local sources. It understands the Karabiner JSON shape, two-column Markdown tables under `## 日常键位`, and Neovim `keymap()` lines, and can execute window, app, URL, quit, folder, keystroke, and Hammerspoon URL actions.
- **Per-app shortcut chooser.** `app_shortcuts.lua` reads menu trees through Accessibility with an AppleScript fallback, inserts JSON shortcut sets for Chrome and Obsidian, and accepts an optional DBeaver CSV at `configdir/shortcuts/dbeaver_keys.csv`.
- **Dock reconciliation.** `dock.lua` stores only maximized-window identities during a transition, never window layouts. It measures the Dock inset, settles work areas, adjusts windows safely, and keeps nonstandard, hidden, minimized, and fullscreen windows untouched.
- **Keyboard cleaning mode.** `keyboard_cleaner.lua` switches Karabiner to the Clean profile, quits Mouseless gracefully, swallows keyboard/modifier/media events, and unlocks with `Esc + Space + Return`. Recovery intent is persisted until the Default profile restore and Mouseless reopen succeed.
- **Orca bot routing.** `orca_bots.lua` enables `Command+1`–`9` only while Orca is frontmost and selects the Nth visible Bot row with AXPress or a guarded pointer click.
- **Watchers.** `watchers.lua` watches display count and low battery events, and runs executable `sync.sh` / `pull.sh` scripts from `HAMMERSPOON_SYNC_DIR` (default: `configdir/sync`) with coalesced follow-up runs and timeout cleanup.
- **Quota dashboard.** `quota_menubar.lua`, `quota_rex.lua`, `quota_tui.lua`, and `quota_shell.sh` parse quota CLI output in isolated Rex panes, guard probe lifecycles, show a menu bar summary, and link to public provider usage pages.

### 3. Lua unit tests and engineering verification

The archive ships **6 Lua test files** with a mocked Hammerspoon runtime. Tests run with plain `lua` and do not require the Hammerspoon app or any private paths:

| Test file | Cases | Coverage |
| --- | --- | --- |
| [`tests/test_window.lua`](tests/test_window.lua) | 7 named cases | Half/third cycling, portrait side-toggle, usable-frame centering, physical display ordering, direct display jumps, Lark floating window cycling, keypress canvas placement |
| [`tests/test_dock.lua`](tests/test_dock.lua) | 23 named cases | Dock show/hide insets across displays, negative display origins, display unplug migration, repeated notifications, width changes, AX fallback, error isolation, timers |
| [`tests/test_cheatsheet.lua`](tests/test_cheatsheet.lua) | 9 named cases | Source parsing, escaped pipes, aliases, legacy-entry exclusion, missing sources, action dispatch |
| [`tests/test_orca_bots.lua`](tests/test_orca_bots.lua) | 12 named cases | Watcher gating, row reordering, AXPress, pointer fallback, stale callbacks, hit testing, exception recovery |
| [`tests/test_task_lifecycle.lua`](tests/test_task_lifecycle.lua) | 8 named cases | Watcher/task coalescing, sync directory env handling, timeout cleanup, reload safety, keyboard-cleaner recovery, Orca hotkey lifecycle |
| [`tests/test_quota_menubar.lua`](tests/test_quota_menubar.lua) | 1 end-to-end scenario | TUI state guards, serialized quota probes, stale fallback, exit fencing, timers, reload cleanup |

That is **59 named cases plus 1 end-to-end scenario = 60 passing checks** in total. `verify.sh` runs `luac -p` on every module and test, runs all 6 test files, checks the 8 PNG assets (dimensions, chunk CRCs, no text metadata), resolves README image references, and runs a generic privacy scan with optional external denylist injection.

![Lua unit tests and verification pipeline](assets/04-lua-testing-en.png)

## Privacy and scope

The archive is self-contained and contains no credentials, API keys, tokens, private keys, absolute user paths, private repository names, internal hostnames, or personal email addresses. The default privacy scan checks absolute user-home paths, home-relative config/code paths, private key blocks, token-like secrets, email addresses, and IPv4 addresses. Project-specific denylist terms can be supplied at verification time through `L2_PRIVACY_DENYLIST` or `L2_PRIVACY_DENYLIST_FILE`; injected terms are never stored in this repository.

The quota modules use generic account aliases (`A1`, `B1`, `G1`) and a generic `Remote Host` label instead of personal account handles or host labels. The profile sync watcher uses a configurable directory instead of a fixed personal path. The cheatsheet reads optional sources from `configdir/sources/` and never loads executable configuration.

Retained real application and layout names in the working code, listed explicitly for review:

- **Input-source policy:** WeType (`com.tencent.inputmethod.wetype.pinyin`) as the Chinese source; WeChat, Lark, and QQ bundle IDs as chat apps that keep the current source.
- **Feature integrations:** Lark Meetings (`Lark Meetings`), Orca (`com.stablyai.orca`), Karabiner-Elements CLI, and Mouseless (`net.sonuscape.mouseless`).
- **Shortcut catalogues and built-in cheatsheet:** Chrome and Obsidian JSON sets; built-in entries for Neovim, Vimium, Typeless, Maccy, WeType, Karabiner, Mouseless, and macOS.
- **Window test fixtures:** sample display rectangles (`1728 × 1117`, `2560 × 1440`, and portrait `1440 × 2560`) used only as synthetic geometry, not device identifiers.

## Quick start and verification

Copy the contents of [`hammerspoon/`](hammerspoon/) into your Hammerspoon configuration directory (the directory exposed as `hs.configdir`), then reload Hammerspoon. On load, `init.lua` disables window animation, enables `hs.ipc`, starts the Lua path watcher, loads all modules, and enables display/system sleep assertions through `utils.init()`. Spoon installation is best-effort: when `SpoonInstall` is unavailable, startup continues and logs a skip message. Optional shortcut sources go in `configdir/sources/`, optional JSON/CSV shortcut sets in `configdir/shortcuts/`, and optional profile sync scripts in `configdir/sync/` or the directory named by `HAMMERSPOON_SYNC_DIR`.

Run the test suite and full archive verification from this directory:

```bash
cd L2-hammerspoon
lua tests/test_window.lua
./verify.sh

# Optional external privacy denylist injection
L2_PRIVACY_DENYLIST="private-term" ./verify.sh
L2_PRIVACY_DENYLIST_FILE=/path/to/terms.txt ./verify.sh
```

`verify.sh` requires `lua`, `luac`, `bash`, and `python3`. It prints `PASS` / `FAIL` lines in English and exits non-zero if any Lua syntax check, test case, PNG check, README reference check, or privacy check fails.

## File layout

```text
L2-hammerspoon/
├── README.md                          # English overview
├── README-zh.md                       # Chinese overview
├── verify.sh                          # Lua / PNG / README / privacy verification
├── assets/
│   ├── README.md                      # all eight illustrations
│   ├── 01-cover.png                   # cover (Chinese)
│   ├── 01-cover-en.png                # cover (English)
│   ├── 02-architecture.png            # modular architecture and URL scheme (Chinese)
│   ├── 02-architecture-en.png         # modular architecture and URL scheme (English)
│   ├── 03-window-engine.png           # window engine and multi-display policy (Chinese)
│   ├── 03-window-engine-en.png        # window engine and multi-display policy (English)
│   ├── 04-lua-testing.png             # Lua tests and verification pipeline (Chinese)
│   └── 04-lua-testing-en.png          # Lua tests and verification pipeline (English)
├── hammerspoon/
│   ├── init.lua                       # entry point and module loader
│   ├── window.lua                     # window geometry engine and URL dispatch
│   ├── input_source.lua               # input-source switching and per-app policy
│   ├── utils.lua                      # clipboard, keypress overlay, sleep helpers
│   ├── cheatsheet.lua                 # searchable shortcut cheatsheet
│   ├── app_shortcuts.lua              # frontmost-app shortcut chooser
│   ├── dock.lua                       # Dock layout reconciliation
│   ├── keyboard_cleaner.lua           # keyboard lock and recovery
│   ├── lark.lua                       # Lark Meetings window helper
│   ├── orca_bots.lua                  # Orca bot shortcut routing
│   ├── watchers.lua                   # display, battery, and profile sync watchers
│   ├── quota_menubar.lua              # quota menu bar summary
│   ├── quota_rex.lua                  # quota probe coroutine driver
│   ├── quota_tui.lua                  # quota TUI parsers and guards
│   ├── quota_shell.sh                 # expiring-token shell wrapper
│   └── shortcuts/
│       ├── chrome.json                # generic Chrome shortcut set
│       └── obsidian.json              # generic Obsidian shortcut set
└── tests/
    ├── test_cheatsheet.lua            # cheatsheet source and action tests
    ├── test_dock.lua                  # Dock transition tests
    ├── test_orca_bots.lua             # Orca bot routing tests
    ├── test_quota_menubar.lua         # quota end-to-end scenario
    ├── test_task_lifecycle.lua        # watcher, cleaner, and hotkey lifecycle tests
    └── test_window.lua                # window geometry and display tests
```

[MIT license](../LICENSE)
