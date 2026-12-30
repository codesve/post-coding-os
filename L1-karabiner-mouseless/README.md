# L1 · OS Keymap & Mouseless Control (Karabiner TS + Mouseless + Vimium C)

[English](README.md) | [中文](README-zh.md)

[← Part 0 · The seven-layer map](../README.md)

![Pre-AI keyboard habits I still use today](assets/01-cover-en.png)

None of this started as an AI-era invention. Remapping keys, holding `Tab` as an application and window sublayer, and using `Space` as a navigation and mouse layer are long-standing habits from before AI became part of my daily workflow. Back when most of the day went into writing code, the key layout came from Vim, split keyboards, and constantly moving between windows in a terminal.

Now I mostly talk with AI by voice, and I type less than I used to. I still use the same shortcuts every day to switch applications, manage windows, and operate terminals; my muscle memory predates voice input. L1 archives the older habits that are still in use, not a set of shortcuts invented for an AI workflow.

L1 covers five areas: **Tab app switching and window management**, **the Space navigation and mouse layer**, **the Vimium C browser layer**, **Mouseless as an escape hatch**, and **TypeScript engineering and verification**.

## Design principle: keep custom shortcuts in Karabiner where possible

- **Keep custom trigger keys in the Karabiner layer where possible.** `Tab` app switching/window management and the `Space` navigation and mouse layer live in the same TypeScript configuration, maintained through `createVariableKeySubLayers()` and `createSimultaneousLayer()`.
- **Hammerspoon is the action execution layer only.** Karabiner calls it through `hammerspoon://window?action=...` and `hammerspoon://app?name=...`. Window geometry, moving, multi-display policy, and tests belong to L2; shortcuts are not defined twice here.
- **Vimium C and Mouseless are browser and fallback supplements only.** Vimium C handles keyboard navigation inside web pages; Mouseless provides the screen grid when the Karabiner mouse layer cannot reach a surface or when temporary grid positioning is useful. Neither owns global custom shortcuts.

| Role | Responsibility | Location |
| --- | --- | --- |
| Karabiner-Elements + TypeScript DSL | Custom trigger keys, Space layer, `Tab + W` window layer | [`karabiner/`](karabiner/) |
| Hammerspoon (L2) | Executes window actions and receives URL-scheme calls | Only the calling contract lives here; implementation is in L2 |
| Vimium C | Browser keyboard navigation and exclusion rules | [`vimium-c/settings.json`](vimium-c/settings.json) |
| Mouseless | Screen grid and zero-mouse escape hatch | [`mouseless/config.yaml`](mouseless/config.yaml) |

## What L1 covers

### 1. Tab app switching and window management

`Tab` is a variable key whose meaning changes only while it is held: **a tap still sends `Tab`**, and holding it opens sublayers. The `karabiner/rules.ts` in this directory includes real application launchers, grouped app sublayers, site launchers, quit entries, input-source triggers, and the window management sublayer. Application launches use `hammerspoon://app?name=...`; `quit()` is a local AppleScript helper added in this directory. The real application and site lists are not duplicated in this README; see the privacy and scope note below.

Hold `Tab` and then `W` to enter the window management sublayer. Karabiner only defines the triggers; Hammerspoon executes every action:

| Keys | Action | Call |
| --- | --- | --- |
| `Tab + W + H` / `L` | Left half / right half | `hammerspoon://window?action=left-half` / `right-half` |
| `Tab + W + K` / `J` | Top half / bottom half | `top-half` / `bottom-half` |
| `Tab + W + Y` / `U` / `N` / `M` | Top-left / top-right / bottom-left / bottom-right corners | `top-left` / `top-right` / `bottom-left` / `bottom-right` |
| `Tab + W + F` | Maximize | `maximize` |
| `Tab + W + C` | Center | `center` |
| `Tab + W + R` | Restore | `restore` |
| `Tab + W + G` | Toggle fullscreen | `toggle-fullscreen` |
| `Tab + W + ,` | Toggle side layout | `side-toggle` |
| `Tab + W + .` / `/` | Next / previous display | `next-display` / `previous-display` |
| `Tab + W + I` / `O` / `P` | Switch to display 1 / 2 / 3 | `display-1` / `display-2` / `display-3` |
| `Tab + W + ←` / `→` | Narrower / wider | `narrower` / `wider` |
| `Tab + W + ↓` / `↑` | Taller / shorter | `taller` / `shorter` |

