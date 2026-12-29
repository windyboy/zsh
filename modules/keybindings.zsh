#!/usr/bin/env zsh
# =============================================================================
# Keybindings Module
# =============================================================================

# Use emacs mode by default
bindkey -e

# Basic bindings
if (( ${+widgets[history-substring-search-up]} && ${+widgets[history-substring-search-down]} )); then
    bindkey '^[[A' history-substring-search-up
    bindkey '^[[B' history-substring-search-down
else
    bindkey '^[[A' up-line-or-history
    bindkey '^[[B' down-line-or-history
fi
# Terminals commonly send either DEL (^?) or BS (^H) for Backspace.  Bind
# both explicitly so a fresh Linux/SSH session does not depend on its tty
# erase setting or terminal profile.
bindkey '^?' backward-delete-char
bindkey '^H' backward-delete-char
bindkey '^[[3~' delete-char
# Tab (^I) and Shift+Tab (^[[Z) are managed exclusively by modules/completion.zsh
# so fzf-tab's completion widget wrapper is never overwritten here.

# Quick edit shortcut (Alt+E) — uses $EDITOR, falling back to VS Code
bindkey -s '\ee' '${EDITOR:-code} .\n'

# -------------------- Interactive Search (fzf & Atuin) --------------------
# Load fzf key-bindings ONLY (Ctrl+T, Alt+C, Ctrl+R) — never its completion.zsh,
# which rebinds ^I and would overwrite fzf-tab.
_zsh_load_fzf_keybindings() {
    (( $+commands[fzf] )) || return 0

    local _fzf_script=""
    local _kb_start='### key-bindings.zsh ###'
    local _kb_end='### end: key-bindings.zsh ###'
    local _comp_start='### completion.zsh ###'
    if _fzf_script="$(fzf --zsh 2>/dev/null)"; then
        if [[ "$_fzf_script" == *"$_kb_start"* && "$_fzf_script" == *"$_kb_end"* ]]; then
            _fzf_script="${_fzf_script#*"$_kb_start"}"
            _fzf_script="${_fzf_script%%"$_kb_end"*}"
            eval "$_fzf_script"
            return 0
        elif [[ "$_fzf_script" == *"$_comp_start"* ]]; then
            _fzf_script="${_fzf_script%%"$_comp_start"*}"
            eval "$_fzf_script"
            return 0
        fi
        # Unrecognized `fzf --zsh` format: refuse to eval raw output that may
        # include completion.zsh and overwrite ^I; try standalone files instead.
    fi

    # Fallback for older fzf (< 0.48) or unrecognized `fzf --zsh` output
    local _kb_file
    for _kb_file in \
        /usr/share/fzf/key-bindings.zsh \
        /usr/share/doc/fzf/examples/key-bindings.zsh \
        /opt/homebrew/opt/fzf/shell/key-bindings.zsh \
        /usr/local/opt/fzf/shell/key-bindings.zsh; do
        if [[ -r "$_kb_file" ]]; then
            source "$_kb_file"
            return 0
        fi
    done
    return 0
}

# Load Atuin after fzf so Atuin owns Ctrl+R when installed, while preserving
# Up/Down arrow history-substring-search (--disable-up-arrow) and falling back
# to fzf's Ctrl+R when Atuin is absent.
_zsh_load_atuin() {
    (( $+commands[atuin] )) || return 0

    local _atuin_init=""
    if _atuin_init="$(atuin init zsh --disable-up-arrow 2>/dev/null)"; then
        eval "$_atuin_init"
        # Prevent repeated reloads from duplicating "atuin" in autosuggest strategies.
        if (( ${+ZSH_AUTOSUGGEST_STRATEGY} )); then
            ZSH_AUTOSUGGEST_STRATEGY=(${(u)ZSH_AUTOSUGGEST_STRATEGY})
        fi
    fi
}

if [[ -o interactive ]]; then
    _zsh_load_fzf_keybindings
    _zsh_load_atuin
fi

ZSH_MODULES_LOADED+=(keybindings)
