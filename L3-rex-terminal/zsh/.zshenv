# Minimal environment for every Zsh process, including non-interactive shells.
[ -f "$HOME/.cargo/env" ] && . "$HOME/.cargo/env"

export PATH="$HOME/.local/bin:$PATH"

# mise shims keep tool versions consistent for plain `zsh -c` commands;
# the interactive shell switches to `mise activate` at the end of .zshrc.
export PATH="$HOME/.local/share/mise/shims:$PATH"