![Space navigation and mouse layer mappings](assets/02-space-layer-en.png)

### 2. Space navigation and mouse layer

Hold `Space` and press a layer key within the **300ms threshold** to enter the navigation and mouse layer; keep holding to use other keys in the same layer. Note that `simultaneous_options.to_after_key_up` clears the layer variable only when **all keys in the Space-plus-layer-key combination are released**. If one key is released first, the layer variable may remain active until the whole combination is released. `key_down_order: strict`, `key_up_order: strict_inverse`, and the 300ms threshold work together to avoid accidental triggers while typing quickly. The full mappings are in [`karabiner/rules.ts`](karabiner/rules.ts):

| Keys | Action | Notes |
| --- | --- | --- |
| `Space + H` / `J` / `K` / `L` | ← / ↓ / ↑ / → | Vim-style arrow keys |
| `Space + S` / `D` / `F` / `G` | Pointer left / up / down / right | Native Karabiner `mouse_key`; x/y count magnitude `768` |
| `Space + V` / `C` | Left click / right click | Native `pointing_button` |
| `Space + M` | Scroll up | `vertical_wheel` -64 |
| `Space + ,` | Scroll down | `vertical_wheel` +64 |
| `Space + .` | Scroll right | `horizontal_wheel` -64 |
| `Space + /` | Scroll left | `horizontal_wheel` +64 |
| `Space + U` / `P` | Line start / line end | `Cmd+←` / `Cmd+→` |
| `Space + I` / `O` | Page up / page down | `Page Up` / `Page Down` |
| `Space + B` / `W` | Word left / word right | `Option+←` / `Option+→` |
| `Space + Delete` | Forward delete | `delete_forward` |

Karabiner's `to.mouse_key` convention is positive `horizontal_wheel` = scroll left and negative = scroll right: `Space + .` sends `horizontal_wheel: -64` and scrolls right, while `Space + /` sends `horizontal_wheel: +64` and scrolls left, matching the actual rules in `rules.ts`.

`768` is the Karabiner `mouse_key.x` / `mouse_key.y` count parameter, not a speed unit, and it does not convert directly to a fixed pixel speed. The value was chosen to approximate the feel of Mouseless free mode's default rhythm (`base_move_speed: 5px/tick`). Actual cursor speed also depends on macOS pointer tracking speed and display scaling; tune it by feel.

![Window management and the L1-to-L2 handoff](assets/03-window-handoff-en.png)

### 3. Vimium C browser layer

The Vimium C file is a generic sample: [`vimium-c/settings.json`](vimium-c/settings.json). It keeps `vimSync: true`, `keyLayout: 2`, and `searchUrl`, with exclusion patterns on reserved `.test` placeholder domains (`mail.placeholder.test`, `docs.placeholder.test`) and a placeholder search URL, so it carries no real personal sites. It handles keyboard navigation inside the browser only and does not own system-level custom shortcuts.

### 4. Mouseless escape hatch

[`mouseless/config.yaml`](mouseless/config.yaml) is a generic sample aligned with the Mouseless 1.1.0 configuration format (`app_version: 1.1.0-preview.1`). It defines two subgrid layouts: `position_based_columns` uses `24×1` and `1×30` strip grids with a `10×3` subgrid (`subgrid_cols: 10`, `subgrid_rows: 3`), and `position_based_portrait` uses a `5×6` portrait grid with a `5×6` subgrid (`subgrid_cols: 5`, `subgrid_rows: 6`) for portrait displays. It also carries the standard U.S. `keyboard_layout.code_to_char` table, `monitor_assignment_mode: auto`, `base_move_speed: 5.0`, movement and wheel multipliers, `HJKL` movement, `Space` left click / `R` right click / `E` middle click, comma/period/slash scrolling, and the `OptionLeft tap` free mode. It contains no personal monitor assignments, excluded input devices, custom keyboard layout, or local paths; adjust it as needed.

