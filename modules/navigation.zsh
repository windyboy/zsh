#!/usr/bin/env zsh
# =============================================================================
# Navigation Module
# =============================================================================

# Settings
setopt AUTO_CD AUTO_PUSHD PUSHD_IGNORE_DUPS CDABLE_VARS
setopt EXTENDED_GLOB NO_CASE_GLOB

# Aliases
alias -g ...='../..' ....='../../..' .....='../../../..'
alias -g G='| grep' L='| less' H='| head' T='| tail'

# Functions
mkcd() {
    [[ -n "$1" ]] || return 1
    mkdir -p "$1" && cd "$1"
}

up() {
    local levels="${1:-1}"
    local path=""
    for ((i=1; i<=levels; i++)); do path="../$path"; done
    cd "$path"
}

# Smart directory navigation (provides z and zi immediately in interactive shells;
# completion.zsh wires up z's compdef after compinit runs)
if [[ -o interactive ]] && (( $+commands[zoxide] )); then
    # Clear any legacy zinit `zi` alias before defining zoxide's `zi()` function
    [[ "${aliases[zi]:-}" == "zinit" ]] && unalias zi
    if _zoxide_init="$(zoxide init zsh 2>/dev/null)"; then
        eval "$_zoxide_init"
    fi
    unset _zoxide_init
fi

ZSH_MODULES_LOADED+=(navigation)
