# L4 · Files, Configs & Git

[English](README.md) | [中文](README-zh.md)

[← Part 0 · The seven-layer map](../README.md)

L4 is the files, config and Git layer of the stack: **why Neovim (LazyVim) and Lazygit stay installed after most hands-on coding stopped**, **what the archived Neovim configuration actually contains**, and **how Lazygit's stock defaults handle daily Git operations**. This is a deliberately small, low-frequency, high-certainty layer. Most work now arrives as a finished result to accept, while documentation and configuration still need occasional precise edits and Git state still needs a reliable overview.

**Illustrated guide** · 01 Overview → 02 Neovim → 03 Lazygit → 04 Workflow

![Neovim and Lazygit in the post-coding stack: LazyVim configuration structure, Lazygit stock defaults and the lightweight workflow](assets/01-cover-en.png)

## 1. Why Neovim and Lazygit are still here

The working style changed more than the tool list. Code changes are mostly produced by agents now, and acceptance is based on the final result rather than reading every code diff by hand. Two older tools survived because they still do a narrow job with very high certainty:

- **Neovim (LazyVim) is occasional, not a daily driver.** It opens when a documentation or configuration edit needs exact text placement: a Markdown file with a Glow preview, a Lua keymap, a JSON lockfile, a TOML formatter setting or a YAML baseline. LazyVim keeps the editing vocabulary familiar without requiring a new editor setup.
- **Lazygit is still used every day for Git.** Staging, inspecting status, committing, amending, stashing, fetching, pulling, pushing, undoing and reading branch or commit history happen in one terminal view. It shows repository state directly and does not ask for memorized Git flags.
- **Low frequency, high certainty.** Neither tool tries to be the centre of the workflow. Both are local, deterministic, easy to leave, and useful precisely when an agent-produced result needs a small manual correction or a clear Git step.

The archived configuration is faithful to the live setup, with personal paths removed and comments translated to English. The exact inventory and counts are checked by [`verify.sh`](verify.sh).

## 2. Neovim and LazyVim configuration

![Neovim and LazyVim structure: 26 config files, 45 locked plugins, 18 extras, custom keymaps and Glow preview](assets/02-neovim-en.png)

The [`nvim/`](nvim/) directory mirrors the 26 files of the live Neovim configuration tree: one `init.lua`, one lockfile, one LazyVim extras file, formatter and Lua language-server settings, 6 config modules, 10 plugin spec files and 2 headless tests. Runtime data, downloaded plugins and `.DS_Store` are excluded.

### Verified configuration facts

| Item | Count | Detail |
| --- | --- | --- |
| Config files | 26 | Includes 19 Lua files, 3 JSON files, 1 TOML file, 1 retained starter `.gitignore`, and the retained LazyVim starter `README.md` and `LICENSE` |
| Locked plugins | 45 | Every entry in [`nvim/lazy-lock.json`](nvim/lazy-lock.json) pins a branch and a 40-character commit |
| LazyVim extras | 18 | 1 AI extra, 1 formatter extra, 14 language extras, 1 linting extra and 1 VS Code extra |
| Config modules | 6 | bootstrap, options, keymaps, autocmds, Rex navigation and VS Code keymaps under `nvim/lua/config/` |
| Plugin spec files | 10 | 9 active specs plus [`example.lua`](nvim/lua/plugins/example.lua), disabled by `if true then return {} end` |
| Global option overrides | 5 | PHP LSP, Python LSP, Python ruff, Rust diagnostics and ESLint auto-format |
| Custom ordinary-Neovim mappings | 5 | 1 Markdown preview toggle plus 4 generated Rex edge directions |
| VS Code branch mappings | 43 | Loaded only when `vim.g.vscode` is set, from [`vscode_keymaps.lua`](nvim/lua/config/vscode_keymaps.lua) |
| Headless tests | 2 | Full LazyVim setup test (manual only, unresolved exit-code anomaly) and a mocked Rex edge-navigation test (left/right directions only) |

### How startup is organized