Mouseless is the fallback: use it when the Karabiner mouse layer cannot reach a surface or when temporary grid positioning helps. It has an independent entry point (its own grid and free-mode keys) and is not only triggered from Karabiner. Global custom shortcuts are not duplicated there.

### 5. TypeScript engineering and verification

This is a buildable, lintable, and verifiable configuration, not a static snippet:

- `rules.ts` generates the committed [`karabiner/karabiner.json`](karabiner/karabiner.json) through the DSL in `utils.ts` (**the generated file is `karabiner.json`**). With the complete rules currently checked in, the selected **`Default` profile** generates **53 rules / 152 manipulators**; the non-selected `Clean` profile has **1 rule / 1 manipulator**. Counts follow the actual generated output.
- `verify.sh` first parses the JSON, rebuilds `rules.ts` into a temporary directory and compares the output byte-for-byte with the committed config, then runs `karabiner_cli --lint-complex-modifications` if the tool exists on this machine, then runs Python `unittest` checks for structure, behavior, and generic secret/path boundaries, and finally runs the `utils.ts` self-test with isolated inputs. That self-test exercises the DSL helpers (`createHyperKey()`, `createVariableKey()`, `createVariableKeySubLayers()`, `createSimultaneousLayer()`, `window()`, `app()`, `open()`, `quit()`, `hammerspoon()`); `rules.ts` also calls these helpers directly, and `createVariableKeySubLayer()` is exercised through `createVariableKeySubLayers()`.
- The root [`verify.sh`](verify.sh) additionally checks the Mouseless 1.1.0 YAML (app version, U.S. `code_to_char` table, column and portrait subgrids, key mappings), Vimium C JSON, all eight PNGs (four Chinese originals plus four English versions, `1080×1440`, no PNG text metadata chunks), that README image references resolve, and a generic privacy scan (default patterns plus any externally injected denylist terms).
- The tests deliberately do not assert specific application names, website lists, or exact rule/manipulator counts, so editing the real entries later does not cause false failures.

![TypeScript engineering and responsibility layers](assets/04-engineering-en.png)

## Source and improvements

