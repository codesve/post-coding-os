# Login shell setup kept small.
if [ -x /opt/homebrew/bin/brew ]; then
  eval "$(/opt/homebrew/bin/brew shellenv)"
fi

# mise shims for non-interactive login shells used by apps, agents and hooks.
# Interactive shells switch to `mise activate` in .zshrc.
export PATH="$HOME/.local/share/mise/shims:$PATH"
