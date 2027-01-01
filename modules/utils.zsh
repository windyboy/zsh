#!/usr/bin/env zsh
# =============================================================================
# Utils Module - Common Utility Functions (Minimal High-Frequency)
# Description: Only high-frequency, essential, memorable utility functions with unified lowercase naming and clear comments.
# =============================================================================

# Color output tools
source "$ZSH_CONFIG_DIR/modules/colors.zsh"

# -------------------- File/Directory Operations --------------------
# Backup file
backup() {
    [[ "$1" == "-h" || "$1" == "--help" || $# -ne 1 ]] && { echo "Usage: backup <file>"; return 1; }
    local file="$1"
    [[ -f "$file" ]] || { color_red "Not found: $file"; return 1; }
    local dest="${file}.backup.$(date +%Y%m%d_%H%M%S)"
    [[ ! -e "$dest" && ! -L "$dest" ]] || { color_red "Backup already exists: $dest"; return 1; }
    cp -p -- "$file" "$dest" || { color_red "Backup failed: $file"; return 1; }
    color_green "Backed up: $dest"
}
# Find files/directories (unified case-insensitive literal search; includes
# hidden/ignored files, excludes .git across fd/fdfind and find)
_find_entries() {
    local entry_type="$1" pattern="$2"
    if (( $+commands[fd] )); then
        command fd --type "$entry_type" --fixed-strings --ignore-case --hidden --no-ignore --exclude .git -- "$pattern"
    elif (( $+commands[fdfind] )); then
        command fdfind --type "$entry_type" --fixed-strings --ignore-case --hidden --no-ignore --exclude .git -- "$pattern"
    else
        local escaped="$pattern"
        escaped="${escaped//\\/\\\\}"
        escaped="${escaped//\*/\\*}"
        escaped="${escaped//\?/\\?}"
        escaped="${escaped//\[/\\[}"
        escaped="${escaped//\]/\\]}"
        find . -path '*/.git' -prune -o -type "$entry_type" -iname "*${escaped}*" -print 2>/dev/null
    fi
}
ff() {
    [[ $# -gt 0 ]] || { echo "Usage: ff <pattern>"; return 1; }
    _find_entries f "$1"
}
fdir() {
    [[ $# -gt 0 ]] || { echo "Usage: fdir <pattern>"; return 1; }
    _find_entries d "$1"
}
# Context search (fixed-string, includes hidden/ignored files, excludes .git)
grepc() {
    [[ $# -gt 0 ]] || { echo "Usage: grepc <pattern> [context_lines]"; return 1; }
    local context="${2:-3}"
    [[ "$context" =~ ^[0-9]+$ ]] || { echo "Usage: grepc <pattern> [context_lines]"; return 1; }
    if (( $+commands[rg] )); then
        command rg --hidden --no-ignore --glob '!.git' -F -n -C "$context" -- "$1" .
    else
        grep -r -F -n -C "$context" --exclude-dir=.git -- "$1" . 2>/dev/null
    fi
}

# -------------------- System Information --------------------
sysinfo() {
    echo "🖥️  System Info: $(uname -s) $(uname -r) | Arch: $(uname -m) | Host: $(hostname) | User: $USER | Shell: $SHELL | Terminal: $TERM"
    [[ -n "$SSH_CLIENT" ]] && echo "SSH: $SSH_CLIENT"
}

# PATH management helpers (path-status, path-clean) live in modules/env.zsh
diskusage() { df -h | grep -E '^/dev/' | awk '{print $1, $2, $3, $4, $5, $6}'; }
memusage() {
    if [[ "$OSTYPE" == "darwin"* ]]; then
        local mem_bytes=$(sysctl -n hw.memsize)
        printf "Total Memory: %.1f GB\n" $(( mem_bytes / 1024.0 / 1024.0 / 1024.0 ))
        top -l 1 -s 0 | grep PhysMem
    else
        free -h
    fi
}
network() {
    ping -c 1 8.8.8.8 >/dev/null 2>&1 && color_green "Internet: Connected" || color_red "Internet: Disconnected"
    [[ -n "$SSH_CLIENT" ]] && color_green "SSH: $SSH_CLIENT" || color_red "SSH: Not connected"
}

# -------------------- Git/Development --------------------
gstatus() {
    git rev-parse --is-inside-work-tree >/dev/null 2>&1 || { color_red "Not a git repository"; return 1; }
    git status --short; echo; git log --oneline -5
}
newproject() {
    [[ "$1" == "-h" || "$1" == "--help" || $# -eq 0 ]] && echo "Usage: newproject <name> [type]" && return 1
    local name="$1" type="${2:-basic}"
    mkdir -p "$name" && cd "$name"
    case "$type" in
        node|npm) npm init -y; echo "Node.js project: $name" ;;
        python) echo "# $name" > README.md; echo "Python project: $name" ;;
        git) git init; echo "# $name" > README.md; echo "Git repository: $name" ;;
        *) echo "# $name" > README.md; echo "Project: $name" ;;
    esac
}

# -------------------- Text Processing --------------------
lcount() { [[ $# -eq 0 ]] && echo "Usage: lcount <file...>" && return 1; for f in "$@"; do [[ -f "$f" ]] && echo "$f: $(wc -l < "$f") lines" || color_red "$f: Not found"; done; }

# -------------------- Process/Network --------------------
psfind() {
    [[ "$1" == "-h" || "$1" == "--help" ]] && { echo "Usage: psfind <pattern>"; return 0; }
    [[ $# -eq 1 ]] || { echo "Usage: psfind <pattern>" >&2; return 1; }
    ps auxww | grep -i -- "$1" | grep -v '[g]rep'
}
# Show full command line for a PID (Linux /proc exact argv + macOS ps -ww fallback)
pcmd() {
    local -A opts
    zparseopts -D -E -F -A opts h -help l -lines p -pager 2>/dev/null || {
        echo "Usage: pcmd [-l|--lines] [-p|--pager] [pid]" >&2
        return 1
    }
    [[ "$1" == "--" ]] && shift

    if (( ${+opts[-h]} || ${+opts[--help]} )); then
        echo "Usage: pcmd [-l|--lines] [-p|--pager] [pid]"
        echo "  -l, --lines  Print each argument on its own line (Linux /proc)"
        echo "  -p, --pager  View output in a pager (less -SR / less -RFX when TTY)"
        echo "  (no pid)     Interactive process picker via fzf when available"
        return 0
    fi

    local split_lines=0 use_pager=0 pid=""
    (( ${+opts[-l]} || ${+opts[--lines]} )) && split_lines=1
    (( ${+opts[-p]} || ${+opts[--pager]} )) && use_pager=1

    if [[ $# -eq 0 ]]; then
        if (( $+commands[fzf] )) && [[ -t 0 && -t 1 ]]; then
            local selected preview_cmd
            preview_cmd='if [ -r /proc/{1}/cmdline ] && [ -n "$(tr -d '\''\0'\'' < /proc/{1}/cmdline 2>/dev/null)" ]; then tr '\''\0'\'' '\''\n'\'' < /proc/{1}/cmdline 2>/dev/null; else ps -ww -p {1} -o args= 2>/dev/null; fi'
            selected="$(
                ps -ww -eo pid=,user=,args= 2>/dev/null | \
                    command fzf \
                        --prompt='pcmd> ' \
                        --header='Select a process (Enter to print full command)' \
                        --height=80% \
                        --reverse \
                        --preview="$preview_cmd" \
                        --preview-window='down:50%:wrap'
            )" || return $?
            pid="${${=selected}[1]}"
            [[ -n "$pid" ]] || return 1
        else
            echo "Usage: pcmd [-l|--lines] [-p|--pager] [pid]" >&2
            return 1
        fi
    elif [[ $# -eq 1 ]]; then
        pid="$1"
    else
        echo "Usage: pcmd [-l|--lines] [-p|--pager] [pid]" >&2
        return 1
    fi

    if [[ ! "$pid" =~ ^[1-9][0-9]*$ ]]; then
        echo "Usage: pcmd [-l|--lines] [-p|--pager] [pid]" >&2
        return 1
    fi

    local output="" from_proc=0
    local cmdline_file="/proc/$pid/cmdline"
    if [[ -r "$cmdline_file" ]]; then
        local raw_cmdline
        if raw_cmdline="$(<"$cmdline_file" 2>/dev/null)"; then
            local -a args=("${(@0)raw_cmdline}")
            while (( ${#args} > 0 )) && [[ -z "${args[-1]}" ]]; do
                args[-1]=()
            done
            if (( ${#args} > 0 )); then
                from_proc=1
                if (( split_lines )); then
                    output="${(F)args}"
                else
                    output="${(j: :)${(@q-)args}}"
                fi
            fi
        fi
    fi

    if (( ! from_proc )); then
        output="$(ps -ww -p "$pid" -o args= 2>/dev/null)" || output=""
        if [[ -z "$output" ]]; then
            if [[ -d "/proc/$pid" && ! -r "$cmdline_file" ]]; then
                color_red "pcmd: permission denied: $pid" >&2
                return 1
            fi
            local kill_err
            if ! kill_err="$(LC_ALL=C kill -0 "$pid" 2>&1)"; then
                local lower_err="${(L)kill_err}"
                if [[ "$lower_err" == *"not permitted"* || "$lower_err" == *"permission denied"* || "$lower_err" == *"not owner"* ]]; then
                    color_red "pcmd: permission denied: $pid" >&2
                else
                    color_red "pcmd: process not found: $pid" >&2
                fi
            else
                color_red "pcmd: unable to read command line: $pid" >&2
            fi
            return 1
        fi
        if (( split_lines )) && [[ ! -d /proc ]]; then
            color_yellow "pcmd: -l/--lines requires Linux /proc; showing single line" >&2
        fi
    fi

    if (( use_pager )) && [[ -t 1 ]]; then
        if (( $+commands[less] )); then
            if (( split_lines )); then
                print -r -- "$output" | command less -RFX
            else
                print -r -- "$output" | command less -SR
            fi
            return $?
        elif [[ -n "${PAGER:-}" ]]; then
            print -r -- "$output" | ${=PAGER}
            return $?
        fi
    fi

    print -r -- "$output"
}
if (( ${+functions[compdef]} )); then
    _pcmd_complete() {
        _arguments -s \
            '(-h --help)'{-h,--help}'[Show usage information]' \
            '(-l --lines)'{-l,--lines}'[Print each argument on its own line (Linux /proc)]' \
            '(-p --pager)'{-p,--pager}'[View output in a pager (less -SR / less -RFX)]' \
            '1:process:_pids'
    }
    compdef _pcmd_complete pcmd
fi
monitor() { top -l 1 -s 0 | grep "CPU usage" 2>/dev/null || top -b -n1 | head -20; }
myip() { curl -s ifconfig.me 2>/dev/null || color_red "Unable to get external IP"; }
portcheck() { [[ $# -eq 0 ]] && echo "Usage: portcheck <port>" && return 1; nc -z localhost "$1" && color_green "Port $1: Open" || color_red "Port $1: Closed"; }
download() { [[ $# -eq 0 ]] && echo "Usage: download <url>" && return 1; command -v wget >/dev/null 2>&1 && wget --progress=bar "$1" || curl -O "$1"; }

# -------------------- Time/Archive --------------------
timestamp() { date +"%Y-%m-%d %H:%M:%S"; }
countdown() { [[ $# -eq 0 ]] && echo "Usage: countdown <seconds>" && return 1; local s=$1; while ((s>0)); do printf "\rCountdown: %02d:%02d" $((s/60)) $((s%60)); sleep 1; ((s--)); done; echo -e "\nTime's up!"; }
archive() { [[ $# -lt 2 ]] && echo "Usage: archive <name> <files...>" && return 1; local name="$1"; shift; tar -czf "${name}.tar.gz" "$@" && color_green "Archived: ${name}.tar.gz"; }

# -------------------- Configuration Management --------------------
config() {
    [[ "$1" == "-h" || "$1" == "--help" || $# -eq 0 ]] && {
        echo "Usage: config <file>"
        echo ""
        echo "📁 Configuration Files:"
        echo "  zshrc      - Main configuration file"
        echo "  zshenv     - Environment variables"
        echo "  core       - Core module"
        echo "  plugins    - Plugins module"
        echo "  aliases    - Aliases module"
        echo "  completion - Completion module"
        echo "  keybindings - Keybindings module"
        echo "  utils      - Utils module"
        echo ""
        echo "🌍 Environment Configuration:"
        echo "  env        - User environment variables (recommended)"
        echo "  env-template - Environment template file"
        echo "  env-init    - Initialize environment configuration"
        echo "  env-migrate - Migrate old environment configuration"
        echo ""
        echo "🔧 System Management:"
        echo "  status     - Show system status"
        echo "  reload     - Reload configuration"
        echo "  validate   - Validate configuration"
        echo "  test       - Run test suite"
        return 1
    }

    local file="$1"
    local target_file=""

    case "$file" in
        # Main configuration files
        zshrc) target_file="$ZSH_CONFIG_DIR/zshrc" ;;
        zshenv) target_file="$ZSH_CONFIG_DIR/zshenv" ;;
        
        # Module files
        core) target_file="$ZSH_CONFIG_DIR/modules/core.zsh" ;;
        plugins) target_file="$ZSH_CONFIG_DIR/modules/plugins.zsh" ;;
        aliases) target_file="$ZSH_CONFIG_DIR/modules/aliases.zsh" ;;
        completion) target_file="$ZSH_CONFIG_DIR/modules/completion.zsh" ;;
        keybindings) target_file="$ZSH_CONFIG_DIR/modules/keybindings.zsh" ;;
        utils) target_file="$ZSH_CONFIG_DIR/modules/utils.zsh" ;;
        env-module) target_file="$ZSH_CONFIG_DIR/modules/env.zsh" ;;
        
        # Environment configuration
        env)
            if [[ -f "$ZSH_CONFIG_DIR/env/local/environment.env" ]]; then
                target_file="$ZSH_CONFIG_DIR/env/local/environment.env"
            else
                color_yellow "⚠️  No environment configuration found"
                color_cyan "💡 Run 'config env-init' to initialize environment configuration"
                return 1
            fi
            ;;
        env-template) target_file="$ZSH_CONFIG_DIR/env/templates/environment.env.template" ;;
        
        # Environment management commands
        env-init)
            if [[ -f "$ZSH_CONFIG_DIR/env/init-env.sh" ]]; then
                color_cyan "🚀 Initializing environment configuration..."
                "$ZSH_CONFIG_DIR/env/init-env.sh"
                if [[ -f "$ZSH_CONFIG_DIR/env/local/environment.env" ]]; then
                    color_green "✅ Environment configuration initialized"
                    color_cyan "💡 Edit with: config env"
                fi
            else
                color_red "❌ Environment initialization script not found"
            fi
            return 0
            ;;
        env-migrate)
            if [[ -f "$ZSH_CONFIG_DIR/env/migrate-env.sh" ]]; then
                color_cyan "🔄 Migrating environment configuration..."
                "$ZSH_CONFIG_DIR/env/migrate-env.sh"
            else
                color_red "❌ Environment migration script not found"
            fi
            return 0
            ;;
        
        # System management commands
        status)
            status
            return 0
            ;;
        reload)
            reload
            return $?
            ;;
        validate)
            if [[ -f "$ZSH_CONFIG_DIR/test.sh" ]]; then
                "$ZSH_CONFIG_DIR/test.sh" all
            else
                color_red "❌ Test script not found"
            fi
            return 0
            ;;
        test)
            if [[ -f "$ZSH_CONFIG_DIR/test.sh" ]]; then
                "$ZSH_CONFIG_DIR/test.sh" all
            else
                color_red "❌ Test script not found"
            fi
            return 0
            ;;
        
        *) 
            color_red "❌ Unknown configuration: $file"
            color_cyan "💡 Run 'config --help' for available options"
            return 1 
            ;;
    esac

    if [[ -f "$target_file" ]]; then
        color_cyan "📝 Opening: $target_file"
        ${EDITOR:-code} "$target_file"
    else
        color_red "❌ File does not exist: $target_file"
        return 1
    fi
}

# Mark module as loaded
ZSH_MODULES_LOADED+=(utils)
