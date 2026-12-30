# L2 · Hammerspoon Desktop Control Hub

[English](README.md) | [中文](README-zh.md)

[← Part 0 · The seven-layer map](../README.md)

L2 handles **window management**, **shortcut lookup** and **small desktop utilities**. Karabiner recognizes the key combinations in L1. Hammerspoon moves a window to the next display, finds a forgotten shortcut or locks the keyboard for cleaning.

**Illustrated guide** · 01 Overview → 02 Shortcut finder → 03 Window engine → 04 Small utilities

![Hammerspoon Desktop Control Hub with three cards for window management, shortcut lookup and small utilities](assets/01-cover-en.png)

## Shortcut finder

Global shortcuts are only half the story. Apps have their own commands, and seeing each command alongside its keys makes it easier to learn as you work.

- **Search across apps.** Press `Option + Space` and type `Spotlight`. The cheatsheet shows `Cmd + Space`. Press Return to run it. [`cheatsheet.lua`](hammerspoon/cheatsheet.lua) (1317 lines) combines macOS, Karabiner, Vimium, Neovim and app shortcuts with optional local sources, including Rex. Entries with actions can move windows, open or quit apps, open folders or URLs, send keystrokes and trigger Hammerspoon events.
- **Learn the active app’s shortcuts.** With Chrome in front, press `Tab + H + K` to trigger `show-app-shortcuts`. Search for `Reopen` to find **Reopen Last Closed Tab** (`Cmd + Shift + T`). [`app_shortcuts.lua`](hammerspoon/app_shortcuts.lua) (807 lines) reads the current menu tree through Accessibility (AX) and can fall back to AppleScript. It prefers the supplied Chrome and Obsidian JSON catalogues when available and accepts an optional DBeaver export at `configdir/shortcuts/dbeaver_keys.csv`.

The optional sources in `configdir/sources/` include Karabiner JSON, the two-column table under `## 日常键位` in the Rex guide, and Neovim `keymap()` lines.

![The global cheatsheet finds Spotlight and Chrome’s shortcut chooser shows how to reopen a closed tab](assets/02-shortcuts-en.png)

## Window management across displays

L2 supports **23 window actions**. L1 maps 22 of them to `Tab + W` and binds `close` separately to `Cmd + Shift + W`. Hold `Tab + W` and press `H` for the left half, then repeat to use the left third. `I`, `O` and `P` target the first three displays in physical order. [`window.lua`](hammerspoon/window.lua) uses the available work area for layouts and recenters the pointer on the focused window after each action.

![Window layouts, display order and usable space around the Dock](assets/03-window-engine-en.png)

- **Half and third cycling.** `left-half`, `right-half`, `top-half`, and `bottom-half` cycle between `1/2` and `1/3` of the usable screen on repeated presses. Switching sides or orientation resets to `1/2`.
- **Corners, center, restore, resize.** Four corners divide the usable frame in halves; `center` uses the usable frame; `restore` centers a `60% × 60%` window; `wider` / `narrower` / `taller` / `shorter` resize from the bottom-right edge with a 5% step and clamp to the visible screen bounds.
- **Side layout.** `side-toggle` cycles left → center → right on landscape displays and top → middle → bottom on portrait displays.
- **Physical display order.** `sortedScreens()` sorts by full-frame `x`, `y`, then screen `id`. `next-display` / `previous-display` wrap around that order; `display-1` / `display-2` / `display-3` jump directly and ignore out-of-range or same-screen targets.
- **Maximize on target.** Moving displays calls `moveToScreen()` and then sets the target screen's usable frame. Every successful action also recenters the pointer on the focused window.

## Small utilities

![Six desktop tools for AI quota, Orca bots, input sources, keyboard cleaning, desktop toggles and system events](assets/04-utilities-en.png)