| File | Role |
| --- | --- |
| [`nvim/init.lua`](nvim/init.lua) | Chooses the editor entry point: `config.vscode_keymaps` when `vim.g.vscode` is set, otherwise `config.lazy`. Sets `clipboard=unnamedplus` and switches back to the macOS ABC input source on `InsertLeave`, `BufCreate`, `BufEnter` and `BufLeave`. The live setup calls a hardcoded Homebrew `im-select` path; this archive resolves `im-select` from `PATH` and skips the autocmd when it is not installed. |
| [`nvim/lua/config/lazy.lua`](nvim/lua/config/lazy.lua) | Bootstraps `lazy.nvim`, imports `LazyVim/LazyVim` plus local `plugins`, keeps `lazy = false` and `version = false`, falls back to `tokyonight`, enables update checks without notifications, and disables the `gzip`, `tarPlugin`, `tohtml`, `tutor` and `zipPlugin` runtime plugins. |
| [`nvim/lua/config/options.lua`](nvim/lua/config/options.lua) | Five global LazyVim overrides: `lazyvim_php_lsp = "intelephense"`, `lazyvim_python_lsp = "pyright"`, `lazyvim_python_ruff = "ruff"`, `lazyvim_rust_diagnostics = "rust-analyzer"` and `lazyvim_eslint_auto_format = true`. |
| [`nvim/lua/config/autocmds.lua`](nvim/lua/config/autocmds.lua) | Empty placeholder; LazyVim's default autocmd groups remain active. |
| [`nvim/lua/config/keymaps.lua`](nvim/lua/config/keymaps.lua) | Adds `<leader>mp` to toggle a two-column Glow Markdown preview in a terminal split, reloads it on `BufWritePost` for `*.md`, and loads Rex edge navigation when `REX_SESSION` is non-empty. |
| [`nvim/lua/config/rex_navigation.lua`](nvim/lua/config/rex_navigation.lua) | Maps `<C-h>`, `<C-j>`, `<C-k>` and `<C-l>` to move between Neovim windows first; at a layout edge inside Rex it calls `rex focus -s "$REX_SESSION" left\|down\|up\|right` with a 2-second timeout. |
| [`nvim/lua/config/vscode_keymaps.lua`](nvim/lua/config/vscode_keymaps.lua) | 43 mappings for the VS Code extension branch: leader on `Space`, quick open, save, close, terminal, explorer, LSP format/symbol/rename/comment, diagnostics and change navigation, `lazygit-vscode.toggle` on `<leader>gg`, tabs, folding, split focus and clipboard. |
| [`nvim/lazyvim.json`](nvim/lazyvim.json) | Records 18 LazyVim extras (see the list below). |
| [`nvim/lazy-lock.json`](nvim/lazy-lock.json) | Locks 45 plugins, including LazyVim, `lazy.nvim`, `blink.cmp`, `blink-copilot`, `copilot.lua`, `conform.nvim`, `nvim-jdtls`, `mini.icons`, `nvim-lint`, `nvim-treesitter`, `vim-tmux-navigator` and `which-key.nvim`. |
| [`nvim/stylua.toml`](nvim/stylua.toml) | Lua formatter: Spaces, indent width 2, column width 120. |
| [`nvim/.neoconf.json`](nvim/.neoconf.json) | Enables `neodev` libraries and plugins plus the `lua_ls` `neoconf` plugin setting. |
| [`nvim/tests/rex-navigation.lua`](nvim/tests/rex-navigation.lua) | Headless test with a mocked `vim.system` and a synthetic test `REX_BIN_DIR`: loads `config.keymaps` in isolated Neovim and asserts via `maparg` that `<C-h>`, `<C-j>`, `<C-k>` and `<C-l>` carry the four active Rex directions, then checks internal split movement, left/right Rex edge calls and the outside-Rex no-op (the navigation calls cover only left and right, not up/down). |
| [`nvim/tests/rex-lazyvim.lua`](nvim/tests/rex-lazyvim.lua) | Full LazyVim startup check: asserts that `vim-tmux-navigator` is disabled inside Rex and that `<C-h>` keeps its Rex description. Kept as a manual test only (needs a full LazyVim runtime and `REX_SESSION`): in an offline temporary retest the assertions printed passed while `VimLeavePre` saw exit value 0, but the process intermittently exited 1; the cause is unknown and there is no evidence yet attributing it to a `VimLeavePre` event. The issue is unresolved and the test is not counted as a stable pass. |

