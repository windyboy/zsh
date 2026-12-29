#!/usr/bin/env zsh
# =============================================================================
# Aliases Module
# =============================================================================

# System
# ls color flag differs by platform: BSD ls (macOS) colors with -G, while on
# GNU ls -G means --no-group (hides the group column) and color needs --color.
# Keep ls, cat, grep, find, cd, top, diff unshadowed so standard flag semantics
# never surprise scripts or muscle memory.
if [[ "$OSTYPE" == darwin* ]]; then
    alias ls='ls -G'
else
    alias ls='ls --color=auto'
fi

# File listing (enhanced with eza when installed)
if (( $+commands[eza] )); then
    alias l='eza'
    alias ll='eza -lh --git'
    alias la='eza -a'
    alias lla='eza -lah --git'
    alias lt='eza --tree --level=2'
else
    alias l='ls'
    alias ll='ls -lh'
    alias la='ls -A'
    alias lla='ls -lah'
fi

# File viewing (enhanced with bat/batcat when installed)
if (( $+commands[bat] )); then
    alias c='bat'
elif (( $+commands[batcat] )); then
    alias c='batcat'
else
    alias c='cat'
fi

alias grep='grep --color=auto'

# Development
alias g='git'
alias d='docker'
alias dc='docker-compose'

# Config
alias zconf='${EDITOR:-code} $ZSH_CONFIG_DIR'
# Re-read local feature toggles as well as the main configuration.
# Delegates to reload() so module tracking is reset identically.
alias zreload='reload'

ZSH_MODULES_LOADED+=(aliases)
