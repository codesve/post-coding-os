# L3 · Rex Terminal & Remote Sessions

[English](README.md) | [中文](README-zh.md)

[← Part 0 · The seven-layer map](../README.md)

L3 is the terminal layer of the stack: **why the daily driver moved from Kitty + Tmux to Rex**, **how sessions stay persistent across a local Mac and a `remote-host`**, and **how the phone app and a minimal Zsh setup keep long tasks within reach**. The `Ctrl+A` prefix and the long-standing tmux habits were not thrown away; the session layer underneath them changed.

**Illustrated guide** · 01 Overview → 02 Keymap migration → 03 Multi-host sessions → 04 Mobile + Zsh

![Rex terminal and remote sessions: tmux keymap migration, multi-host sessions, mobile handoff and minimal Zsh](assets/01-cover-en.png)

## 1. Why Kitty + Tmux gave way to Rex

The earlier setup was Kitty attached to tmux through a launch session, with `Ctrl+A` as the prefix. Splits, pane focus, resizing, a custom sortable session chooser, and TPM plugins such as resurrect and continuum lived in terminal configuration and shell scripts. It worked well on one machine, but the earlier stack paired Kitty as the terminal emulator with tmux's own client/server layers, and reaching the same work from another device meant adding another layer.

tmux itself already split its terminal UI (the attached tmux client) from the process that owns sessions (the tmux server); the earlier stack paired that client/server pair with Kitty as the terminal emulator. Rex keeps the client/server split but makes the client a native app: **Rex for Mac** renders terminals on the libghostty core and connects directly to a server, while **Rex Server** owns sessions, tabs, panes, screen state and scrollback. The Mac app runs a local server for local work; a server on another machine is reached by the same client, and also by Rex for iOS. Closing the app or losing a network connection does not stop the programs in those sessions.

The archived [`rex/init.lua`](rex/init.lua) keeps the `Ctrl+A` prefix and the daily navigation vocabulary in Lua. `rex config check` loads it as **59 bindings** and **10 custom actions**: five directory and rename helpers, four resize actions, and the copy-snapshot action. It is a working personal keymap, not a full tmux emulator.

### Keymap migration

![Kitty + Tmux and Rex side by side: the Ctrl+A prefix stays while Rex owns sessions, tabs and panes](assets/02-keymap-migration-en.png)

| Action | Kitty + Tmux habit | Rex binding in this archive |
| --- | --- | --- |
| New session | `Ctrl+A → N` | `Ctrl+A → N` (then `Ctrl+A → $` to rename) |
| Session picker | `Ctrl+A → s` / `S` / `Space` | `Ctrl+A → s` / `S` / `Space` |
| Next / previous session | `Ctrl+A → n` / `p` | `Ctrl+A → n` / `p` |
| New tab in current directory | `Ctrl+A → c` | `Ctrl+A → c` |
| Split right / down | `Ctrl+A → \|` or `%` / `Ctrl+A → -` or `"` | `Ctrl+A → \|` or `%` / `Ctrl+A → -` or `"` |
| Focus pane by direction | `Ctrl+A → arrow keys` | `Ctrl+A → arrow keys` (wraps at layout edges) |
| Focus pane from the shell | `Ctrl+H/J/K/L` | `Ctrl+H/J/K/L` (keys pass through to editors and TUIs) |
| Resize pane | `Ctrl+A → h/j/k/l`, `Ctrl+arrow keys` | `Ctrl+A → h/j/k/l`, `Ctrl+arrow keys` (5% steps) |
| Zoom / restore pane | `Ctrl+A → m` or `z` | `Ctrl+A → m` or `z` |
| Balance layout | `Ctrl+A → =` or `E` | `Ctrl+A → =` or `E` |
| Copy / paste / search | `Ctrl+A → [` / `]` / `/` | `Ctrl+A → [` / `]` / `/` |
| Rename session or tab from directory | `Ctrl+A → R` / `W` | `Ctrl+A → R` / `W` |
| Close pane / tab | `Ctrl+A → x → y` / `& → y` | `Ctrl+A → x → y` / `& → y` |
| Reload config / send clear | `Ctrl+A → r` / `Ctrl+A → Ctrl+L` | `Ctrl+A → r` / `Ctrl+A → Ctrl+L` |