### LazyVim extras (18)

- **AI:** `ai.copilot`
- **Formatting:** `formatting.prettier`
- **Languages (14):** `go`, `java`, `json`, `markdown`, `php`, `prisma`, `python`, `rust`, `sql`, `tailwind`, `toml`, `typescript`, `vue`, `yaml`
- **Linting:** `linting.eslint`
- **Editor:** `vscode`

### Plugin specs (10 files)

| Spec | What it customizes |
| --- | --- |
| [`blink.lua`](nvim/lua/plugins/blink.lua) | `blink.cmp` completion sources: `lsp`, `path`, `snippets`, `buffer`, `lazydev`; the `lazydev` provider has `score_offset = 100`. |
| [`conform.nvim.lua`](nvim/lua/plugins/conform.nvim.lua) | Format on save through `conform.nvim`: Rust uses `rustfmt`. |
| [`java.lua`](nvim/lua/plugins/java.lua) | `nvim-jdtls`: when the command starts with `java`, inserts `-Djava.awt.headless=true` to avoid the macOS "not responding" warning. |
| [`lsp.lua`](nvim/lua/plugins/lsp.lua) | `lua_ls` workspace settings with `checkThirdParty = false`; the live local annotation directory is omitted here and the archived `library` list is empty. |
| [`mason.nvim.lua`](nvim/lua/plugins/mason.nvim.lua) | Ensures 13 tools are installed: `stylua`, `shfmt`, `black`, `hadolint`, `goimports`, `gofumpt`, `gomodifytags`, `impl`, `delve`, `markdownlint-cli2`, `markdown-toc`, `phpcs` and `php-cs-fixer`. |
| [`mini.icons.lua`](nvim/lua/plugins/mini.icons.lua) | Custom glyphs for `.go-version` and `gotmpl`. |
| [`nvim-lint.lua`](nvim/lua/plugins/nvim-lint.lua) | Optional `nvim-lint` spec with an empty PHP linter table. |
| [`nvim-treesitter.lua`](nvim/lua/plugins/nvim-treesitter.lua) | Ensures 13 additional parsers: `php`, `dockerfile`, `go`, `gomod`, `gowork`, `gosum`, `json5`, `prisma`, `ninja`, `rst`, `rust`, `ron` and `java`. |
| [`tmux-navigator.lua`](nvim/lua/plugins/tmux-navigator.lua) | Adds `vim-tmux-navigator` with 5 keys outside Rex; returns `enabled = false` when `REX_SESSION` is non-empty, and sets `tmux_navigator_no_wrap = 1`. |
| [`example.lua`](nvim/lua/plugins/example.lua) | Disabled LazyVim starter example, kept as reference only. |

### Everyday Neovim mappings

| Mapping | Source | Action |
| --- | --- | --- |
| `<leader>mp` | [`keymaps.lua`](nvim/lua/config/keymaps.lua) | Toggle the Markdown Glow preview split; saving the buffer refreshes it. |
| `Ctrl+H` / `Ctrl+J` / `Ctrl+K` / `Ctrl+L` | [`rex_navigation.lua`](nvim/lua/config/rex_navigation.lua) | Move between Neovim splits first; at the outer edge, focus the adjacent Rex pane in that direction. Available only inside a Rex session. |
| `<leader>gg` / `<leader>gG` | LazyVim default | Open Lazygit at the Git root or current working directory when `lazygit` is on `PATH`. Not a custom mapping in this archive. |
| `<leader>gg` in VS Code branch | [`vscode_keymaps.lua`](nvim/lua/config/vscode_keymaps.lua) | Toggle the `lazygit-vscode` extension panel. |
| `Space` | leader key in both branches | Local mapping prefix; the VS Code branch sets both leader and local leader to `Space`. |

The leader key is `Space`; LazyVim's default mapping set is otherwise kept. The full 43-mapping VS Code table stays in [`vscode_keymaps.lua`](nvim/lua/config/vscode_keymaps.lua) instead of being duplicated here.