The Karabiner configuration method in this directory is based on [mxstbr/karabiner](https://github.com/mxstbr/karabiner) (MIT License, original author Max Stoiber), specifically its TypeScript DSL and `rules.ts → karabiner.json` generation approach. MIT attribution and license notices are preserved. See [`karabiner/LICENSE.md`](karabiner/LICENSE.md) for the full upstream license and modification notes.

Improvements over the upstream approach:

1. **Generic sublayer abstractions.** Replaced the fixed Hyper sublayer pattern with generic variable-key sublayers (`createVariableKeySubLayers()`) and a simultaneous-key layer (`createSimultaneousLayer()`, 300ms threshold), so the `Tab` app/window sublayers and the `Space` navigation and mouse layer share one maintainable structure.
2. **Native Karabiner mouse control.** Added `Space + S/D/F/G` pointer movement, `Space + V/C` left/right clicks, and `Space + M , . /` scrolling. The `mouse_key` x/y count parameter is `768`, chosen for the feel of Mouseless free mode's default rhythm (`5px/tick`); it does not promise a fixed pixel speed.
3. **Unified Hammerspoon calls.** Upstream already provides `open()`, `window()`, and `app()`. This directory adds `quit()` (AppleScript) and `hammerspoon()` helpers, changes `window()` from the upstream Raycast URL scheme to `hammerspoon://window?action=...`, and routes `app()` launches through `hammerspoon://app?name=...`. Custom trigger keys remain in Karabiner where possible.
4. **Engineering verification.** Added `verify.sh` and tests for generation consistency, JSON parsing, optional `karabiner_cli` lint, mapping behavior, YAML/JSON parsing, image dimensions, and generic secret/path checks, plus `yarn verify` and the root `./verify.sh` entry point.

## Privacy and scope

This archive keeps the author's real application and website entries (along with input-source switching rules and terminal identifiers) inside `karabiner/rules.ts` as part of the working configuration. It does not include credentials, API keys, tokens, or personal filesystem paths. The verification suite therefore does **not** treat applications or websites as failures.

The default generic text scan checks absolute user-home paths, home-relative config/code paths, private key blocks, token-like secrets, email addresses, and IPv4 addresses. It does **not** include project-specific private repository names or internal hostnames by default; pass those terms externally through `L1_PRIVACY_DENYLIST` or `L1_PRIVACY_DENYLIST_FILE` at verification time. Injected terms are never stored in this repository.

## Handoff from L1 to L2

Window management shortcuts are defined in Karabiner, while Hammerspoon handles the underlying execution: L1 only translates `Tab + W + <key>` into `hammerspoon://window?action=...`. Input-source switching, application launch policy, window geometry, and Hammerspoon tests are covered in L2. The rules also call `hammerspoon://switch-to-english` and `hammerspoon://switch-to-chinese`; L1 keeps only the trigger definitions, and their execution stays in L2. Likewise, `hammerspoon://app?name=...` is just the entry contract agreed here.

## Quick start and verification

```bash
cd L1-karabiner-mouseless/karabiner
yarn install          # or npm install
yarn build            # generate karabiner.json from rules.ts
yarn verify           # JSON parse, temp rebuild comparison, optional lint, unittest, utils self-test

cd ..
./verify.sh           # also checks Mouseless 1.1.0 YAML (columns + portrait), Vimium C JSON, 8 PNGs, README image refs, generic privacy scan
```

- `karabiner/karabiner.json` is generated and committed. Edit `rules.ts` or `utils.ts` and run `yarn build`; do not hand-edit the JSON.
- If `karabiner_cli` is not installed, `yarn verify` prints `SKIP` for lint and still runs every other check. On macOS with Karabiner-Elements installed it automatically runs `--lint-complex-modifications`.
- The verification scripts do not reference any private Hammerspoon test paths.
- The Vimium C and Mouseless files are generic samples; adjust them for your own machine and browser.

## File layout

```text
L1-karabiner-mouseless/
├── README.md                          # English overview
├── README-zh.md                       # Chinese overview
├── verify.sh                          # full L1 verification: YAML / JSON / PNG / privacy
├── assets/
│   ├── README.md
│   ├── 01-cover.png                   # cover (Chinese)
│   ├── 01-cover-en.png                # cover (English)
│   ├── 02-space-layer.png             # Space navigation and mouse layer (Chinese)
│   ├── 02-space-layer-en.png          # Space navigation and mouse layer (English)
│   ├── 03-window-handoff.png          # window management and L1-to-L2 handoff (Chinese)
│   ├── 03-window-handoff-en.png       # window management and L1-to-L2 handoff (English)
│   ├── 04-engineering.png             # TypeScript engineering and responsibility layers (Chinese)
│   └── 04-engineering-en.png          # TypeScript engineering and responsibility layers (English)
├── karabiner/
│   ├── LICENSE.md                     # upstream MIT license and modification notes
│   ├── package.json
│   ├── yarn.lock
│   ├── types.ts                       # Karabiner JSON types
│   ├── utils.ts                       # DSL helpers and Hammerspoon URL schemes
│   ├── rules.ts                       # complete Karabiner rules (build entry point)
│   ├── karabiner.json                 # generated and committed by yarn build
│   ├── verify.sh                      # Karabiner rules verification
│   └── tests/
│       ├── test_rules.py              # structural, behavioral, generic privacy unittest
│       └── test_utils.ts              # helper self-test
├── mouseless/
│   └── config.yaml                    # generic Mouseless 1.1.0 sample with portrait grid
└── vimium-c/
    └── settings.json                  # generic Vimium C sample
```

**Archive status.** The L1 archive builds and verifies against the rules in this directory. Window management, app launch policy, and input-source switching execution continue in L2.