- **Menu-bar AI quota.** The `quota_*` modules and `quota_provider.py` query local Codex, local AGY and OpenCode Go through structured CLI and API output, cache per-account AGY and OpenCode Go snapshots, and flag stale or failing sources in the menu bar. OpenCode Go shows 5-hour, weekly and monthly remaining percentages through the official `/inference/go/v1/usage` endpoint, reading credentials only in memory from `OPENCODE_API_KEY` or a temporary local `opencode serve` with a one-time random Basic Auth password; credentials are never printed or persisted. Remote AGY probing is opt-in and off by default: set `QUOTA_REMOTE_HOST` to an explicit SSH host alias before starting Hammerspoon to add the `Remote Host` source.
- **Orca bot switcher and shortcuts.** With Orca in front, `Cmd+1` through `Cmd+9` select the corresponding visible bot, and `Cmd+Opt+N` confirms and restarts the selected bot's Home chat through the Orca CLI. `Cmd+Ctrl` shortcuts expand or collapse (fold/unfold) the Bots or merged Workspaces/Threads sidebar section (`B`, `P`, `T`), expand or collapse (fold/unfold) the current bot chat (`E`), open a pending item (`O`), open the bot Home (`H`), or open bot settings (`,`). `Cmd+Ctrl+O` prioritizes active **Needs you** items across pages. Within the highest-priority group, it prefers Home chats, then follows display order. Selection and navigation verify focus, follow focus between an Item detail and the main chat composer, adapt to merged and flat sidebar trees, bound AX scans, and clean up temporary outputs after process exit. Other apps keep their own shortcuts.
- **Per-app input source.** When L2 focuses an app, WeChat, Lark and QQ keep their current input source. Other apps switch to English.
- **Keyboard cleaning.** Press `Tab + H + C` to lock the keyboard while you wipe the keys. Press `Esc + Space + Return` together to unlock, restore the Default Karabiner profile and reopen Mouseless.
- **Desktop helpers.** Toggle sleep prevention or the live keypress overlay, or copy the frontmost app’s name or bundle ID.
- **Watchers and sync.** `watchers.lua` reports display changes, warns about low battery and runs profile sync scripts. `dock.lua` reserves space for the Dock. `lark.lua` moves floating meeting windows to the next display.

## How Karabiner triggers Hammerspoon

- **Karabiner defines trigger keys.** The `Tab + W` window sublayer, application launch keys, and input-source keys live in L1. They send `hammerspoon://window?action=...`, `hammerspoon://app?name=...`, `hammerspoon://switch-to-english`, or `hammerspoon://switch-to-chinese`.
- **Hammerspoon executes actions.** `window.lua` calculates frames and displays; `input_source.lua` applies the input-source policy; `utils.lua` and feature modules expose the remaining URL events.
- **Tests run offline.** Lua tests mock Hammerspoon APIs such as `hs.screen`, `hs.window`, `hs.task`, `hs.timer`, `hs.canvas` and `hs.axuielement`; Python provider tests use local fixtures without invoking installed CLIs or SSH.

| Role | Responsibility | Location |
| --- | --- | --- |
| Karabiner-Elements + TypeScript DSL (L1) | Trigger keys, `Tab + W` window sublayer, input-source triggers | L1 archive; keeps only the calling contract |
| Hammerspoon (L2) | URL event dispatch, window engine, app and input routing, verification | [`hammerspoon/`](hammerspoon/) |
| Lua unit tests (L2) | Offline behavior checks against mocked Hammerspoon APIs | [`tests/`](tests/) |
| Verification script (L2) | Lua/Python syntax and tests, PNG checks, README refs, privacy scan | [`verify.sh`](verify.sh) |

### URL events

L2 registers **16 URL events**. The `window` event exposes **23 window actions**.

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

### Modules and shortcut data

L2 contains **14 Lua modules**, one Python provider helper, and two shortcut data files:

| Module | Responsibility |
| --- | --- |
| [`hammerspoon/init.lua`](hammerspoon/init.lua) | Entry point: disables window animation, enables `hs.ipc`, watches Lua files for reload, loads all modules, and installs Spoons when `SpoonInstall` is available (missing `SpoonInstall` is skipped safely) |
| [`hammerspoon/window.lua`](hammerspoon/window.lua) | Window geometry engine, 23 actions, multi-display routing, pointer centering, and URL bindings |
| [`hammerspoon/input_source.lua`](hammerspoon/input_source.lua) | Per-app policy (`KEEP_INPUT_SOURCE_BUNDLE_IDS`), switching between ABC (`com.apple.keylayout.ABC`) and WeType, and a Right Control event to refresh input focus |
| [`hammerspoon/utils.lua`](hammerspoon/utils.lua) | Clipboard helpers, keypress overlay, sleep assertion toggle, and shared URL bindings |
| [`hammerspoon/cheatsheet.lua`](hammerspoon/cheatsheet.lua) | Searchable shortcut chooser. Reads optional sources from `configdir/sources/` (`karabiner.json`, `rex-guide.md`, `neovim-keymaps.lua`) and keeps built-in macOS, Karabiner, Vimium, Neovim, Orca and app shortcuts with frontmost-app guards for Orca actions |
| [`hammerspoon/app_shortcuts.lua`](hammerspoon/app_shortcuts.lua) | Frontmost-app menu shortcut chooser with AppleScript fallback and optional JSON/CSV shortcut sets from `configdir/shortcuts/` |
| [`hammerspoon/dock.lua`](hammerspoon/dock.lua) | Reserves a left inset on each display and tracks maximized window IDs during Dock changes. Skips nonstandard, hidden, minimized and fullscreen windows without storing layouts |
| [`hammerspoon/keyboard_cleaner.lua`](hammerspoon/keyboard_cleaner.lua) | Blocks typing, modifiers and media keys until the three-key unlock. Keeps a recovery marker until the Default Karabiner profile and Mouseless are restored |
| [`hammerspoon/lark.lua`](hammerspoon/lark.lua) | Moves Lark Meetings floating windows to the next display |
| [`hammerspoon/orca_bots.lua`](hammerspoon/orca_bots.lua) | Enables `Command+1`–`9` bot switching and `Cmd+Opt+N` confirmed new-chat restart only while Orca is frontmost, with AXPress and pointer-click fallback, Maccy panel suppression, bounded Bot list scans, and Item/chat focus confirmation |
| [`hammerspoon/orca_keys.lua`](hammerspoon/orca_keys.lua) | Registers `Cmd+Ctrl` sidebar expand/collapse, chat fold/unfold, Item, Home and settings shortcuts, resolves merged/flat sidebar shells, focuses Item details and the main chat composer with deadline-bounded AX scans, and runs Orca CLI item queries with redacted errors and temp-file cleanup |
| [`hammerspoon/watchers.lua`](hammerspoon/watchers.lua) | Screen and battery watchers plus asynchronous profile sync scripts (`HAMMERSPOON_SYNC_DIR`, default `configdir/sync`) with coalescing and timeout cleanup |
| [`hammerspoon/quota_menubar.lua`](hammerspoon/quota_menubar.lua) | Menu bar quota summary with fixed AGY account slots, per-account cached snapshots, OpenCode Go 5-hour/weekly/monthly summaries and cache, Gemini-only AGY summaries and alerts, opt-in remote probing, retry backoff, stale-data handling, scheduled refresh, and public quota links |
| [`hammerspoon/quota_tasks.lua`](hammerspoon/quota_tasks.lua) | `hs.task` runner for `quota_provider.py` with per-source deadlines (including OpenCode Go), cancellation, and native callback cleanup |
| [`hammerspoon/quota_provider.py`](hammerspoon/quota_provider.py) | One-shot provider for the Codex app-server, local AGY JSON commands and OpenCode Go usage API (credentials read in memory only, redirects rejected), plus opt-in remote AGY over SSH when `QUOTA_REMOTE_HOST` is set; emits normalized windows, generic account aliases and error codes only |
| [`hammerspoon/shortcuts/chrome.json`](hammerspoon/shortcuts/chrome.json) | Generic Chrome shortcut catalogue used by `app_shortcuts.lua` |
| [`hammerspoon/shortcuts/obsidian.json`](hammerspoon/shortcuts/obsidian.json) | Generic Obsidian shortcut catalogue used by `app_shortcuts.lua` |

## Offline tests and verification

The archive ships **7 Lua test files** with a mocked Hammerspoon runtime and **1 Python provider test module** with 24 offline `unittest` cases. Lua tests run with plain `lua`; Python provider tests use local fixture processes and temporary directories without invoking installed CLIs or SSH. Neither requires the Hammerspoon app or any private paths:

| Test file | Cases | Coverage |
| --- | --- | --- |
| [`tests/test_window.lua`](tests/test_window.lua) | 7 named cases | Half/third cycling, portrait side-toggle, usable-frame centering, physical display ordering, direct display jumps, Lark floating window cycling, keypress canvas placement |
| [`tests/test_dock.lua`](tests/test_dock.lua) | 23 named cases | Dock show/hide insets across displays, negative display origins, display unplug migration, repeated notifications, width changes, AX fallback, error isolation, timers |
| [`tests/test_cheatsheet.lua`](tests/test_cheatsheet.lua) | 11 named cases | Source parsing, escaped pipes, aliases, legacy-entry exclusion, missing sources, action dispatch, Orca catalog and frontmost guards |
| [`tests/test_orca_bots.lua`](tests/test_orca_bots.lua) | 99 named cases | Frontmost and Maccy panel gating, row reordering, AXPress, pointer fallback, pre-delivery occlusion/focus and down-post checks, shared write deadline and final tree membership checks, new-chat confirmation and CLI validation, bounded Bot scans, cross-line redaction and deadline limits, Item/chat focus hooks |
| [`tests/test_orca_keys.lua`](tests/test_orca_keys.lua) | 156 named cases | Shared Orca guard, merged and legacy sidebar sections, Bot chat expand/collapse, Item lookup and pagination, Bot Home/settings navigation, flat and right-sidebar shells, Item/chat focus verification and async focus retry cancelled on navigation or manual focus changes, row-reuse and deadline prechecks, cross-list/ownership fail-closed checks, AX deadlines, CLI env isolation, cross-line redaction and non-blocking cleanup after process exit |
| [`tests/test_task_lifecycle.lua`](tests/test_task_lifecycle.lua) | 8 named cases | Watcher/task coalescing, sync directory env handling, timeout cleanup, reload safety, keyboard-cleaner recovery, Orca hotkey lifecycle |
| [`tests/test_quota_menubar.lua`](tests/test_quota_menubar.lua) | 1 end-to-end scenario | Fixed AGY account slots, per-account and OpenCode Go snapshots and caches, Gemini-only AGY summaries and alerts, OpenCode Go degradation and hold, retry backoff, stale fallback, task deadlines, reload cleanup, GC |
| [`tests/test_quota_provider.py`](tests/test_quota_provider.py) | 24 named cases | Codex app-server stdio/RPC, AGY JSON parsing, alias redaction, opt-in SSH errors, OpenCode Go parsing/schema, local Basic Auth, redirect rejection, redacted usage errors, unknown identity rejection, fractional reset timestamps, process-group reaping, cancellation |

That is **304 named Lua cases plus 1 end-to-end Lua scenario = 305 Lua checks**, and **24 Python provider cases = 329 passing checks** in total. `verify.sh` runs `luac -p` on every Lua module and test, checks Python syntax and runs the Python provider tests, runs all 7 Lua test files, checks the 8 PNG assets (dimensions, chunk CRCs, no text metadata), resolves README image references, and runs a generic privacy scan over Lua, Python and documentation files with optional external denylist injection.

## Privacy and scope

The archive is self-contained and contains no credentials, API keys, tokens, private keys, absolute user paths, private repository names, internal hostnames, or personal email addresses. The default privacy scan checks absolute user-home paths, home-relative config/code paths, private key blocks, token-like secrets, email addresses, and IPv4 addresses. Project-specific denylist terms can be supplied at verification time through `L2_PRIVACY_DENYLIST` or `L2_PRIVACY_DENYLIST_FILE`; injected terms are never stored in this repository.

The quota modules use generic account aliases (`A1`, `B1`, `G1`), generic sample handles (`alpha`, `beta`, `gamma`), and a generic `Remote Host` label instead of personal account handles or host labels; the provider emits only normalized windows, aliases, and error codes. OpenCode Go credentials are read in memory from `OPENCODE_API_KEY` or a private temporary local server password and are never logged, persisted, or echoed in errors. The profile sync watcher uses a configurable directory instead of a fixed personal path. The cheatsheet reads optional sources from `configdir/sources/` and never loads executable configuration.

Retained real application and layout names in the working code, listed explicitly for review:

- **Input-source policy:** WeType (`com.tencent.inputmethod.wetype.pinyin`) as the Chinese source; WeChat, Lark, and QQ bundle IDs as chat apps that keep the current source.
- **Feature integrations:** Lark Meetings (`Lark Meetings`), Orca (`com.stablyai.orca`) with its bundled CLI, Maccy (`org.p0deje.Maccy`), Karabiner-Elements CLI, and Mouseless (`net.sonuscape.mouseless`).
- **Shortcut catalogues and built-in cheatsheet:** Chrome and Obsidian JSON sets; built-in entries for Neovim, Vimium, Typeless, Maccy, WeType, Karabiner, Mouseless, and macOS.
- **Window test fixtures:** sample display rectangles (`1728 × 1117`, `2560 × 1440`, and portrait `1440 × 2560`) used only as synthetic geometry, not device identifiers.