## 3. Lazygit configuration and key bindings

![Lazygit baseline and core key bindings: empty live config, stock adaptive theme, no custom commands, and daily keys](assets/03-lazygit-en.png)

The live Lazygit configuration is empty: the active `config.yml` is **0 bytes**, and the private configuration collection has no Lazygit directory. Lazygit therefore runs entirely on its built-in defaults, with **no custom theme** and **no custom commands**. The archived [`lazygit/config.yml`](lazygit/config.yml) is a sanitized baseline whose values all match the defaults printed by `lazygit -c` from the local Lazygit 0.66.2 installation; loading it changes nothing. Runtime files such as `state.yml` and cached pull-request metadata are excluded.

### Effective baseline

| Area | Archived baseline value |
| --- | --- |
| Theme | Adaptive `colorScheme: auto` with default blue, green, cyan and red accents; rounded borders; file tree, random tip and commit-length display enabled |
| Side panels | 5 panels: Status, Files, Branches, Commits, Stash; `sidePanelWidth: 0.3333` |
| Git behaviour | `autoFetch`, `autoRefresh`, `autoDetectExternalChanges` and `fetchAll` enabled; `signOff: false`; commit message wraps at 72 columns |
| Refresh | 10-second refresh, 60-second fetch and 2-second external-change check intervals |
| Custom commands | `customCommands: []` — 0 entries |
| Quit | `confirmOnQuit: false` |

### Core Lazygit keys (stock defaults)

| Context | Key | Action |
| --- | --- | --- |
| Global | `?` | Open the keybindings menu |
| Global | `q` / `Q` | Quit / quit without changing directory |
| Global | `Tab` / `Shift+Tab` | Next / previous side panel |
| Global | `1`–`5` | Jump to Status, Files, Branches, Commits, Stash |
| Global | `0` | Focus the main view |
| Global | `h` / `l` | Previous / next block |
| Global | `j` / `k` | Next / previous item |
| Global | `Enter` | Enter the selected item or confirm |
| Global | `P` / `p` | Push / pull |
| Files | `Space` | Stage or unstage the selected file |
| Files | `a` | Stage or unstage all files |
| Files | `d` | Open the discard options menu for selected files |
| Files | `d` → `x` | Discard all changes to the selected files (inside the discard menu) |
| Files | `c` / `C` / `A` | Commit / commit with editor / amend last commit |
| Files | `s` / `S` | Stash all changes / view stash options |
| Files | `f` / `r` | Fetch / refresh files |
| Local branches | `Space` | Check out the selected branch |
| Local branches | `c` / `r` / `R` | Checkout by name / rebase / rename branch |
| Local branches | `M` | Merge into the current branch |
| Local branches | `f` | Fast-forward the selected branch from its upstream |
| Local branches | `u` | View upstream options |
| Remotes | `f` | Fetch updates from the remote |
| Commits | `p` | Pick the selected commit (mid-rebase only) |
| Commits | `r` / `g` | Reword commit / view reset options |
| Commits | `i` / `C` / `V` | Start interactive rebase / copy cherry-pick / paste commits |
| Universal | `z` / `Z` | Undo / redo |
| Universal | `:` | Execute a shell command |
| Universal | `m` | View merge/rebase options |
| Universal | `W` | View diffing options |
| Universal | `@` | View command log options |
| Universal | `[` / `]` | Previous / next tab |
| Universal | `+` / `_` | Next / previous screen mode |

These keys are Lazygit defaults, not custom bindings. Because the live config does not override them, the same keys work on a fresh Lazygit install.

## 4. Workflow and layer handoffs

![Lightweight workflow from Rex to Neovim, Lazygit and local verification, plus handoffs to L1, L3 and L5](assets/04-workflow-en.png)

The loop is intentionally short and local:

1. **Open in Rex (L3).** Start in the project's Rex session. Neovim runs inside a Rex pane; `REX_SESSION` and `REX_BLOCK` are already present.
2. **Edit only what needs precision (L4).** Open a doc or config in Neovim. Use `<leader>mp` for a Markdown Glow preview; save to refresh it. `<C-h/j/k/l>` moves through Neovim splits and crosses to the adjacent Rex pane only at the edge.
3. **Handle Git in Lazygit (L4).** Open Lazygit from the terminal or with `<leader>gg` in Neovim. Review status, stage, commit, amend, stash, fetch, pull, push, undo or inspect commits from one screen.
4. **Verify locally.** Run [`./verify.sh`](verify.sh) before committing changes to this archive. It checks privacy first, then configuration syntax and facts, the headless Rex navigation test, the eight illustrations and both READMEs.

### Handoffs to other layers

| Layer | Connection to L4 |
| --- | --- |
| L1 · OS keymap and mouseless control | Supplies the physical habit of holding `Space` plus `HJKL` navigation conventions used by Neovim mappings and Lazygit panes. The `leader` key itself is defined by the editor (`vim.g.mapleader = " "` in `vscode_keymaps.lua` and LazyVim defaults), not by L1. L4 adds no keyboard firmware or OS remapping. |
| L2 · Hammerspoon desktop control hub | L2's optional Neovim shortcut source uses a legacy `keymap(...)` / `action('...')` parser and does not reliably extract the current mappings: it does not read `<leader>mp` (defined with `vim.keymap.set` and a function) and misreads the 34 table-form VS Code mappings as `v`. Treat the L2 link as best-effort until that parser is updated. |
| L3 · Rex terminal and remote sessions | Rex owns sessions and panes; Neovim runs inside them. [`rex_navigation.lua`](nvim/lua/config/rex_navigation.lua) forwards edge moves to `rex focus`, and `vim-tmux-navigator` is disabled inside Rex to avoid double handling of `Ctrl+H/J/K/L`. |
| L5 · Model routing | LazyVim's `ai.copilot` extra plus `blink-copilot` and `copilot.lua` in the lockfile provide optional Blink completion. No credentials, endpoints or routing tables are stored in L4; authentication stays outside the archive. |

L4 itself makes no model calls and stores no API configuration. It is the local editing and Git surface around work produced elsewhere.

### Using the archived configuration

Copy the directories into the standard configuration locations. On macOS, Lazygit reads `~/Library/Application Support/lazygit/config.yml`; on Linux it reads `${XDG_CONFIG_HOME:-$HOME/.config}/lazygit/config.yml`. The Neovim directory uses `${XDG_CONFIG_HOME:-$HOME/.config}/nvim/`. The install snippet below runs one combined preflight for both destinations and their parent directories before writing anything; it refuses existing paths, symlinks, non-directory or unwritable parents, fails fast on any error (`set -e`), and asks for a manual merge instead of overwriting.

```sh
(
  set -e

  refuse() {
    printf '%s\n' "$1" >&2
    exit 1
  }

  check_parent_writable() {
    check_path="$1"
    while [ ! -e "$check_path" ] && [ ! -L "$check_path" ]; do
      next_path=$(dirname "$check_path")
      if [ "$next_path" = "$check_path" ]; then
        break
      fi
      check_path="$next_path"
    done
    if [ -L "$check_path" ] || [ ! -d "$check_path" ] || [ ! -w "$check_path" ]; then
      return 1
    fi
    return 0
  }

  xdg_config="${XDG_CONFIG_HOME:-$HOME/.config}"
  nvim_dst="$xdg_config/nvim"
  if [ "$(uname -s)" = "Darwin" ]; then
    lazygit_dir="$HOME/Library/Application Support/lazygit"
  else
    lazygit_dir="${XDG_CONFIG_HOME:-$HOME/.config}/lazygit"
  fi
  lazygit_cfg="$lazygit_dir/config.yml"

  # Preflight both destinations and parent directories before any writes.
  if [ -e "$nvim_dst" ] || [ -L "$nvim_dst" ]; then
    refuse "Refusing to install: $nvim_dst already exists or is a symlink; merge manually."
  fi
  if [ -e "$xdg_config" ] || [ -L "$xdg_config" ]; then
    if [ -L "$xdg_config" ] || [ ! -d "$xdg_config" ] || [ ! -w "$xdg_config" ]; then
      refuse "Refusing to install: $xdg_config must be a writable real directory; merge manually."
    fi
  elif ! check_parent_writable "$xdg_config"; then
    refuse "Refusing to install: $xdg_config has no writable parent directory; merge manually."
  fi
  if [ -e "$lazygit_cfg" ] || [ -L "$lazygit_cfg" ]; then
    refuse "Refusing to install: $lazygit_cfg already exists or is a symlink; merge manually."
  fi
  if [ -e "$lazygit_dir" ] || [ -L "$lazygit_dir" ]; then
    if [ -L "$lazygit_dir" ] || [ ! -d "$lazygit_dir" ] || [ ! -w "$lazygit_dir" ]; then
      refuse "Refusing to install: $lazygit_dir must be a writable real directory; merge manually."
    fi
  elif ! check_parent_writable "$lazygit_dir"; then
    refuse "Refusing to install: $lazygit_dir has no writable parent directory; merge manually."
  fi

  # All preflight checks passed; writes fail fast because set -e is active.
  mkdir -p "$xdg_config"
  cp -R nvim "$nvim_dst"
  mkdir -p "$lazygit_dir"
  cp lazygit/config.yml "$lazygit_cfg"
)
```

