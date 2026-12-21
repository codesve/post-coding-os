# L4 illustrations

The four illustrations follow the same order in the [English guide](../README.md) and the [Chinese guide](../README-zh.md). Each PNG is **1080 × 1440**. English filenames end in `-en.png`; Chinese filenames have no language suffix.

| Figure | English | Chinese | What to look for |
| --- | --- | --- | --- |
| 01 · Cover | [`01-cover-en.png`](01-cover-en.png) | [`01-cover.png`](01-cover.png) | Neovim (LazyVim) kept for occasional docs and config edits, Lazygit used daily for Git, and the low-frequency, high-certainty workflow |
| 02 · Neovim | [`02-neovim-en.png`](02-neovim-en.png) | [`02-neovim.png`](02-neovim.png) | The 26-file LazyVim tree, 45 locked plugins, 18 extras, 10 plugin specs, 6 config modules, the Glow preview toggle and Rex edge navigation |
| 03 · Lazygit | [`03-lazygit-en.png`](03-lazygit-en.png) | [`03-lazygit.png`](03-lazygit.png) | Empty live config (0 bytes), stock adaptive theme, rounded borders, 0 custom commands, the 5 panels and core default key bindings |
| 04 · Workflow | [`04-workflow-en.png`](04-workflow-en.png) | [`04-workflow.png`](04-workflow.png) | The four-step local loop (Rex → Neovim → Lazygit → verify), handoffs to L1, L2, L3 and L5, and the privacy-first verification checks (contents and filenames scanned, redacted errors, typed YAML) |

All eight images share the dark grid visual system, blue / cyan / orange accents, consistent layout margins and safe text spacing. They contain no account names, private paths, internal hostnames, IP addresses, keys, device identifiers, external links or QR codes. [`verify.sh`](../verify.sh) checks the filenames, dimensions, chunk CRCs, absence of PNG text metadata, strict IEND termination and links in all three READMEs. The counts shown on the images match the archive: 26 Neovim files (19 Lua), 45 locked plugins, 18 LazyVim extras, 10 plugin specs, 6 config modules, 43 VS Code keymaps, 4 configured Rex directions, 1 Glow toggle and 0 Lazygit custom commands.