## Quick start and verification

Copy the contents of [`hammerspoon/`](hammerspoon/) into your Hammerspoon configuration directory (the directory exposed as `hs.configdir`), then reload Hammerspoon. On load, `init.lua` disables window animation, enables `hs.ipc`, starts the Lua path watcher, loads all modules, and enables display/system sleep assertions through `utils.init()`. Spoon installation is best-effort: when `SpoonInstall` is unavailable, startup continues and logs a skip message. Optional shortcut sources go in `configdir/sources/`, optional JSON/CSV shortcut sets in `configdir/shortcuts/`, and optional profile sync scripts in `configdir/sync/` or the directory named by `HAMMERSPOON_SYNC_DIR`. OpenCode Go quota probing works with `OPENCODE_API_KEY` or an installed `opencode` binary (`~/.local/bin/opencode` or `~/.opencode/bin/opencode`). Remote AGY quota probing is disabled by default; to enable it, set an SSH host alias in `QUOTA_REMOTE_HOST` before launching Hammerspoon (for example with `launchctl setenv QUOTA_REMOTE_HOST my-ssh-alias`), using non-interactive key authentication and verified host keys. `launchctl setenv` only affects newly launched processes, so fully quit and relaunch Hammerspoon after setting it; reloading the Lua configuration alone will not pick it up.

Run the test suite and full archive verification from this directory:

```bash
cd L2-hammerspoon
lua tests/test_window.lua
python3 -B tests/test_quota_provider.py
./verify.sh

# Optional external privacy denylist injection
L2_PRIVACY_DENYLIST="private-term" ./verify.sh
L2_PRIVACY_DENYLIST_FILE=/path/to/terms.txt ./verify.sh
```

`verify.sh` requires `lua`, `luac`, `bash`, and `python3`. It prints `PASS` / `FAIL` lines in English and exits non-zero if any Lua or Python syntax check, Lua or Python test case, PNG check, README reference check, or privacy check fails.

## File layout

```text
L2-hammerspoon/
├── README.md                          # English overview
├── README-zh.md                       # Chinese overview
├── verify.sh                          # Lua / Python / PNG / README / privacy verification
├── assets/
│   ├── README.md                      # all eight illustrations
│   ├── 01-cover.png                   # cover (Chinese)
│   ├── 01-cover-en.png                # cover (English)
│   ├── 02-shortcuts.png               # global and per-app shortcut lookup (Chinese)
│   ├── 02-shortcuts-en.png            # global and per-app shortcut lookup (English)
│   ├── 03-window-engine.png           # window engine and multi-display policy (Chinese)
│   ├── 03-window-engine-en.png        # window engine and multi-display policy (English)
│   ├── 04-utilities.png               # six desktop utilities (Chinese)
│   └── 04-utilities-en.png            # six desktop utilities (English)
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
│   ├── orca_bots.lua                  # Orca bot switching, new chat and focus hooks
│   ├── orca_keys.lua                  # Orca sidebar, item, Home and settings shortcuts
│   ├── watchers.lua                   # display, battery, and profile sync watchers
│   ├── quota_menubar.lua              # quota menu bar summary and account cache
│   ├── quota_tasks.lua                # quota provider task runner and deadlines
│   ├── quota_provider.py              # normalized Codex, AGY and OpenCode Go quota provider
│   └── shortcuts/
│       ├── chrome.json                # generic Chrome shortcut set
│       └── obsidian.json              # generic Obsidian shortcut set
└── tests/
    ├── test_cheatsheet.lua            # cheatsheet source and action tests
    ├── test_dock.lua                  # Dock transition tests
    ├── test_orca_bots.lua             # Orca bot switching and new-chat tests
    ├── test_orca_keys.lua             # Orca sidebar, item and focus tests
    ├── test_quota_menubar.lua         # quota end-to-end scenario
    ├── test_quota_provider.py         # offline Codex, AGY and OpenCode Go provider tests
    ├── test_task_lifecycle.lua        # watcher, cleaner, and hotkey lifecycle tests
    └── test_window.lua                # window geometry and display tests
```

[MIT license](../LICENSE)
