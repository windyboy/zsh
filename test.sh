#!/usr/bin/env bash
# =============================================================================
# Simplified ZSH Test Suite
# =============================================================================
# shellcheck disable=SC2016,SC2030,SC2088  # Literal shell snippets and subshell fixtures are intentional.

# Shared logging
color_red()    { echo -e "\033[31m$*\033[0m"; }
color_green()  { echo -e "\033[32m$*\033[0m"; }
color_yellow() { echo -e "\033[33m$*\033[0m"; }

log_test() { echo -n "Testing $1... "; }
log_pass() { color_green "PASSED"; }
# Print the reason: a bare "FAILED" hides which assertion fired.
log_fail() { color_red "FAILED: $*"; exit 1; }

# 1. Syntax Check
test_syntax() {
    log_test "Syntax"
    # Check each file individually: `zsh -n a b` only parses `a` (b becomes a
    # positional parameter), so a single multi-file call silently skips files.
    local f
    for f in zshrc zshenv; do
        zsh -n "$f" || log_fail "$f"
    done
    [[ -d modules && -d themes ]] || log_fail "module or theme directory missing"

    local zsh_files
    zsh_files="$(find modules themes -type f -name '*.zsh' -print)" || log_fail "could not list Zsh files"
    while IFS= read -r f; do
        [[ -n "$f" ]] || continue
        zsh -n "$f" || log_fail "$f"
    done <<< "$zsh_files"
    for f in install.sh test.sh update.sh; do
        bash -n "$f" || log_fail "$f"
    done
    log_pass
}

# 2. Variable Check
test_vars() {
    log_test "Core Variables"
    zsh -c '
        source ./zshenv
        [[ -n "$ZSH_CONFIG_DIR" ]] || exit 1
        [[ -n "$ZINIT_HOME" ]] || exit 1
    ' || log_fail "Core variables"
    log_pass
}

test_startup_timing() {
    log_test "Startup timing"
    env HOME=/tmp/zsh-config-test-home PATH=/usr/bin:/bin ZSH_CONFIG_DIR="$PWD" zsh -dfc '
        export ZSH_ENV_LOADED=1 ZSH_STARTUP_START=1
        source ./zshenv
        export -p | grep -q "ZSH_ENV_LOADED" && exit 1

        export ZSH_ENV_LOADED=1 ZSH_STARTUP_START=1
        # A bun-less HOME (like CI runners) must not leak a non-zero status
        # out of zshrc — the last statement must stay status-neutral.
        source ./zshrc >/dev/null 2>&1 || exit 1
        export -p | grep -q "ZSH_STARTUP_START" && exit 1
        (( ${ZSH_STARTUP_TIME%.*} >= 0 && ${ZSH_STARTUP_TIME%.*} < 60 ))
    ' || log_fail "stale startup timestamp"
    log_pass
}

test_per_host_config() {
    log_test "Per-host config"
    # Use a synthetic hostname that can never match a real machine, so the test
    # never overwrites or deletes a real env/local/hosts/<host>.env file
    # (the old code resolved the real host and clobbered it — W1N-221).
    local host="zsh-perhost-test" host_dir
    host_dir="$PWD/env/local/hosts"
    mkdir -p "$host_dir"
    printf 'export ZSH_TEST_PERHOST=1\n' > "$host_dir/$host.env"
    local loaded
    loaded="$(HOST="$host" ZSH_CONFIG_DIR="$PWD" ZDOTDIR="$PWD" zsh -dfc '
        export ZSH_ENV_LOADED=1 ZSH_STARTUP_START=1
        source ./zshrc >/dev/null 2>&1
        print -r -- "${ZSH_TEST_PERHOST:-0}"
    ')"
    rm -f "$host_dir/$host.env"
    [[ "$loaded" == "1" ]] || log_fail "per-host env not loaded from env/local/hosts/$host.env"
    log_pass
}

test_posh_theme_precedence() {
    log_test "Posh theme precedence"
    # W1N-224: a ZSH_POSH_THEME pinned in env/local files is re-exported on
    # every reload, so it must NOT outrank the persisted posh_theme choice —
    # otherwise the theme can never be switched at runtime. ZSH_DISABLE_POSH
    # keeps the loader on the fallback prompt path (no oh-my-posh needed).
    local tmp out
    tmp="$(mktemp -d)"
    mkdir -p "$tmp/home/.poshthemes"
    printf '{"version":2,"final_space":true,"blocks":[{"type":"prompt","alignment":"left","segments":[{"type":"path","style":"powerline","powerline_symbol":"\\uE0B0","foreground":"#100e23","background":"#91ddff","properties":{"style":"full"}}]}]}\n' \
        > "$tmp/home/.poshthemes/prefchoice.omp.json"
    cp "$tmp/home/.poshthemes/prefchoice.omp.json" "$tmp/home/.poshthemes/envdefault.omp.json"

    # Saved preference wins over a pinned ZSH_POSH_THEME.
    printf 'prefchoice\n' > "$tmp/pref"
    out="$(POSH_THEME_PREF_FILE="$tmp/pref" ZSH_POSH_THEME=envdefault zsh -dfc '
        ZSH_DISABLE_POSH=1 ZSH_CONFIG_DIR="$PWD"
        source ./themes/prompt.zsh >/dev/null 2>&1
        print -r -- "$(_posh_saved_theme)"
    ')"
    [[ "$out" == "prefchoice.omp.json" ]] || log_fail "saved preference must outrank a pinned ZSH_POSH_THEME"

    # Without a preference file, ZSH_POSH_THEME still applies.
    out="$(POSH_THEME_PREF_FILE="$tmp/absent" ZSH_POSH_THEME=envdefault zsh -dfc '
        ZSH_DISABLE_POSH=1 ZSH_CONFIG_DIR="$PWD"
        source ./themes/prompt.zsh >/dev/null 2>&1
        print -r -- "$(_posh_saved_theme)"
    ')"
    [[ "$out" == "envdefault.omp.json" ]] || log_fail "ZSH_POSH_THEME must apply when no preference is saved"

    # posh_theme persists the base name and syncs the session variable.
    out="$(HOME="$tmp/home" POSH_THEME_PREF_FILE="$tmp/pref2" ZSH_POSH_THEME=envdefault zsh -dfc '
        ZSH_DISABLE_POSH=1 ZSH_CONFIG_DIR="$PWD"
        source ./themes/prompt.zsh >/dev/null 2>&1
        posh_theme prefchoice >/dev/null 2>&1
        print -r -- "$ZSH_POSH_THEME"
    ')"
    [[ "$out" == "prefchoice" ]] || log_fail "posh_theme must sync ZSH_POSH_THEME"
    [[ "$(head -n1 "$tmp/pref2")" == "prefchoice" ]] || log_fail "posh_theme must persist the base name"

    rm -rf "$tmp"
    log_pass
}

test_prompt_spacing() {
    log_test "Prompt spacing"
    # Oh My Posh rebuilds PROMPT from a precmd hook. Exercise the real hook
    # ordering with a deterministic renderer so cleanup cannot accidentally
    # run before the final prompt value exists.
    local tmp prompt_rc
    tmp="$(mktemp -d)"
    mkdir -p "$tmp/bin" "$tmp/home"
    printf '%s\n' \
        '#!/usr/bin/env bash' \
        "printf '%s\\n' '_omp_precmd() { PROMPT=\"rendered \"; }' 'add-zsh-hook precmd _omp_precmd'" \
        > "$tmp/bin/oh-my-posh"
    chmod +x "$tmp/bin/oh-my-posh"

    PATH="$tmp/bin:/usr/bin:/bin" \
        HOME="$tmp/home" \
        ZSH_CONFIG_DIR="$PWD" \
        ZSH_CACHE_DIR="$tmp/cache" \
        POSH_THEME_PREF_FILE="$tmp/theme-preference" \
        ZSH_ENABLE_POSH=1 \
        zsh -dfc '
        source ./themes/prompt.zsh >/dev/null 2>&1
        local hook
        for hook in $precmd_functions; do
            "$hook"
        done
        [[ "$PROMPT" != *[[:space:]] ]]
    '
    prompt_rc=$?
    rm -rf "$tmp"
    [[ $prompt_rc -eq 0 ]] || log_fail "rendered prompt ends with extra whitespace"
    log_pass
}