What deliberately differs from tmux:

- `N` creates a new session and `$` renames it; there is no same-name reuse prompt. `S` opens the native session picker without the old `J/K` prefix-sorting scripts, and `Space` opens the picker rather than jumping to the last active session.
- `Ctrl+\` focuses the previous pane in layout order; it is not a full last-active pane history. `Ctrl+A → Ctrl+T` toggles the Rex sidebar, not a tmux status bar.
- Resizing moves a divider by **5% per press** and requires pressing the prefix again for another step; there is no tmux repeat-time. Splits do not auto-balance; use `Ctrl+A → =`.
- There is no TPM, resurrect, continuum or detach mapping. Closing a pane or tab asks for `y` and can be cancelled with Esc.
- `Ctrl+A → [` enters Rex's native copy mode in the same terminal. The older read-only snapshot viewer remains available from the command palette as **Open Copy Snapshot**, implemented by [`rex/copy_mode.lua`](rex/copy_mode.lua) and [`rex/copy_view.lua`](rex/copy_view.lua).
- `Ctrl+H/J/K/L` and `Ctrl+arrow keys` are passed through when the foreground process matches the pass-through application list (Neovim, `view`, fzf, agent CLIs, Python, Node) or when the alternate screen is active (and also if terminal-state inspection fails); otherwise, when the foreground shell handles them, they focus or resize panes.

### Archived Rex files

| File | Role |
| --- | --- |
| [`rex/init.lua`](rex/init.lua) | 59 key bindings and 10 custom actions; keeps the `Ctrl+A` prefix, directory-aware splits and rename helpers, and application-aware pass-through |
| [`rex/copy_mode.lua`](rex/copy_mode.lua) | Captures scrollback and opens a temporary read-only viewer in a floating Rex layer |
| [`rex/copy_view.lua`](rex/copy_view.lua) | Standalone Neovim viewer used by the copy snapshot; never loads editing plugins or writes a session |
| [`rex/themes/tokyo-night.conf`](rex/themes/tokyo-night.conf) | Tokyo Night palette for Rex |

To use the archived configuration, copy the contents of [`rex/`](rex/) into the Rex configuration directory, `${XDG_CONFIG_HOME:-$HOME/.config}/rex/` (that is, `$XDG_CONFIG_HOME/rex/` when `XDG_CONFIG_HOME` is set and non-empty, otherwise `$HOME/.config/rex/`). Check and reload it on the machine running the server; `rex config reload` is refused over a remote connection:

```sh
rex config check "${XDG_CONFIG_HOME:-$HOME/.config}/rex/init.lua"
rex config reload
```

In Rex for Mac, set **Settings → Terminal → Keyboard → Option Key** to `left_sends_alt` if you want the left Option key to act as Alt for terminal applications while the right Option key keeps macOS special characters. Font, theme import and sidebar layout are native app settings, not fields in `init.lua`.

## 2. Persistent sessions across machines

![Local Mac and remote-host Rex Server topology with persistent sessions, reconnect behavior and the generic remote-host Lua example](assets/03-multi-host-en.png)

A Rex client connects to one or more Rex Servers. The local Mac already has a local server; additional machines can run Rex Server on Linux, FreeBSD or Windows. On a remote Linux host, the server runs as a service and keeps running when no client is attached. Remote access is available over SSH or Tailscale; SSH is the recommended starting path because it identifies the caller through the existing SSH login and leaves only sshd listening on the network.

The session state belongs to the server, not to the app window:

- **Client disconnect:** closing the Mac app, losing Wi-Fi or locking the phone does not end the programs running on the server.
- **Reconnect from another client:** the same session, tabs, panes and scrollback appear again. Another Mac or Rex for iOS opens the existing session instead of starting over.
- **Server restart:** Rex restores sessions, tabs, panes and their labels with saved history. Programs that support the resume protocol or match a trusted resume rule restart; other programs return as a fresh shell in the working directory they were in.

The remote host declaration is provided as a **generic placeholder example**, not as an active configuration from a private setup:

```lua
rex.host{
  label = "remote-host",
  endpoints = { "ssh://remote-host" },
}
```

[`examples/remote-host.lua`](examples/remote-host.lua) contains this block and [`examples/README.md`](examples/README.md) walks through replacing `remote-host` with your own SSH alias. `remote-host` is a deliberate placeholder label; replace it and keep real hostnames, ports, user names, IP addresses and keys outside this repository. An SSH endpoint uses your normal SSH configuration and keys. From the CLI:

```sh
rex hosts add remote-host ssh://remote-host
rex hosts check remote-host
rex -S remote-host session ls
```

On a Linux host with systemd, `rex server install --label remote-host ssh://remote-host` can install the server remotely from the Mac after reviewing each command the tool prints. On the Mac app, add the same address with **Add Remote Host…**.

## 3. Phone handoff and a minimal Zsh

![Rex for iOS continues the same server session while a minimal four-file Zsh template keeps local shells fast to start](assets/04-mobile-zsh-en.png)

**Phone handoff.** Rex for iOS runs on iPhone and iPad and has no bundled server of its own. It connects to the servers you add, such as `remote-host` or a paired Mac. To pair, open **Settings → Server → Pair from Another Device** on the Mac and scan the QR code from the phone, or add `remote-host` under **Settings → Remote Hosts** on iOS. The iOS app manages its own SSH keys and trusted host keys. Because the session is already running on the server, picking it up on the phone shows the same tabs, panes and scrollback; a long build or agent task does not need to be restarted.

**Minimal Zsh template.** The [`zsh/`](zsh/) directory holds a portable, sanitized fast-start template distilled from the working setup, not a byte-for-byte copy of a machine-specific file. It uses no plugin framework: it deduplicates `path` and `fpath`, resolves the Homebrew prefix once, initializes completions, keeps a small shared history with arrow-key search, loads optional plugin files only when present, guards optional CLI integrations, and initializes Starship and mise near the end. The Rex CLI `REX_BIN_DIR` entry is preserved last so the CLI matches the server that created the terminal.

| File | Role |
| --- | --- |
| [`zsh/.zshenv`](zsh/.zshenv) | Minimal environment for all Zsh processes: Cargo environment when present, local binaries and mise shims |
| [`zsh/.zprofile`](zsh/.zprofile) | Login-shell Homebrew environment and mise shims for apps, agents and hooks |
| [`zsh/.zshrc`](zsh/.zshrc) | Interactive shell: completion, history, optional plugins, `eza` / `zoxide` / `fzf` / `bat` / Git aliases, Starship, mise and Rex PATH |
| [`zsh/starship.toml`](zsh/starship.toml) | Plain prompt showing directory, Git branch and status, language versions and command duration |

Copy the files after reviewing any existing shell configuration on the target machine:

```sh
cp zsh/.zshenv zsh/.zprofile "$HOME/"
cp zsh/.zshrc "$HOME/.zshrc"
mkdir -p "$HOME/.config" && cp zsh/starship.toml "$HOME/.config/starship.toml"
```

## Verification

[`verify.sh`](verify.sh) prints English `PASS` / `SKIP` / `FAIL` lines and covers configuration syntax, the eight PNG assets, README references and a privacy boundary scan.

```bash
cd L3-rex-terminal
./verify.sh

# Optional external privacy denylist injection (never stored in the repo)
L3_PRIVACY_DENYLIST="private-term" ./verify.sh
L3_PRIVACY_DENYLIST_FILE=/path/to/terms.txt ./verify.sh
```

The script requires `bash`, `python3` 3.11 or newer (for `tomllib`), `zsh` and `luac`. It runs `rex config check` when `rex` is available and skips that check with `SKIP` otherwise. PNG checks verify the exact 8-file set, `1080 × 1440` dimensions, chunk CRC integrity and the absence of `tEXt` / `iTXt` / `zTXt` metadata chunks. README checks confirm that `README.md` references the four `-en.png` files, `README-zh.md` references the four Chinese `.png` files, `assets/README.md` lists all eight, and relative links resolve. The privacy scan checks absolute user paths, home-relative config paths, private key blocks, token-like values, credential assignments, bearer tokens, email addresses and IPv4 addresses; injected denylist terms are matched case-insensitively and are never echoed in output.

## Privacy and scope

This archive contains no credentials, API keys, tokens, private keys, absolute user paths, private repository names, internal hostnames, IP addresses, personal email addresses or personal handles. `remote-host` is a generic placeholder, and no real SSH aliases, ports or private key paths are included. Project-specific denylist terms can be supplied at verification time through `L3_PRIVACY_DENYLIST` or `L3_PRIVACY_DENYLIST_FILE`; injected terms are never stored in this repository.

Retained generic tool and product names in the archive and documentation, listed explicitly for review: **Rex**, **Rex for iOS**, **Kitty**, **libghostty**, **Tmux**, **Zsh**, **Bash**, **Neovim**, **Vim**, **Starship**, **Homebrew**, **mise**, **Cargo**, **eza**, **zoxide**, **fzf**, **bat**, **Git**, **Python**, **Node**, **SSH**, **Tailscale**, **Linux**, **FreeBSD**, **Windows**, **systemd**, and **macOS**. In `rex/init.lua` and `rex/copy_mode.lua`, `com.superlogical.terminal` and `com.superlogical.terminal.shell` are Rex's own terminal block flavor identifiers; `/usr/bin/pbcopy` in `rex/copy_view.lua:27` is a local macOS clipboard helper. None of these are account identifiers. `rex/init.lua` also matches the foreground process names `claude`, `codex`, `agy`, `antigravity` and `gemini` for key pass-through.

The `zsh/` directory is a portable template rather than a raw copy of a personal shell file: unrelated toolchains, machine-specific paths and local hooks were removed, and optional integrations are guarded by command checks. The `examples/` directory is explicitly a generic placeholder example and does not by itself configure a working remote machine.

## File layout

```text
L3-rex-terminal/
├── README.md                          # English overview
├── README-zh.md                       # Chinese overview
├── verify.sh                          # Config / PNG / README / privacy verification
├── assets/
│   ├── README.md                      # all eight illustrations
│   ├── 01-cover.png                   # cover (Chinese)
│   ├── 01-cover-en.png                # cover (English)
│   ├── 02-keymap-migration.png        # keymap migration (Chinese)
│   ├── 02-keymap-migration-en.png     # keymap migration (English)
│   ├── 03-multi-host.png              # multi-host sessions (Chinese)
│   ├── 03-multi-host-en.png           # multi-host sessions (English)
│   ├── 04-mobile-zsh.png              # mobile handoff and Zsh (Chinese)
│   └── 04-mobile-zsh-en.png           # mobile handoff and Zsh (English)
├── rex/
│   ├── init.lua                       # 59 bindings, 10 custom actions
│   ├── copy_mode.lua                  # scrollback snapshot opener
│   ├── copy_view.lua                  # standalone read-only viewer
│   └── themes/
│       └── tokyo-night.conf           # Tokyo Night palette
├── zsh/
│   ├── .zshenv                        # minimal environment and mise shims
│   ├── .zprofile                      # login-shell environment
│   ├── .zshrc                         # fast-start interactive shell template
│   └── starship.toml                  # minimal prompt
└── examples/
    ├── README.md                      # placeholder usage and security notes
    └── remote-host.lua                # generic rex.host declaration
```

[MIT license](../LICENSE)