The archived `lazygit/config.yml` is optional because it matches stock defaults; it is useful as documentation and as a starting point if defaults need to be recorded explicitly. `im-select` is optional: without it, Neovim simply skips the input-source autocmd.

## 5. Verification

[`verify.sh`](verify.sh) prints English `PASS` / `SKIP` / `FAIL` lines. The privacy scan runs first and checks both text contents and file names; violations report only a redacted file index, line number and category, never matched text, injected terms or filenames. Parse and IO failures also report only a category with line/item numbers. Python checks use explicit checks instead of `assert`, so they stay strict under `PYTHONOPTIMIZE=1`.

```bash
cd L4-neovim-lazygit
./verify.sh

# Repeat with optimised Python (no assert statements can be stripped)
PYTHONOPTIMIZE=1 ./verify.sh

# Optional external privacy denylist (never stored in the repository)
L4_PRIVACY_DENYLIST="private-term" ./verify.sh
L4_PRIVACY_DENYLIST_FILE=/path/to/terms.txt ./verify.sh

# Generic aliases are also accepted
DENYLIST="private-term" ./verify.sh
```

The script requires `bash`, `python3` 3.11 or newer (for `tomllib`), `luac` and `ruby` (for real YAML parsing and typed validation). Optional tools and manual checks produce explicit `SKIP` lines:

- `ruby` performs the real YAML parse and validates field types and ranges for `lazygit/config.yml`.
- `lazygit -c` only prints the default config and cannot validate a custom file (missing or malformed YAML can still exit 0), so the full interactive TUI startup check is a manual `SKIP` rather than a fake `PASS`.
- `nvim` runs the headless `rex-navigation.lua` test when available; it loads `config.keymaps` in isolation and asserts all four `<C-h>/<C-j>/<C-k>/<C-l>` mappings through `maparg`, then covers only the left and right navigation directions.
- `nvim/tests/rex-lazyvim.lua` is kept as a manual `SKIP`: it needs a full LazyVim runtime with installed plugins and `REX_SESSION`; in an offline temporary retest the assertions printed passed while `VimLeavePre` saw exit value 0, but the process intermittently exited 1 for an unknown reason not yet attributed to a `VimLeavePre` event. The issue is unresolved and the test is not counted as a stable pass.

What the script checks:

1. **Privacy boundary first:** scans every non-PNG text file's contents and relative path name for absolute user paths, home-relative config paths, private key blocks, token-like secrets, credential assignments (including short, spaced or multiline quoted JSON values), bearer tokens, email addresses and IPv4 addresses, plus any external denylist terms. It also recursively checks every JSON key for sensitive credential field names (`password`, `passwd`, `secret`, `token`, `api_key`, `apikey`, `private_key`, `access_key`, `client_secret`, `auth`, `credential` and related variants) and fails when the value is non-empty; JSON parsed values are also checked against denylist terms. Violations report only redacted file indexes, line numbers and categories such as `text file #N: credential field`; matched values, keys, injected terms and filenames are never echoed.
2. **Inventory:** exact 39-file layout: 26 Neovim files, 1 Lazygit baseline, 3 root documents or scripts and 9 asset files.
3. **JSON and TOML:** parses `lazyvim.json`, `lazy-lock.json`, `.neoconf.json` and `stylua.toml`, and confirms 45 locked plugins, 18 extras, 10 plugin specs, 6 config modules, 19 Lua files, 43 VS Code keymap entries, 5 global option overrides and 4 configured Rex directions; it rejects deleted options or keymaps, non-string `extras` entries and invalid lock keys without echoing keys or raw values. Real headless `maparg` assertions are covered in item 6.
4. **Lua and shell syntax:** `luac -p` on all 19 Lua files and `bash -n` on `verify.sh`.
5. **YAML and Lazygit:** parses `lazygit/config.yml` with a real YAML parser, validates field types and ranges (for example `gui.sidePanelWidth` must be numeric in `0.10`–`0.90`, booleans must be booleans and `gui.colorScheme` / `gui.border` must use allowed values), confirms 5 top-level keys and `customCommands: []`, and records the full TUI startup check as `SKIP` because `lazygit -c` does not validate the file. The archived validator intentionally uses a conservative subset for `gui.border` (`rounded`, `single`, `double`, `hidden`) and excludes the upstream-allowed `bold` value; adjust the validator if you choose `bold`.
6. **Neovim test:** runs `nvim/tests/rex-navigation.lua` headless when `nvim` is available; it loads `config.keymaps` in an isolated Neovim and asserts with `maparg` that all four `<C-h>/<C-j>/<C-k>/<C-l>` mappings exist (the navigation calls cover only left/right). `rex-lazyvim.lua` stays a manual `SKIP`: an offline retest saw `VimLeavePre` exit value 0 while the process intermittently exited 1 for an unknown reason not yet attributed to a `VimLeavePre` event.
7. **English-only text:** rejects CJK characters in code, configs, scripts, `README.md` and `assets/README.md`; only `README-zh.md` may contain Chinese.
8. **PNG assets:** exactly 8 files, each `1080 × 1440`, valid chunk CRCs, no `tEXt` / `iTXt` / `zTXt` metadata chunks, and strict `IEND` termination with no appended bytes or extra valid chunks.
9. **README references:** `README.md` references the 4 English PNGs, `README-zh.md` references the 4 Chinese PNGs, `assets/README.md` references all 8, and every relative link resolves.

## 6. Privacy, attribution and scope

This archive contains no credentials, API keys, tokens, private keys, absolute user paths, private repository names, internal hostnames, IP addresses, personal email addresses or personal handles. The eight PNGs also carry no text metadata chunks. The verification privacy scan checks file contents and relative filenames. Project-specific terms can be supplied at verification time through `L4_PRIVACY_DENYLIST` / `L4_PRIVACY_DENYLIST_FILE` or `DENYLIST` / `DENYLIST_FILE`; injected terms are never stored in this repository.

Sanitization and archive changes compared with the live setup:

- **Neovim entry:** the live `init.lua` hardcodes a Homebrew `im-select` path; the archived version resolves `im-select` from `PATH`, skips the autocmd if absent, and uses `vim.system(...):wait(200)` to switch to the ABC input source. It remains a personal automation, not a general input-method requirement.
- **Lua language server:** the live `lua_ls` annotation library points at a local Hammerspoon Spoon path; the archived `library` list is empty with a neutral comment.
- **Comments:** Chinese comments in `keymaps.lua`, `java.lua` and `vscode_keymaps.lua` were translated to English; mapping behavior is unchanged.
- **Test layout:** `tests/rex-navigation.lua` uses the archive path `nvim/lua/?.lua`, loads `config.keymaps` to assert all four `maparg` mappings, and its navigation calls cover only the left and right directions; its `/test/rex/bin` path is synthetic mock data, not a real installation path. `tests/rex-lazyvim.lua` remains manual and has an unresolved intermittent exit 1 (cause unknown, not yet attributed to a `VimLeavePre` event).
- **Lazygit:** the live config is empty, so only stock defaults are documented; runtime state and pull-request caches are excluded.
- **Omitted runtime files:** `.DS_Store`, downloaded plugins, plugin data, caches and session state are not included.
- **Retained upstream starter files:** [`nvim/README.md`](nvim/README.md) and [`nvim/LICENSE`](nvim/LICENSE) are kept from the LazyVim starter to preserve attribution.