# 3. Module Check
test_modules() {
    log_test "Modules"
    # zshrc's module_list is the authoritative registry; verify both directions:
    # every listed module has a file, and every file in modules/ is listed.
    local names f base
    names="$(sed -n 's/.*module_list=(\([^)]*\)).*/\1/p' zshrc)"
    [[ -n "$names" ]] || log_fail "could not extract module_list from zshrc"
    # shellcheck disable=SC2086  # word splitting of the module names is intended
    for base in $names; do
        [[ -f "./modules/$base.zsh" ]] || log_fail "$base module missing"
    done
    for f in modules/*.zsh; do
        base="$(basename "$f" .zsh)"
        [[ " $names " == *" $base "* ]] || log_fail "$base.zsh exists but is not loaded by zshrc"
    done

    # safe_rm's ownership check relies on zstat's `uid` element; a previous
    # version used the nonexistent `+owner`, silently disabling the check.
    zsh -fc 'zmodload -F zsh/stat b:zstat 2>/dev/null; f="$(mktemp)"; [[ "$(zstat +uid -- "$f")" == "$EUID" ]]; rc=$?; rm -f "$f"; exit "$rc"' \
        || log_fail "zstat +uid does not report the caller EUID (safe_rm ownership check broken)"

    # completion.zsh must run compinit with -u: a promptable compinit blocks on
    # stdin at startup (invisibly, if silenced) and, on abort/EOF, unfunctions
    # compinit and compdef ("command not found: compinit").
    grep -q 'compinit -u -d' modules/completion.zsh \
        || log_fail "completion.zsh compinit must use -u (never prompt at startup)"

    # Backspace can arrive as either DEL (^?) or BS (^H), depending on the
    # terminal and SSH client. Both must delete the preceding character.
    # keybindings.zsh must also preserve an existing ^I (Tab) binding so it
    # never clobbers fzf-tab loaded earlier by completion.zsh.
    zsh -fc '
        typeset -a ZSH_MODULES_LOADED
        zle -N fzf-tab-complete
        bindkey -M emacs "^I" fzf-tab-complete
        source ./modules/keybindings.zsh
        [[ "$(bindkey -M emacs "^?")" == *"backward-delete-char" ]] || exit 1
        [[ "$(bindkey -M emacs "^H")" == *"backward-delete-char" ]] || exit 2
        [[ "$(bindkey -M emacs "^I")" == *"fzf-tab-complete" ]] || exit 3
    ' || log_fail "Keybinding contract (Backspace or Tab preservation)"

    # utils.zsh must not define fd(), fzf_widgets(), or removed unsafe helpers
    # (kill_by_name, tolower, rmempty).
    zsh -fc '
        ZSH_CONFIG_DIR="$PWD"
        typeset -a ZSH_MODULES_LOADED
        source ./modules/utils.zsh
        (( ! ${+functions[fd]} )) || exit 1
        (( ${+functions[fdir]} )) || exit 2
        (( ! ${+functions[fzf_widgets]} )) || exit 3
        (( ! ${+functions[kill_by_name]} )) || exit 4
        (( ! ${+functions[tolower]} )) || exit 5
        (( ! ${+functions[rmempty]} )) || exit 6
    ' || log_fail "utils.zsh conflict/cleanup checks (fd/fdir/fzf_widgets/removed helpers)"

    # backup() must preserve permissions, refuse to overwrite an existing
    # backup target, and propagate cp failures without printing success.
    local backup_tmp backup_rc
    backup_tmp="$(mktemp -d)"
    BACKUP_TMP="$backup_tmp" zsh -fc '
        ZSH_CONFIG_DIR="$PWD"
        typeset -a ZSH_MODULES_LOADED
        source ./modules/utils.zsh
        printf "secret\n" > "$BACKUP_TMP/data.conf"
        chmod 600 "$BACKUP_TMP/data.conf"

        # 1. Successful backup preserves mode 600
        out="$(backup "$BACKUP_TMP/data.conf")" || exit 1
        dest="${out#*Backed up: }"
        dest="${dest%$'\''\033'\''*}"
        [[ -f "$dest" ]] || exit 2
        perms="$(stat -c %a "$dest" 2>/dev/null || stat -f %Lp "$dest" 2>/dev/null)"
        [[ "$perms" == "600" ]] || exit 3

        # 2. Existing destination at same timestamp is refused (not overwritten)
        date() { echo "20261229_120000"; }
        printf "existing\n" > "$BACKUP_TMP/data.conf.backup.20261229_120000"
        if backup "$BACKUP_TMP/data.conf" >/dev/null 2>&1; then
            exit 4
        fi
        [[ "$(<"$BACKUP_TMP/data.conf.backup.20261229_120000")" == "existing" ]] || exit 5

        # 3. Failing cp returns non-zero and does not report success
        date() { echo "20261229_120001"; }
        cp() { return 1; }
        out="$(backup "$BACKUP_TMP/data.conf" 2>&1)" && exit 6
        [[ "$out" != *"Backed up:"* ]] || exit 7
    ' >/dev/null 2>&1
    backup_rc=$?
    rm -rf "$backup_tmp"
    [[ $backup_rc -eq 0 ]] || log_fail "backup() safety and error handling failed ($backup_rc)"

    # pcmd() & psfind(): argument validation, /proc argv fidelity, ps -ww fallback,
    # permission vs not-found error reporting, combined flags, and psfind auxww.
    local pcmd_rc
    zsh -fc '
        ZSH_CONFIG_DIR="$PWD"
        typeset -a ZSH_MODULES_LOADED
        source ./modules/utils.zsh

        # 1. Help exits 0 and prints usage
        out="$(pcmd --help)" || exit 1
        [[ "$out" == *"Usage: pcmd"* ]] || exit 2

        # 2. Invalid/missing arguments return non-zero (non-TTY does not launch fzf)
        pcmd </dev/null >/dev/null 2>&1 && exit 3
        pcmd abc >/dev/null 2>&1 && exit 4
        pcmd 0 >/dev/null 2>&1 && exit 5
        pcmd -1 >/dev/null 2>&1 && exit 6
        pcmd 1 2 >/dev/null 2>&1 && exit 7
        pcmd --unknown 1 >/dev/null 2>&1 && exit 8

        # 3. Live PID preserves exact argv boundaries on Linux /proc (including spaces & quotes)
        out="$(pcmd "$$")" || exit 9
        [[ "$out" == *"zsh"* ]] || exit 10
        if [[ -r "/proc/$$/cmdline" ]]; then
            [[ "$out" == *"'\''arg with spaces'\''"* ]] || exit 11
            out="$(pcmd -l "$$")" || exit 12
            local -a lines
            lines=("${(@f)out}")
            (( ${#lines} >= 5 )) || exit 13
            [[ "${lines[1]}" == *zsh && "${lines[2]}" == "-fc" ]] || exit 14
            [[ "${lines[-2]}" == "arg with spaces" && "${lines[-1]}" == "quote'\''val" ]] || exit 15
        fi

        # 4. Combined flags (-lp / -pl) parse cleanly and stay pipe-safe when stdout is not a TTY
        out="$(pcmd -lp "$$")" || exit 16
        [[ -n "$out" ]] || exit 17
        out="$(pcmd "$$" --lines --pager)" || exit 18
        [[ -n "$out" ]] || exit 19

        # 5. ps -ww fallback when /proc/<pid>/cmdline is absent, leading-dash safety
        local fallback_pid=42424242
        ps() {
            [[ "$*" == "-ww -p 42424242 -o args=" ]] || return 2
            print -r -- "-zsh --flag=value"
        }
        out="$(pcmd "$fallback_pid")" || exit 20
        [[ "$out" == "-zsh --flag=value" ]] || exit 21

        # 6. Distinguish permission denied vs process not found vs unreadable
        ps() { return 1; }
        kill() { print -r -- "kill 42424242 failed: operation not permitted" >&2; return 1; }
        err="$(pcmd "$fallback_pid" 2>&1)" && exit 22
        [[ "$err" == *"permission denied"* ]] || exit 23

        kill() { print -r -- "kill 42424242 failed: no such process" >&2; return 1; }
        err="$(pcmd "$fallback_pid" 2>&1)" && exit 24
        [[ "$err" == *"process not found"* ]] || exit 25

        kill() { return 0; }
        err="$(pcmd "$fallback_pid" 2>&1)" && exit 26
        [[ "$err" == *"unable to read command line"* ]] || exit 27

        # 7. psfind uses ps auxww and accepts patterns starting with a dash
        psfind --help >/dev/null || exit 28
        psfind >/dev/null 2>&1 && exit 29
        ps() {
            [[ "$*" == "auxww" ]] || return 2
            print -r -- "windy 123 0.0 0.1 java -Xmx4g -jar app.jar"
            print -r -- "windy 124 0.0 0.1 grep -i -- -Xmx4g"
        }
        out="$(psfind -Xmx4g)" || exit 30
        [[ "$out" == *"java -Xmx4g"* && "$out" != *"grep -i"* ]] || exit 31
        true
    ' _ "arg with spaces" "quote'val" >/dev/null 2>&1
    pcmd_rc=$?
    [[ $pcmd_rc -eq 0 ]] || log_fail "pcmd()/psfind() behavior and validation failed ($pcmd_rc)"

    # pcmd() interactive TTY paths: fzf picker (no PID) and -p/-lp pager flags.
    local pcmd_tty_tmp pcmd_tty_rc
    pcmd_tty_tmp="$(mktemp -d)"
    mkdir -p "$pcmd_tty_tmp/bin"
    cat > "$pcmd_tty_tmp/bin/fzf" <<'EOF'
#!/usr/bin/env sh
printf '%s\n' "$*" > "$PCMD_TTY_TMP/fzf.args"
cat > "$PCMD_TTY_TMP/fzf.in"
printf '  42424242 windy java -Xmx4g -jar demo.jar\n'
EOF
    cat > "$pcmd_tty_tmp/bin/less" <<'EOF'
#!/usr/bin/env sh
printf 'LESS[%s]:%s\n' "$*" "$(cat)"
EOF
    chmod +x "$pcmd_tty_tmp/bin/fzf" "$pcmd_tty_tmp/bin/less"
    cat > "$pcmd_tty_tmp/run.zsh" <<'EOF'
ZSH_CONFIG_DIR="$PCMD_REPO_DIR"
typeset -a ZSH_MODULES_LOADED
source "$PCMD_REPO_DIR/modules/utils.zsh"
ps() {
    case "$*" in
        "-ww -eo pid=,user=,args=")
            print -r -- "  42424242 windy java -Xmx4g -jar demo.jar"
            ;;
        "-ww -p 42424242 -o args=")
            print -r -- "java -Xmx4g -jar demo.jar"
            ;;
        *)
            return 2
            ;;
    esac
}
print -rn -- "PICK="
pcmd
pcmd -p 42424242
pcmd -lp 42424242
EOF
    PCMD_REPO_DIR="$PWD" PCMD_TTY_TMP="$pcmd_tty_tmp" PATH="$pcmd_tty_tmp/bin:$PATH" zsh -fc '
        zmodload zsh/zpty 2>/dev/null || exit 0
        zpty pcmd_tty zsh -f "$PCMD_TTY_TMP/run.zsh" || exit 1
        local out="" chunk=""
        while zpty -r pcmd_tty chunk; do out+="$chunk"; done
        zpty -d pcmd_tty
        out="${out//$'\''\r'\''/}"
        [[ "$out" == *"PICK=java -Xmx4g -jar demo.jar"* ]] || exit 2
        [[ "$out" == *"LESS[-SR]:java -Xmx4g -jar demo.jar"* ]] || exit 3
        [[ "$out" == *"LESS[-RFX]:java -Xmx4g -jar demo.jar"* ]] || exit 4
        [[ "$(<"$PCMD_TTY_TMP/fzf.args")" == *"--preview="* ]] || exit 5
        [[ "$(<"$PCMD_TTY_TMP/fzf.in")" == *"42424242"* ]] || exit 6
    ' >/dev/null 2>&1
    pcmd_tty_rc=$?
    rm -rf "$pcmd_tty_tmp"
    [[ $pcmd_tty_rc -eq 0 ]] || log_fail "pcmd() interactive fzf/pager TTY tests failed ($pcmd_tty_rc)"

    # Single-module reload must actually re-run idempotent modules (env) and
    # keep ZSH_MODULES_LOADED deduplicated across repeated reloads.
    local reload_tmp reload_rc
    reload_tmp="$(mktemp -d)"
    env -i PATH="$PATH" HOME="$reload_tmp" TERM=xterm-256color \
        XDG_CONFIG_HOME="$reload_tmp/.config" \
        XDG_CACHE_HOME="$reload_tmp/.cache" \
        XDG_DATA_HOME="$reload_tmp/.local/share" \
        ZDOTDIR="$PWD" ZSH_CONFIG_DIR="$PWD" ZSH_ENABLE_PLUGINS=0 ZSH_DISABLE_POSH=1 \
        zsh -fc '
            source ./zshenv
            source ./zshrc >/dev/null 2>&1
            unset PAGER
            reload --module env >/dev/null 2>&1 || exit 1
            [[ "${PAGER-unset}" == "less" ]] || exit 2

            local before=${#ZSH_MODULES_LOADED} i
            for i in {1..10}; do
                reload --module aliases >/dev/null 2>&1 || exit 3
            done
            [[ ${#ZSH_MODULES_LOADED} -eq $before ]] || exit 4
        ' >/dev/null 2>&1
    reload_rc=$?
    rm -rf "$reload_tmp"
    [[ $reload_rc -eq 0 ]] || log_fail "reload --module env or ZSH_MODULES_LOADED dedup failed ($reload_rc)"

    # Exercise the registry parser and zinit calls rather than matching source
    # comments. The mocked function records the exact synchronous call order.
    local plugin_tmp plugin_rc
    plugin_tmp="$(mktemp -d)"
    mkdir -p "$plugin_tmp/config/modules" "$plugin_tmp/config/plugins" "$plugin_tmp/cache"
    cat > "$plugin_tmp/config/modules/colors.zsh" <<'EOF'
color_red() { :; }
color_yellow() { [[ -n "${PLUGIN_HINT_LOG:-}" ]] && print -r -- "$*" >> "$PLUGIN_HINT_LOG"; return 0; }
color_green() { :; }
EOF
    cat > "$plugin_tmp/config/plugins/core.list" <<'EOF'
owner/first
OMZP::extract
owner/last
EOF
    PLUGIN_MODULE="$PWD/modules/plugins.zsh" PLUGIN_TMP="$plugin_tmp" zsh -fic '
        ZSH_CONFIG_DIR="$PLUGIN_TMP/config"
        ZSH_CACHE_DIR="$PLUGIN_TMP/cache"
        ZINIT_HOME="$PLUGIN_TMP/zinit"
        ZSH_ENABLE_PLUGINS=1
        typeset -ga ZSH_MODULES_LOADED=()
        zinit() { print -r -- "$*" >> "$PLUGIN_TMP/calls"; }
        source "$PLUGIN_MODULE" || exit 1
        [[ "$ZSH_PLUGIN_STATUS" == loaded ]] || exit 2
        plugin_load_fzf_tab || exit 3
        [[ "${(F)ZSH_PLUGIN_ERRORS}" == "" ]] || exit 4
    ' >/dev/null 2>&1
    plugin_rc=$?
    [[ $plugin_rc -eq 0 ]] || { rm -rf "$plugin_tmp"; log_fail "mocked plugin load failed ($plugin_rc)"; }
    cat > "$plugin_tmp/expected" <<'EOF'
ice lucid
light owner/first
ice lucid
snippet OMZP::extract
ice lucid
light owner/last
ice lucid
light Aloxaf/fzf-tab
EOF
    cmp -s "$plugin_tmp/expected" "$plugin_tmp/calls" \
        || { rm -rf "$plugin_tmp"; log_fail "plugin registry or fzf-tab load order is incorrect"; }
    [[ "$(sed '/^rebuild_completion()/,$d' modules/completion.zsh | grep -n 'compinit -[uC]' | tail -n1 | cut -d: -f1)" -lt \
       "$(sed '/^rebuild_completion()/,$d' modules/completion.zsh | grep -n 'plugin_load_fzf_tab' | tail -n1 | cut -d: -f1)" ]] \
        || { rm -rf "$plugin_tmp"; log_fail "fzf-tab loader must run after compinit"; }

    # A zinit failure is nonfatal to shell startup but must be visible through
    # the public degraded state and error list.
    PLUGIN_MODULE="$PWD/modules/plugins.zsh" PLUGIN_TMP="$plugin_tmp" zsh -fic '
        ZSH_CONFIG_DIR="$PLUGIN_TMP/config"
        ZSH_CACHE_DIR="$PLUGIN_TMP/cache"
        ZINIT_HOME="$PLUGIN_TMP/zinit"
        ZSH_ENABLE_PLUGINS=1
        typeset -ga ZSH_MODULES_LOADED=()
        zinit() { [[ "$1 $2" != "light owner/first" ]]; }
        source "$PLUGIN_MODULE" || exit 1
        [[ "$ZSH_PLUGIN_STATUS" == degraded && ${#ZSH_PLUGIN_ERRORS} -eq 1 ]]
    ' >/dev/null 2>&1 || { rm -rf "$plugin_tmp"; log_fail "plugin failure state is not exposed"; }

    printf 'not-a-plugin-spec\n' > "$plugin_tmp/config/plugins/core.list"
    PLUGIN_MODULE="$PWD/modules/plugins.zsh" PLUGIN_TMP="$plugin_tmp" zsh -fic '
        ZSH_CONFIG_DIR="$PLUGIN_TMP/config"
        ZSH_CACHE_DIR="$PLUGIN_TMP/cache"
        ZINIT_HOME="$PLUGIN_TMP/zinit"
        ZSH_ENABLE_PLUGINS=1
        typeset -ga ZSH_MODULES_LOADED=()
        zinit() { return 0; }
        source "$PLUGIN_MODULE" || exit 1
        [[ "$ZSH_PLUGIN_STATUS" == degraded && "$ZSH_PLUGIN_ERRORS[1]" == *"Invalid plugin registry entry"* ]]
    ' >/dev/null 2>&1 || { rm -rf "$plugin_tmp"; log_fail "invalid plugin registry entry was accepted"; }

    # local.zsh must not source registry plugin files directly — that double-
    # loads plugins also loaded by the registry (wrapped widgets, duplicated
    # hooks). fzf-tab also has a tracked load path and does not belong there.
    if [[ -f local.zsh ]]; then
        grep -qE 'fast-syntax-highlighting\.plugin\.zsh|zsh-autosuggestions\.plugin\.zsh|zsh-history-substring-search\.plugin\.zsh' local.zsh \
            && log_fail "local.zsh must not source registry plugins directly (double load)"
    fi

    # fast-syntax-highlighting must be the last owner/repo entry so it wraps
    # the widgets created by autosuggestions and history-substring-search.
    [[ "$(grep -vE '^[[:space:]]*(#|$)' plugins/core.list | grep -v '^OMZ' | tail -n1)" \
        == "zdharma-continuum/fast-syntax-highlighting" ]] \
        || log_fail "fast-syntax-highlighting must be the last owner/repo registry entry (must load last)"

    # With an unwritable cache, the shell-local fallback still limits the hint
    # to one display. Calling the production function twice exercises it.
    PLUGIN_MODULE="$PWD/modules/plugins.zsh" PLUGIN_TMP="$plugin_tmp" zsh -fic '
        ZSH_CONFIG_DIR="$PLUGIN_TMP/config"
        ZSH_CACHE_DIR=/proc/zsh-test-cache
        ZSH_ENABLE_PLUGINS=0
        typeset -ga ZSH_MODULES_LOADED=()
        PLUGIN_HINT_LOG="$PLUGIN_TMP/hints"
        source "$PLUGIN_MODULE" || exit 1
        plugins_load
        (( $(wc -l < "$PLUGIN_TMP/hints") == 1 ))
    ' >/dev/null 2>&1 || { rm -rf "$plugin_tmp"; log_fail "disabled plugin hint is not limited to once"; }
    rm -rf "$plugin_tmp"
    log_pass
}

test_cli_tools_integration() {
    log_test "CLI tools integration"
    local tmp bare_bin full_bin no_atuin_bin rc
    tmp="$(mktemp -d)"
    bare_bin="$tmp/bare-bin"
    full_bin="$tmp/full-bin"
    no_atuin_bin="$tmp/no-atuin-bin"
    mkdir -p "$bare_bin" "$full_bin" "$no_atuin_bin" "$tmp/home-bare" "$tmp/home-full" "$tmp/home-noatuin" "$tmp/home-plugins"

    # Build a minimal PATH containing only core POSIX utilities (no optional CLI tools)
    local cmd cmd_path
    for cmd in zsh sh bash env ls cat grep find sed awk tr wc cut head tail sort uniq stat date mkdir rm cp mv touch dirname basename readlink mktemp hostname printf ps; do
        cmd_path="$(command -v "$cmd" 2>/dev/null || true)"
        [[ -n "$cmd_path" ]] && ln -sf "$cmd_path" "$bare_bin/$cmd"
    done

    # Populate full_bin with core utils plus deterministic shims for the CLI tools
    cp -a "$bare_bin/." "$full_bin/"

    cat > "$full_bin/fd" <<'EOF'
#!/usr/bin/env sh
printf 'MOCK_FD:%s\n' "$*"
EOF
    cat > "$full_bin/rg" <<'EOF'
#!/usr/bin/env sh
printf 'MOCK_RG:%s\n' "$*"
EOF
    cat > "$full_bin/eza" <<'EOF'
#!/usr/bin/env sh
printf 'MOCK_EZA:%s\n' "$*"
EOF
    cat > "$full_bin/bat" <<'EOF'
#!/usr/bin/env sh
printf 'MOCK_BAT:%s\n' "$*"
EOF
    cat > "$full_bin/zoxide" <<'EOF'
#!/usr/bin/env sh
if [ "$1" = "init" ] && [ "$2" = "zsh" ]; then
cat <<'ZEOF'
__zoxide_hook() { :; }
typeset -ga chpwd_functions
chpwd_functions=("${(@)chpwd_functions:#__zoxide_hook}")
chpwd_functions+=(__zoxide_hook)
z() { print -r -- "MOCK_ZOXIDE_Z:$*"; }
zi() { print -r -- "MOCK_ZOXIDE_ZI:$*"; }
__zoxide_z_complete() { :; }
if (( ${+functions[compdef]} )); then
    compdef __zoxide_z_complete z
fi
ZEOF
fi
EOF
    cat > "$full_bin/fzf" <<'EOF'
#!/usr/bin/env sh
if [ "$1" = "--zsh" ]; then
cat <<'ZEOF'
### key-bindings.zsh ###
fzf-file-widget() { :; }
fzf-cd-widget() { :; }
fzf-history-widget() { :; }
zle -N fzf-file-widget
zle -N fzf-cd-widget
zle -N fzf-history-widget
bindkey -M emacs '^T' fzf-file-widget
bindkey -M emacs '\ec' fzf-cd-widget
bindkey -M emacs '^R' fzf-history-widget
### end: key-bindings.zsh ###
### completion.zsh ###
fzf-completion() { :; }
zle -N fzf-completion
bindkey '^I' fzf-completion
### end: completion.zsh ###
ZEOF
fi
EOF
    cat > "$full_bin/atuin" <<'EOF'
#!/usr/bin/env sh
if [ "$1" = "init" ] && [ "$2" = "zsh" ]; then
    for arg in "$@"; do
        [ "$arg" = "--disable-up-arrow" ] && disable_up=1
    done
    [ "${disable_up:-0}" = "1" ] || exit 1
cat <<'ZEOF'
autoload -Uz add-zsh-hook
_atuin_preexec() { :; }
_atuin_precmd() { :; }
_atuin_zshaddhistory() { :; }
add-zsh-hook preexec _atuin_preexec
add-zsh-hook precmd _atuin_precmd
add-zsh-hook zshaddhistory _atuin_zshaddhistory
if [ -n "${ZSH_AUTOSUGGEST_STRATEGY:-}" ]; then
    ZSH_AUTOSUGGEST_STRATEGY=("atuin" "${ZSH_AUTOSUGGEST_STRATEGY[@]}")
else
    ZSH_AUTOSUGGEST_STRATEGY=("atuin")
fi
_atuin_search() { :; }
zle -N atuin-search _atuin_search
bindkey -M emacs '^r' atuin-search
ZEOF
fi
EOF
    chmod +x "$full_bin/fd" "$full_bin/rg" "$full_bin/eza" "$full_bin/bat" "$full_bin/zoxide" "$full_bin/fzf" "$full_bin/atuin"

    cp -a "$full_bin/." "$no_atuin_bin/"
    rm -f "$no_atuin_bin/atuin"

    # 1. Clean startup when NONE of the optional tools are installed
    env -i PATH="$bare_bin" HOME="$tmp/home-bare" TERM=xterm-256color \
        XDG_CONFIG_HOME="$tmp/home-bare/.config" \
        XDG_CACHE_HOME="$tmp/home-bare/.cache" \
        XDG_DATA_HOME="$tmp/home-bare/.local/share" \
        ZDOTDIR="$PWD" ZSH_CONFIG_DIR="$PWD" ZSH_ENABLE_PLUGINS=0 ZSH_DISABLE_POSH=1 \
        "$bare_bin/zsh" -i -c '
            [[ "$(alias l)" == *"ls"* ]] || exit 1
            [[ "$(alias ll)" == *"ls -lh"* ]] || exit 2
            [[ "$(alias c)" == *"cat"* ]] || exit 3
            [[ -z "${FZF_DEFAULT_COMMAND:-}" ]] || exit 4
            [[ -z "${FZF_CTRL_T_OPTS:-}" ]] || exit 5
            [[ "$(bindkey "^I")" == *"complete-word" ]] || exit 6
            [[ "$(bindkey "^[[Z")" == *"reverse-menu-complete" ]] || exit 7
            (( ! ${+functions[fd]} )) || exit 8
            (( ${+functions[fdir]} )) || exit 9
        ' >/dev/null 2>&1
    rc=$?
    [[ $rc -eq 0 ]] || { rm -rf "$tmp"; log_fail "bare startup without optional tools failed ($rc)"; }

    # 2. All tools installed (plugins disabled): fd binary, z/zi + compdef,
    # Atuin Ctrl+R, fzf Ctrl+T/Alt+C, Tab preserved, eza/bat aliases,
    # FZF_* defaults, ff/fdir/grepc delegation, and idempotent reloads
    env -i PATH="$full_bin" HOME="$tmp/home-full" TERM=xterm-256color \
        XDG_CONFIG_HOME="$tmp/home-full/.config" \
        XDG_CACHE_HOME="$tmp/home-full/.cache" \
        XDG_DATA_HOME="$tmp/home-full/.local/share" \
        ZDOTDIR="$PWD" ZSH_CONFIG_DIR="$PWD" ZSH_ENABLE_PLUGINS=0 ZSH_DISABLE_POSH=1 \
        "$full_bin/zsh" -i -c '
            [[ "$(whence -w fd)" == "fd: command" ]] || exit 1
            [[ "$(whence -w z)" == "z: function" ]] || exit 2
            [[ "$(whence -w zi)" == "zi: function" ]] || exit 3
            [[ "${_comps[z]:-}" == "__zoxide_z_complete" ]] || exit 4
            [[ "$(bindkey "^R")" == *"atuin-search" ]] || exit 5
            [[ "$(bindkey "^T")" == *"fzf-file-widget" ]] || exit 6
            [[ "$(bindkey "^[c")" == *"fzf-cd-widget" ]] || exit 7
            [[ "$(bindkey "^I")" == *"complete-word" ]] || exit 8
            [[ "$(bindkey "^[[Z")" == *"reverse-menu-complete" ]] || exit 9
            [[ "$(alias l)" == *"eza"* && "$(alias lt)" == *"eza --tree"* ]] || exit 10
            [[ "$(alias c)" == *"bat"* ]] || exit 11
            [[ "$FZF_DEFAULT_COMMAND" == "fd --type f --hidden --exclude .git" ]] || exit 12
            [[ "$FZF_CTRL_T_OPTS" == *"bat --color=always --style=numbers --line-range=:300 {}"* ]] || exit 13
            [[ "$(ff sample)" == MOCK_FD:*--type\ f*--fixed-strings*--ignore-case*--hidden*--no-ignore*--exclude\ .git*sample* ]] || exit 14
            [[ "$(fdir sample)" == MOCK_FD:*--type\ d*--fixed-strings*--ignore-case*--hidden*--no-ignore*--exclude\ .git*sample* ]] || exit 15
            [[ "$(grepc needle 2)" == MOCK_RG:*--hidden*--no-ignore*--glob\ !.git*-F*-C\ 2*needle* ]] || exit 16

            local c0=${#chpwd_functions} e0=${#preexec_functions} p0=${#precmd_functions} h0=${#zshaddhistory_functions} a0=${#ZSH_AUTOSUGGEST_STRATEGY}
            reload >/dev/null 2>&1
            reload >/dev/null 2>&1
            [[ ${#chpwd_functions} -eq $c0 ]] || exit 17
            [[ ${#preexec_functions} -eq $e0 ]] || exit 18
            [[ ${#precmd_functions} -eq $p0 ]] || exit 19
            [[ ${#zshaddhistory_functions} -eq $h0 ]] || exit 20
            [[ ${#ZSH_AUTOSUGGEST_STRATEGY} -eq $a0 ]] || exit 21
        ' >/dev/null 2>&1
    rc=$?
    [[ $rc -eq 0 ]] || { rm -rf "$tmp"; log_fail "full CLI tools integration failed ($rc)"; }

    # 3. Without Atuin, Ctrl+R falls back to fzf-history-widget
    env -i PATH="$no_atuin_bin" HOME="$tmp/home-noatuin" TERM=xterm-256color \
        XDG_CONFIG_HOME="$tmp/home-noatuin/.config" \
        XDG_CACHE_HOME="$tmp/home-noatuin/.cache" \
        XDG_DATA_HOME="$tmp/home-noatuin/.local/share" \
        ZDOTDIR="$PWD" ZSH_CONFIG_DIR="$PWD" ZSH_ENABLE_PLUGINS=0 ZSH_DISABLE_POSH=1 \
        "$no_atuin_bin/zsh" -i -c '
            [[ "$(bindkey "^R")" == *"fzf-history-widget" ]] || exit 1
            [[ "$(bindkey "^T")" == *"fzf-file-widget" ]] || exit 2
            [[ "$(bindkey "^[c")" == *"fzf-cd-widget" ]] || exit 3
            [[ "$(bindkey "^I")" == *"complete-word" ]] || exit 4
        ' >/dev/null 2>&1
    rc=$?
    [[ $rc -eq 0 ]] || { rm -rf "$tmp"; log_fail "Ctrl+R fallback to fzf without Atuin failed ($rc)"; }

    # 4. User-provided FZF_* environment overrides are preserved verbatim —
    # including explicit empty strings (which fzf uses to disable bindings).
    env -i PATH="$full_bin" HOME="$tmp/home-full" TERM=xterm-256color \
        XDG_CONFIG_HOME="$tmp/home-full/.config" \
        XDG_CACHE_HOME="$tmp/home-full/.cache" \
        XDG_DATA_HOME="$tmp/home-full/.local/share" \
        ZDOTDIR="$PWD" ZSH_CONFIG_DIR="$PWD" ZSH_ENABLE_PLUGINS=0 ZSH_DISABLE_POSH=1 \
        FZF_DEFAULT_COMMAND="custom-fd-cmd" \
        FZF_CTRL_T_OPTS="--custom-preview" \
        "$full_bin/zsh" -i -c '
            [[ "$FZF_DEFAULT_COMMAND" == "custom-fd-cmd" ]] || exit 1
            [[ "$FZF_CTRL_T_COMMAND" == "custom-fd-cmd" ]] || exit 2
            [[ "$FZF_CTRL_T_OPTS" == "--custom-preview" ]] || exit 3
        ' >/dev/null 2>&1
    rc=$?
    [[ $rc -eq 0 ]] || { rm -rf "$tmp"; log_fail "user FZF_* overrides were clobbered ($rc)"; }

    env -i PATH="$full_bin" HOME="$tmp/home-full" TERM=xterm-256color \
        XDG_CONFIG_HOME="$tmp/home-full/.config" \
        XDG_CACHE_HOME="$tmp/home-full/.cache" \
        XDG_DATA_HOME="$tmp/home-full/.local/share" \
        ZDOTDIR="$PWD" ZSH_CONFIG_DIR="$PWD" ZSH_ENABLE_PLUGINS=0 ZSH_DISABLE_POSH=1 \
        FZF_CTRL_T_COMMAND="" \
        FZF_ALT_C_COMMAND="" \
        FZF_CTRL_T_OPTS="" \
        "$full_bin/zsh" -i -c '
            [[ "$FZF_DEFAULT_COMMAND" == "fd --type f --hidden --exclude .git" ]] || exit 1
            (( ${+FZF_CTRL_T_COMMAND} )) && [[ -z "$FZF_CTRL_T_COMMAND" ]] || exit 2
            (( ${+FZF_ALT_C_COMMAND} )) && [[ -z "$FZF_ALT_C_COMMAND" ]] || exit 3
            (( ${+FZF_CTRL_T_OPTS} )) && [[ -z "$FZF_CTRL_T_OPTS" ]] || exit 4
        ' >/dev/null 2>&1
    rc=$?
    [[ $rc -eq 0 ]] || { rm -rf "$tmp"; log_fail "explicit empty FZF_* overrides were clobbered ($rc)"; }

    # 4b. Unrecognized `fzf --zsh` output must never be eval'd or clobber Tab.
    local bad_fzf_bin="$tmp/bad-fzf-bin"
    mkdir -p "$bad_fzf_bin" "$tmp/home-badfzf"
    cp -a "$bare_bin/." "$bad_fzf_bin/"
    cat > "$bad_fzf_bin/fzf" <<'EOF'
#!/usr/bin/env sh
if [ "$1" = "--zsh" ]; then
cat <<'ZEOF'
FZF_UNRECOGNIZED_EVALED=1
fzf-completion() { :; }
zle -N fzf-completion
bindkey '^I' fzf-completion
ZEOF
fi
EOF
    chmod +x "$bad_fzf_bin/fzf"
    env -i PATH="$bad_fzf_bin" HOME="$tmp/home-badfzf" TERM=xterm-256color \
        XDG_CONFIG_HOME="$tmp/home-badfzf/.config" \
        XDG_CACHE_HOME="$tmp/home-badfzf/.cache" \
        XDG_DATA_HOME="$tmp/home-badfzf/.local/share" \
        ZDOTDIR="$PWD" ZSH_CONFIG_DIR="$PWD" ZSH_ENABLE_PLUGINS=0 ZSH_DISABLE_POSH=1 \
        "$bad_fzf_bin/zsh" -i -c '
            [[ -z "${FZF_UNRECOGNIZED_EVALED:-}" ]] || exit 1
            [[ "$(bindkey "^I")" == *"complete-word" ]] || exit 2
        ' >/dev/null 2>&1
    rc=$?
    [[ $rc -eq 0 ]] || { rm -rf "$tmp"; log_fail "unrecognized fzf --zsh output was evaluated or clobbered Tab ($rc)"; }

    # 4c. grepc / ff / fdir consistency: hidden + gitignored files matched,
    # .git excluded, fixed-string literals respected (grep/find fallback and
    # real rg/fd when installed on the host).
    local search_dir="$tmp/search-fixture"
    mkdir -p "$search_dir/.git/SubDir[1]" "$search_dir/SubDir[1]"
    printf 'ignored.txt\n' > "$search_dir/.gitignore"
    printf 'needle[0]=env\n' > "$search_dir/.env"
    printf 'needle[0]=ignored\n' > "$search_dir/ignored.txt"
    printf 'needle[0]=git-noise\n' > "$search_dir/.git/config"
    printf 'hello\n' > "$search_dir/MyFile[1].env"
    printf 'hidden\n' > "$search_dir/.hidden_file"
    printf 'git\n' > "$search_dir/.git/MyFile[1].env"

    env -i PATH="$bare_bin" HOME="$tmp/home-bare" ZSH_CONFIG_DIR="$PWD" SEARCH_DIR="$search_dir" \
        "$bare_bin/zsh" -fc '
            typeset -a ZSH_MODULES_LOADED
            source "$ZSH_CONFIG_DIR/modules/utils.zsh"
            cd "$SEARCH_DIR" || exit 1
            local g_out f_out d_out
            g_out="$(grepc "needle[0]" 0)" || exit 2
            [[ "$g_out" == *".env"* && "$g_out" == *"ignored.txt"* && "$g_out" != *".git/"* ]] || exit 3
            f_out="$(ff "myfile[1]")" || exit 4
            [[ "$f_out" == *"MyFile[1].env"* && "$f_out" != *".git/"* ]] || exit 5
            [[ "$(ff "hidden_file")" == *".hidden_file"* ]] || exit 6
            d_out="$(fdir "subdir[1]")" || exit 7
            [[ "$d_out" == *"SubDir[1]"* && "$d_out" != *".git/"* ]] || exit 8
        ' >/dev/null 2>&1
    rc=$?
    [[ $rc -eq 0 ]] || { rm -rf "$tmp"; log_fail "grepc/ff/fdir fallback semantics failed ($rc)"; }

    local real_rg real_fd real_bin="$tmp/real-search-bin"
    real_rg="$(command -v rg 2>/dev/null || true)"
    real_fd="$(command -v fd 2>/dev/null || true)"
    if [[ -n "$real_rg" || -n "$real_fd" ]]; then
        mkdir -p "$real_bin"
        cp -a "$bare_bin/." "$real_bin/"
        [[ -n "$real_rg" ]] && ln -sf "$real_rg" "$real_bin/rg"
        [[ -n "$real_fd" ]] && ln -sf "$real_fd" "$real_bin/fd"
        env -i PATH="$real_bin" HOME="$tmp/home-bare" ZSH_CONFIG_DIR="$PWD" SEARCH_DIR="$search_dir" \
            "$real_bin/zsh" -fc '
                typeset -a ZSH_MODULES_LOADED
                source "$ZSH_CONFIG_DIR/modules/utils.zsh"
                cd "$SEARCH_DIR" || exit 1
                if (( $+commands[rg] )); then
                    local g_out
                    g_out="$(grepc "needle[0]" 0)" || exit 2
                    [[ "$g_out" == *".env"* && "$g_out" == *"ignored.txt"* && "$g_out" != *".git/"* ]] || exit 3
                fi
                if (( $+commands[fd] )); then
                    local f_out d_out
                    f_out="$(ff "myfile[1]")" || exit 4
                    [[ "$f_out" == *"MyFile[1].env"* && "$f_out" != *".git/"* ]] || exit 5
                    [[ "$(ff "hidden_file")" == *".hidden_file"* ]] || exit 6
                    d_out="$(fdir "subdir[1]")" || exit 7
                    [[ "$d_out" == *"SubDir[1]"* && "$d_out" != *".git/"* ]] || exit 8
                fi
            ' >/dev/null 2>&1
        rc=$?
        [[ $rc -eq 0 ]] || { rm -rf "$tmp"; log_fail "grepc/ff/fdir real rg/fd parity failed ($rc)"; }
    fi

    # 5. With fzf-tab and history-substring-search active, fzf-tab owns ^I
    # (never clobbered by fzf completion.zsh or keybindings.zsh) and Up/Down
    # keep history-substring-search (never clobbered by Atuin).
    mkdir -p "$tmp/zinit/zinit.git"
    cat > "$tmp/zinit/zinit.git/zinit.zsh" <<'EOF'
# Mirror upstream zinit: defines `alias zi=zinit` unless ZINIT[NO_ALIASES] is set.
if [[ -z "${ZINIT[NO_ALIASES]:-}" ]]; then
    builtin alias zi=zinit
fi
zinit() {
    case "$1 $2" in
        "light Aloxaf/fzf-tab")
            fzf-tab-complete() { :; }
            zle -N fzf-tab-complete
            bindkey '^I' fzf-tab-complete
            ;;
        "light zsh-users/zsh-history-substring-search")
            history-substring-search-up() { :; }
            history-substring-search-down() { :; }
            zle -N history-substring-search-up
            zle -N history-substring-search-down
            ;;
    esac
    return 0
}
EOF
    env -i PATH="$full_bin" HOME="$tmp/home-plugins" TERM=xterm-256color \
        XDG_CONFIG_HOME="$tmp/home-plugins/.config" \
        XDG_CACHE_HOME="$tmp/home-plugins/.cache" \
        XDG_DATA_HOME="$tmp/home-plugins/.local/share" \
        ZINIT_HOME="$tmp/zinit" \
        ZDOTDIR="$PWD" ZSH_CONFIG_DIR="$PWD" ZSH_ENABLE_PLUGINS=1 ZSH_DISABLE_POSH=1 \
        "$full_bin/zsh" -i -c '
            [[ "$(bindkey "^I")" == *"fzf-tab-complete" ]] || exit 1
            [[ "$(bindkey "^[[A")" == *"history-substring-search-up" ]] || exit 2
            [[ "$(bindkey "^[[B")" == *"history-substring-search-down" ]] || exit 3
            [[ "$(bindkey "^R")" == *"atuin-search" ]] || exit 4
            [[ "$(bindkey "^T")" == *"fzf-file-widget" ]] || exit 5
            [[ "$(bindkey "^[c")" == *"fzf-cd-widget" ]] || exit 6
            [[ "$(whence -w zi)" == "zi: function" ]] || exit 7
            [[ "$(zi demo)" == "MOCK_ZOXIDE_ZI:demo" ]] || exit 8
        ' >/dev/null 2>&1
    rc=$?
    rm -rf "$tmp"
    [[ $rc -eq 0 ]] || log_fail "fzf-tab / history-substring-search coexistence failed ($rc)"
    log_pass
}

test_documentation() {
    log_test "Documentation"

    local project_version
    project_version="$(<VERSION)"
    [[ -n "$project_version" ]] || log_fail "VERSION file is empty"
    grep -Fqx "# Zsh Configuration v$project_version" README.md || log_fail "README version does not match VERSION"

    local command
    for command in reload validate status perf version config; do
        grep -Eq "^${command}\\(\\)" modules/core.zsh modules/utils.zsh || log_fail "documented command missing: $command"
    done

    grep -q 'ZSH_PLUGIN_STATUS' modules/lib/validation.zsh \
        || log_fail "validation does not expose degraded plugin state"

    for command in mkcd up backup ff fdir grepc pcmd psfind posh_theme posh_themes change_theme; do
        grep -REq "^${command}\\(\\)" modules themes || log_fail "documented helper missing: $command"
    done

    [[ -f REFERENCE.md && -f CHANGELOG.md ]] || log_fail "README documentation link target missing"

    # Per-machine customization layer: local.zsh must stay untracked and the
    # per-host dir ignored, so machine-specific config is never committed/pushed.
    [[ -f env/templates/local.zsh.template ]] || log_fail "local.zsh template missing"
    if git ls-files --error-unmatch local.zsh >/dev/null 2>&1; then
        log_fail "local.zsh must not be tracked by git"
    fi
    git check-ignore -q local.zsh || log_fail "local.zsh is not gitignored"
    git check-ignore -q env/local/hosts/somehost.env || log_fail "per-host env dir is not gitignored"

    # Machine-local state must stay untracked and ignored: .zsh_history is
    # private, and posh_theme rewrites theme-preference (a dirty tracked file
    # would break update.sh's git pull --ff-only self-update).
    local state_file
    for state_file in .zsh_history themes/theme-preference; do
        if git ls-files --error-unmatch "$state_file" >/dev/null 2>&1; then
            log_fail "$state_file must not be tracked by git"
        fi
        git check-ignore -q "$state_file" || log_fail "$state_file is not gitignored"
    done
    log_pass
}

test_installer_contract() {
    log_test "Installer contract"
    [[ -s VERSION ]] || log_fail "VERSION file missing"
    if ./install.sh --unexpected >/dev/null 2>&1; then
        log_fail "installer accepted an unsupported argument"
    fi
    if "$0" unknown >/dev/null 2>&1; then
        log_fail "test runner accepted an unknown group"
    fi

    # ZDOTDIR re-entry: verify the file and launch a nested shell to prove it
    # receives a fresh, non-exported load guard from $ZDOTDIR/.zshenv.
    [[ -s .zshenv ]] || log_fail ".zshenv re-entry file missing (nested shells skip zshenv)"
    local nested_guard nested_home
    nested_home="$(mktemp -d)"
    nested_guard="$(HOME="$nested_home" ZSH_CONFIG_DIR="$PWD" ZDOTDIR="$PWD" zsh -dfc '
        unset ZSH_ENV_LOADED
        source ./zshenv
        zsh -dc '\''print -r -- "${ZSH_ENV_LOADED:-missing}:${ZDOTDIR}"'\''
    ')"
    rm -rf "$nested_home"
    [[ "$nested_guard" == "1:$PWD" ]] || log_fail ".zshenv did not initialize the nested shell: $nested_guard"

    # Sandboxed link logic test: run in a subshell against a temp HOME so the
    # real one is never touched, and install.sh's `set -euo pipefail` cannot
    # leak into the test runner process. install.sh guards main(), so sourcing
    # exposes its functions without executing the installer.
    local sandbox sandbox_rc
    sandbox="$(mktemp -d)"
    (
        # shellcheck disable=SC1091
        source ./install.sh
        set +e  # install.sh enables errexit; disable for explicit rc checks

        HOME="$sandbox"
        ZSH_CONFIG_DIR="$PWD"
        export HOME ZSH_CONFIG_DIR

        # (1)+(3) absent ~/.zshenv -> symlink created
        link_zshenv
        local rc=$?
        if [[ $rc -ne 0 ]]; then
            log_fail "link_zshenv failed when ~/.zshenv is absent"
        fi
        [[ -L "$sandbox/.zshenv" ]] || log_fail ".zshenv symlink not created"
        [[ "$(readlink "$sandbox/.zshenv")" == "$PWD/zshenv" ]] || log_fail ".zshenv symlink target is wrong"

        # (4) existing non-matching ~/.zshenv is NOT overwritten without consent
        rm "$sandbox/.zshenv"
        printf 'existing user config\n' > "$sandbox/.zshenv"
        link_zshenv
        rc=$?
        if [[ $rc -eq 0 ]]; then
            log_fail "link_zshenv overwrote an existing non-matching ~/.zshenv without consent"
        fi
        grep -q 'existing user config' "$sandbox/.zshenv" || log_fail "existing ~/.zshenv was modified without consent"

        # (4b) --force path backs up and links
        backup_and_link_zshenv
        [[ -L "$sandbox/.zshenv" ]] || log_fail "--force did not create the ~/.zshenv symlink"
        local backup
        backup="$(find "$sandbox" -maxdepth 1 -type f -name '.zshenv.bak.*' -print -quit)"
        [[ -n "$backup" && -f "$backup" ]] || log_fail "--force did not create a timestamped backup"
        grep -q 'existing user config' "$backup" || log_fail "backup does not preserve the original content"

        # (5) ZDOTDIR redirection resolves the config zshrc
        local zdotdir_zshrc
        zdotdir_zshrc="$(ZDOTDIR="$PWD" zsh -dfc 'print -r -- "$ZDOTDIR/.zshrc"')"
        [[ "$zdotdir_zshrc" == "$PWD/.zshrc" ]] || log_fail "ZDOTDIR does not point at the config zshrc"
        [[ -f "$zdotdir_zshrc" ]] || log_fail "config zshrc is not resolvable via ZDOTDIR"
    )
    sandbox_rc=$?
    rm -rf "$sandbox"
    if [[ $sandbox_rc -ne 0 ]]; then
        exit 1  # log_fail inside the subshell already reported the reason
    fi
    log_pass
}

test_update_script() {
    log_test "Update script"
    bash -n update.sh || log_fail "update.sh syntax"

    # 1. update.sh uses set -euo pipefail (W1N-43)
    head -6 update.sh | grep -q "set -euo pipefail" || log_fail "update.sh missing set -euo pipefail"

    # 2. zinit path derivation agrees across runtime / updater / validator (W1N-41)
    local updater_path validator_path runtime_path
    updater_path="$(sed -n 's/^ZINIT_DIR=//p' update.sh)"
    validator_path="$(grep -F 'zinit_dir=' modules/lib/validation.zsh)"
    runtime_path='${ZINIT_HOME:-$HOME/.local/share/zinit}/zinit.git'
    [[ "$updater_path" == *"$runtime_path"* ]] || log_fail "update.sh zinit path not derived from ZINIT_HOME"
    [[ "$validator_path" == *"$runtime_path"* ]] || log_fail "validation.zsh zinit path not derived from ZINIT_HOME"
    grep -q '\.local/share/zsh/zinit' update.sh modules/lib/validation.zsh && log_fail "stale zinit path still present"
    grep -q '\.local/share/zsh/zinit' modules/plugins.zsh zshenv && log_fail "stale zinit path in runtime files"

    # 3. self-update plumbing (W1N-42): function, flag, main wiring
    grep -q '^update_framework()' update.sh || log_fail "update_framework function missing"
    grep -q -- '--skip-self' update.sh || log_fail "--skip-self flag missing"
    grep -q 'update_framework' update.sh || log_fail "update_framework not wired into main"

    # 4. oh-my-posh: install path derives from the existing binary (never a
    # hardcoded /usr/local/bin), downloads are SHA256-verified, brew-managed
    # installs go through brew
    grep -q 'install_path="/usr/local/bin/oh-my-posh"' update.sh && log_fail "oh-my-posh install path is hardcoded to /usr/local/bin"
    grep -q 'install_path="$(readlink -f "$(command -v oh-my-posh)"' update.sh || log_fail "oh-my-posh install path not derived from the existing binary"
    grep -q 'checksums.txt' update.sh || log_fail "oh-my-posh download is not SHA256-verified"
    grep -q 'brew list --versions oh-my-posh' update.sh || log_fail "brew-managed oh-my-posh branch missing"
    grep -q 'install_path=""' update.sh && log_fail "dead install_path initializer still present"

    # 5. update_zinit uses a tracking-branch pull, not a hardcoded branch name
    grep -q 'git -C "$ZINIT_DIR" pull --ff-only' update.sh || log_fail "update_zinit does not use tracking-branch pull"
    grep -q 'origin/master' update.sh && log_fail "update_zinit still hardcodes origin/master"

    # 6. backup paths derive from ZSH_CONFIG_DIR, not hardcoded ~/.config/zsh
    grep -q 'BACKUP_DIR="$ZSH_CONFIG_DIR/backup' update.sh || log_fail "BACKUP_DIR not derived from ZSH_CONFIG_DIR"
    grep -q 'backup_root="$HOME/.config/zsh' update.sh && log_fail "backup_root still hardcodes ~/.config/zsh"
    grep -q 'install.sh first' update.sh && log_fail "update_zinit error still points at install.sh (which never installed zinit)"

    # A configuration backup lives below ZSH_CONFIG_DIR, so it must copy a
    # snapshot without recursively copying the backup directory into itself.
    local sandbox backup_rc
    sandbox="$(mktemp -d)"
    (
        source ./update.sh
        ZSH_CONFIG_DIR="$sandbox/config"
        BACKUP_DIR="$ZSH_CONFIG_DIR/backup/snapshot"
        HOME="$sandbox/home"
        mkdir -p "$ZSH_CONFIG_DIR/backup" "$HOME"
        printf 'configuration\n' > "$ZSH_CONFIG_DIR/zshrc"
        printf 'hidden\n' > "$ZSH_CONFIG_DIR/.zshenv"

        create_backup
        [[ -f "$BACKUP_DIR/config/zshrc" ]]
        [[ -f "$BACKUP_DIR/config/.zshenv" ]]
        [[ ! -e "$BACKUP_DIR/config/backup" ]]
    )
    backup_rc=$?
    rm -rf "$sandbox"
    [[ $backup_rc -eq 0 ]] || log_fail "configuration backup recurses into itself"

    # Full successful main() run under set -euo pipefail must exit 0 with
    # existing backups, retain only the 5 newest YYYYMMDD_HHMMSS backups, and
    # never touch manually named directories or symlinks.
    local cleanup_sandbox cleanup_rc ts
    cleanup_sandbox="$(mktemp -d)"
    (
        source ./update.sh
        ZSH_CONFIG_DIR="$cleanup_sandbox/config"
        BACKUP_DIR="$ZSH_CONFIG_DIR/backup/20261207_111111"
        HOME="$cleanup_sandbox/home"
        mkdir -p "$ZSH_CONFIG_DIR/backup" "$HOME" "$cleanup_sandbox/link-target"
        printf 'configuration\n' > "$ZSH_CONFIG_DIR/zshrc"
        for ts in 20261201_111111 20261202_111111 20261203_111111 20261204_111111 20261205_111111 20261206_111111; do
            mkdir -p "$ZSH_CONFIG_DIR/backup/$ts"
        done
        mkdir -p "$ZSH_CONFIG_DIR/backup/000_manual"
        ln -s "$cleanup_sandbox/link-target" "$ZSH_CONFIG_DIR/backup/20261200_111111"

        update_framework() { return 0; }
        update_zinit() { return 0; }
        update_oh_my_posh() { return 0; }
        update_optional_tools() { return 0; }

        main >/dev/null
    )
    cleanup_rc=$?
    if [[ $cleanup_rc -ne 0 ]]; then
        rm -rf "$cleanup_sandbox"
        log_fail "update.sh main() exited non-zero ($cleanup_rc) when all updates succeeded"
    fi
    [[ ! -e "$cleanup_sandbox/config/backup/20261201_111111" ]] || { rm -rf "$cleanup_sandbox"; log_fail "oldest timestamp backup 20261201_111111 was not cleaned"; }
    [[ ! -e "$cleanup_sandbox/config/backup/20261202_111111" ]] || { rm -rf "$cleanup_sandbox"; log_fail "second-oldest timestamp backup 20261202_111111 was not cleaned"; }
    for ts in 20261203_111111 20261204_111111 20261205_111111 20261206_111111 20261207_111111; do
        [[ -d "$cleanup_sandbox/config/backup/$ts" ]] || { rm -rf "$cleanup_sandbox"; log_fail "recent backup $ts should have been kept"; }
    done
    [[ -d "$cleanup_sandbox/config/backup/000_manual" ]] || { rm -rf "$cleanup_sandbox"; log_fail "manual directory 000_manual was deleted by backup cleanup"; }
    [[ -L "$cleanup_sandbox/config/backup/20261200_111111" ]] || { rm -rf "$cleanup_sandbox"; log_fail "symlink backup entry was deleted by backup cleanup"; }
    rm -rf "$cleanup_sandbox"

    grep -RInF '~/.config/zsh/zshrc' env/init-env.sh env/migrate-env.sh >/dev/null \
        && log_fail "environment scripts hardcode the configuration path"

    log_pass
}

test_machine_specific_moved() {
    log_test "Machine-specific moved out"
    # W1N-45: zshrc must not contain machine-specific hacks (the ../bin/env hack;
    # the opencode PATH entry was removed from the suite when opencode stopped
    # being installed on the reference machine)
    grep -q 'opencode/bin' zshrc && log_fail "opencode PATH still in shared zshrc"
    grep -q '\.local/share/../bin/env' zshrc && log_fail "../bin/env hack still in shared zshrc"

    # env/local/environment.env is gitignored machine-local config: it only
    # exists on machines that created it (not CI or fresh clones). Whether the
    # moved hack still lives there is machine state, not a repo invariant —
    # zshrc cleanliness (checked above) is the invariant. Failures here were
    # seen whenever the hack was later removed from a local override.
    if [[ -f env/local/environment.env ]] \
        && ! grep -q '\.local/bin/env' env/local/environment.env; then
        echo -n "(bin/env hack no longer present in local override) "
    fi
    git check-ignore -q env/local/environment.env || log_fail "env/local/environment.env is not gitignored"
    log_pass
}

run_all() {
    echo "🚀 Running ZSH regression tests..."
    test_syntax
    test_vars
    test_startup_timing
    test_per_host_config
    test_posh_theme_precedence
    test_prompt_spacing
    test_modules
    test_cli_tools_integration
    test_documentation
    test_installer_contract
    test_update_script
    test_machine_specific_moved
    echo "✨ All tests passed!"
}

case "${1:-all}" in
    all) run_all ;;
    syntax) test_syntax ;;
    environment)
        test_vars
        test_startup_timing
        test_per_host_config
        test_posh_theme_precedence
        test_prompt_spacing
        ;;
    modules)
        test_modules
        test_cli_tools_integration
        ;;
    installer) test_installer_contract ;;
    update) test_update_script ; test_machine_specific_moved ;;
    --help|-h)
        echo "Usage: $0 [all|syntax|environment|modules|installer|update]"
        ;;
    *)
        color_red "Unknown test group: $1"
        echo "Usage: $0 [all|syntax|environment|modules|installer|update]" >&2
        exit 2
        ;;
esac
