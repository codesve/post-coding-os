# L3 illustrations

The four illustrations follow the same order in the [English guide](../README.md) and the [Chinese guide](../README-zh.md). Each PNG is **1080 × 1440**. English filenames end in `-en.png`; Chinese filenames have no language suffix.

| Figure | English | Chinese | What to look for |
| --- | --- | --- | --- |
| 01 · Cover | [`01-cover-en.png`](01-cover-en.png) | [`01-cover.png`](01-cover.png) | The three pillars: tmux keymap migration, multi-host remote sessions, and mobile handoff with minimal Zsh |
| 02 · Keymap migration | [`02-keymap-migration-en.png`](02-keymap-migration-en.png) | [`02-keymap-migration.png`](02-keymap-migration.png) | Kitty + Tmux → Rex comparison, the retained `Ctrl+A` prefix, the archived `rex/init.lua` with 59 Lua bindings and 10 custom actions, and the everyday mapping table |
| 03 · Multi-host sessions | [`03-multi-host-en.png`](03-multi-host-en.png) | [`03-multi-host.png`](03-multi-host.png) | Local Mac and `remote-host` Rex Server topology, SSH / Tailscale transport, disconnect and restart behavior, and the generic `rex.host` example |
| 04 · Mobile handoff + Zsh | [`04-mobile-zsh-en.png`](04-mobile-zsh-en.png) | [`04-mobile-zsh.png`](04-mobile-zsh.png) | Rex for iOS continuing the same server session, the four-file minimal Zsh template, and the verification footnote |

All eight images share the same layout conventions and safe text margins. They contain no account names, private paths, internal hostnames, IP addresses, keys, device identifiers, external links or QR codes; `remote-host` is shown only as a generic placeholder label. [`verify.sh`](../verify.sh) checks the filenames, dimensions, chunk CRCs, absence of PNG text metadata and links in all three READMEs. The footer counts match the archive: `rex/init.lua` loads as 59 bindings and 10 custom actions, and `zsh/` contains 4 files.