### Upstream attribution and local changes

- **LazyVim starter and LazyVim:** the layout of `nvim/` and the bootstrap in [`nvim/lua/config/lazy.lua`](nvim/lua/config/lazy.lua) derive from the LazyVim starter template and LazyVim by Folke Lemaitre and contributors. The starter's Apache-2.0 license is retained at [`nvim/LICENSE`](nvim/LICENSE). Local changes add personal LazyVim overrides, plugin specs, the Glow preview toggle, Rex edge navigation, the VS Code keymap branch and headless tests. Archive changes translate comments to English and remove local paths.
- **lazy.nvim:** the bootstrap snippet follows the `folke/lazy.nvim` pattern; `lazy-lock.json` records the upstream plugins and commit pins used by the live setup.
- **Lazygit:** `lazygit/config.yml` and the documented key names refer to Lazygit by Jesse Duffield and contributors (MIT). The baseline contains only stock default values; no custom theme, custom command or personal repository list was added.
- **Other tools named in the documentation:** Neovim, Glow, `im-select`, Mason, Treesitter, blink.cmp, blink-copilot, copilot.lua, conform.nvim, nvim-jdtls, nvim-lspconfig, lua_ls, mini.icons, nvim-lint, vim-tmux-navigator, Rex, Hammerspoon, VS Code, Git, Lua, Python, JSON, TOML and YAML are referenced by name only. Nothing in this archive is affiliated with or endorsed by those projects.

## File layout

```text
L4-neovim-lazygit/
├── README.md                          # English overview
├── README-zh.md                       # Chinese overview
├── verify.sh                          # Privacy-first verification script
├── assets/
│   ├── README.md                      # all eight illustrations
│   ├── 01-cover.png                   # cover (Chinese)
│   ├── 01-cover-en.png                # cover (English)
│   ├── 02-neovim.png                  # Neovim / LazyVim structure (Chinese)
│   ├── 02-neovim-en.png               # Neovim / LazyVim structure (English)
│   ├── 03-lazygit.png                 # Lazygit baseline and keys (Chinese)
│   ├── 03-lazygit-en.png              # Lazygit baseline and keys (English)
│   ├── 04-workflow.png                # workflow and handoffs (Chinese)
│   └── 04-workflow-en.png             # workflow and handoffs (English)
├── lazygit/
│   └── config.yml                     # sanitized baseline matching stock defaults
└── nvim/
    ├── init.lua                       # entry point, clipboard, input source autocmd
    ├── lazyvim.json                   # 18 LazyVim extras
    ├── lazy-lock.json                 # 45 locked plugins
    ├── stylua.toml                    # Lua formatter settings
    ├── .neoconf.json                  # Lua language-server settings
    ├── LICENSE                        # retained LazyVim starter Apache-2.0 license
    ├── README.md                      # retained LazyVim starter readme
    ├── .gitignore                     # retained starter ignore rules
    ├── lua/
    │   ├── config/
    │   │   ├── autocmds.lua           # empty placeholder
    │   │   ├── keymaps.lua            # Glow preview toggle and Rex handoff
    │   │   ├── lazy.lua               # lazy.nvim bootstrap and LazyVim import
    │   │   ├── options.lua            # 5 global LazyVim overrides
    │   │   ├── rex_navigation.lua     # Ctrl+H/J/K/L edge navigation in Rex
    │   │   └── vscode_keymaps.lua     # 43 VS Code branch mappings
    │   └── plugins/                   # 10 plugin spec files (9 active + 1 disabled)
    └── tests/
        ├── rex-lazyvim.lua            # full LazyVim setup test (manual; exit-code anomaly unresolved)
        └── rex-navigation.lua         # mocked edge-navigation test (verify.sh)
```

[MIT license](../LICENSE)
