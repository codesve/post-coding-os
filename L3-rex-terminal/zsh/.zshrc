# Minimal, fast-start Zsh template. No framework; optional tools load only
# when their binaries or plugin files are present on the machine.
typeset -U path fpath

if [ -x /opt/homebrew/bin/brew ]; then
  eval "$(/opt/homebrew/bin/brew shellenv)"
fi
BREW_PREFIX="$(brew --prefix 2>/dev/null || echo /opt/homebrew)"
export PATH="$BREW_PREFIX/bin:$PATH"
export PATH="$HOME/.local/bin:$PATH"

# Completion: resolve the Homebrew prefix once, then initialize completions.
if [ -d "$BREW_PREFIX/share/zsh-completions" ]; then
  FPATH="$BREW_PREFIX/share/zsh-completions:$FPATH"
fi
autoload -Uz compinit
compinit

# History: small, deduplicated, shared between panes.
HISTFILE="$HOME/.zhistory"
SAVEHIST=1000
HISTSIZE=999
setopt share_history
setopt hist_expire_dups_first
setopt hist_ignore_dups
setopt hist_verify

# Completion using arrow keys, based on history.
bindkey '^[[A' history-search-backward
bindkey '^[[B' history-search-forward

# Optional plugins installed through Homebrew or the system package manager.
for plugin in \
  "$BREW_PREFIX/share/zsh-autosuggestions/zsh-autosuggestions.zsh" \
  /usr/share/zsh-autosuggestions/zsh-autosuggestions.zsh; do
  if [ -f "$plugin" ]; then
    source "$plugin"
    break
  fi
done
for plugin in \
  "$BREW_PREFIX/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh" \
  /usr/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh; do
  if [ -f "$plugin" ]; then
    source "$plugin"
    break
  fi
done

# Eza aliases replace the default ls output when eza is installed.
if command -v eza >/dev/null 2>&1; then
  alias ls="eza --icons=always"
  alias l="eza -lh --icons=always"
  alias la="eza -lah --icons=always"
  alias ll="eza -lh --icons=always"
  alias lsa="eza -lah --icons=always"
fi

# Zoxide: smarter cd.
if command -v zoxide >/dev/null 2>&1; then
  eval "$(zoxide init zsh)"
fi

# Fzf: fuzzy finder key bindings and completion.
if command -v fzf >/dev/null 2>&1; then
  source <(fzf --zsh)
fi

# Bat: readable cat replacement.
if command -v bat >/dev/null 2>&1; then
  alias cat="bat"
fi

# Git shortcuts for familiar muscle memory.
alias gst="git status"
alias gd="git diff"
alias ga="git add"
alias gaa="git add --all"
alias gc="git commit"
alias gcm="git commit -m"
alias gp="git push"
alias gl="git pull"
alias gco="git checkout"
alias gb="git branch"

# Starship prompt.
if command -v starship >/dev/null 2>&1; then
  eval "$(starship init zsh)"
fi

# mise: Node and global CLIs. Activated last so its tools win over earlier
# PATH entries such as $HOME/.local/bin.
if command -v mise >/dev/null 2>&1; then
  eval "$(mise activate zsh)"
fi

# Rex's CLI must match the server that created this terminal.
if [ -n "${REX_BIN_DIR:-}" ]; then
  export PATH="$REX_BIN_DIR:$PATH"
fi
