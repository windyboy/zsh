# Configuration Reference

## Shell commands

These commands are functions loaded by `zshrc`, not standalone scripts.

```zsh
reload                 # Reload the configuration
reload --module core   # Reload one module
validate [--verbose|--fix|--report]
status                 # Print Zsh configuration paths and loaded modules
perf [--modules|--memory|--startup|--profile|--monitor|--optimize]
version                # Read the repository VERSION file
config <target>        # Open a supported configuration file
```

Plugin loading is handled by `modules/plugins.zsh`; there are no `plugins`, `plugins_update`, or `plugins_clean` commands.

## Tests

```bash
./test.sh [all|syntax|environment|modules|installer|update]
```

`all` is the default. Unsupported arguments return a non-zero exit status.

## Installation

Run `./install.sh` from a clone located at `${ZSH_CONFIG_DIR:-$HOME/.config/zsh}`. It verifies prerequisites (Zsh and Git) and links `~/.zshenv` to the config's `zshenv` so ZDOTDIR redirection loads this repo's `zshrc`. It does not install packages.

- Before linking, it warns about any existing `~/.zshrc`, `~/.zprofile`, or `~/.zlogin` that ZDOTDIR redirection will ignore, and suggests a backup command. It never modifies those files.
- By default it never overwrites an existing `~/.zshenv`. Re-run with `--force` to back it up to `~/.zshenv.bak.<timestamp>` and link anyway.
- After installing, start a new shell to load the configuration: `exec zsh`.

## Environment overrides

Paths and files:

- `ZSH_CONFIG_DIR`, `ZSH_CACHE_DIR`, `ZSH_DATA_DIR`, and `ZINIT_HOME` are initialized in `zshenv`.
- `env/local/environment.env`, when present, is sourced by `zshrc`.
- `local.zsh`, when present, is sourced after the modules for personal shell customizations. The per-host file below loads after it. It is not tracked by git; copy `env/templates/local.zsh.template` to create it.
- `env/local/hosts/<hostname>.env`, when present, is sourced on that host for per-server overrides; it is the last file `zshrc` loads. It is not tracked by git.

Feature toggles (set in `env/local/environment.env` unless noted):

| Variable | Default | Effect |
| --- | --- | --- |
| `ZSH_ENABLE_PLUGINS` | `0` | `1` enables zinit and loads `plugins/core.list` (registry parsed by `modules/plugins.zsh`). |
| `ZSH_POSH_THEME` | bundled theme | Selects an Oh My Posh theme when no saved preference exists. `posh_theme` persists the choice to `$ZSH_CACHE_DIR/theme-preference` (per-machine, not tracked), and that saved preference outranks this variable on every load — a value pinned in `env/local/*.env` cannot shadow an explicit `posh_theme` switch. Delete the preference file to restore variable control. |
| `ZSH_ENABLE_POSH` | `1` | `0` disables Oh My Posh. `1` forces it on for SSH sessions whose terminal cannot be detected. |
| `ZSH_DISABLE_POSH` | `0` | `1` disables Oh My Posh unconditionally (wins over `ZSH_ENABLE_POSH`). |
| `ZSH_OMP_TRANSIENT` | `0` | `1` enables the Oh My Posh transient prompt. |
| `ZSH_PROFILE` | `0` | `1` prints the startup-time banner after `zshrc` loads. Use `perf --startup` for real timing. |
| `ZSH_DEBUG` | `0` | `1` enables theme-loader debug output. |
| `ZSH_MAX_FUNCTIONS` | `200` | `perf`/`validate` threshold for defined functions. |
| `ZSH_MAX_ALIASES` | `100` | `perf`/`validate` threshold for aliases. |
| `ZSH_MAX_MEMORY_MB` | `10` | `perf`/`validate` threshold for shell RSS. |
| `ZSH_MAX_STARTUP_SEC` | `2` | `perf`/`validate` threshold for startup seconds. |
| `ZSH_UPDATE_SELF_SKIP` | `0` | `1` makes `update.sh` skip the framework `git pull` (also set internally when it re-execs its updated copy). |

## Useful helpers

`mkcd`, `up`, `backup`, `ff`, `fdir`, `grepc`, `pcmd`, `psfind`, `posh_theme`, `posh_themes`, and `change_theme` are implemented in the modules and theme loader. Use `function_name --help` where supported.

- `ff <pattern>` and `fdir <pattern>` run a unified case-insensitive fixed-string search (including hidden and gitignored files, excluding `.git`) via `fd` (`fdfind`) when installed or `find` otherwise. The external `fd` binary is never shadowed.
- `grepc <pattern> [context_lines]` runs a fixed-string context search (`-F`, including hidden and gitignored files such as `.env`, excluding `.git`) via `rg` (`ripgrep`) when installed or `grep -r` otherwise.
- `pcmd [-l|--lines] [-p|--pager] [pid]` prints the untruncated command line for a PID: on Linux it reads `/proc/<pid>/cmdline` with exact `argv` boundaries (shell-quoted on one line by default, or one argument per line with `-l`/`--lines`), falling back to `ps -ww -p <pid> -o args=` on macOS or for kernel threads. Pass `-p`/`--pager` to scroll in `less` (`-SR` for single line, `-RFX` with `-l`), or omit `[pid]` in an interactive terminal with `fzf` installed to pick a process with a live full-command preview.
- `psfind <pattern>` searches processes with untruncated command lines (`ps auxww`).
- `z` and `zi` are initialized directly in interactive shells by `modules/navigation.zsh` when `zoxide` is installed, with `z` completion registered in `modules/completion.zsh` after `compinit`.

## Keybindings

`modules/completion.zsh` owns `Tab` and `Shift+Tab`; `modules/keybindings.zsh` manages interactive search and editing bindings in `emacs` mode (established early by `modules/core.zsh`):

| Shortcut | Handler | Notes |
| --- | --- | --- |
| `Ctrl+R` | Atuin (`atuin-search`) | Falls back to `fzf-history-widget` when Atuin is absent, or standard Zsh search when neither is installed. |
| `Ctrl+T` | `fzf` (`fzf-file-widget`) | Uses `fd`/`fdfind` and `bat`/`batcat` preview when available. |
| `Alt+C` | `fzf` (`fzf-cd-widget`) | Uses `fd`/`fdfind` directory listing when available. |
| `Tab` | `fzf-tab` / `complete-word` | `fzf` loads only its key-bindings section so `fzf-tab` is never overwritten. |
| `Shift+Tab` | `reverse-menu-complete` | Reverse completion cycling. |
| `↑` / `↓` | `history-substring-search` | Preserved via Atuin's `--disable-up-arrow`; falls back to `up-line-or-history` / `down-line-or-history`. |
| `Alt+E` | Quick editor | Launches `${EDITOR:-code} .`. |

## Conditional aliases & defaults

Standard commands (`ls`, `cat`, `grep`, `find`, `cd`, `top`, `diff`, `fd`) keep their native semantics and are never replaced by alternative tools:

- File listing (`modules/aliases.zsh`): when `eza` is installed, `l='eza'`, `ll='eza -lh --git'`, `la='eza -a'`, `lla='eza -lah --git'`, `lt='eza --tree --level=2'`; otherwise `l`/`ll`/`la`/`lla` wrap `ls`.
- File viewing (`modules/aliases.zsh`): `c` uses `bat` → `batcat` → `cat`.
- `fzf` defaults (`modules/env.zsh`): when `fzf` is installed and the corresponding variable is unset, exports `FZF_DEFAULT_COMMAND`, `FZF_CTRL_T_COMMAND`, `FZF_ALT_C_COMMAND` (using `fd`/`fdfind`) and `FZF_CTRL_T_OPTS` (using `bat`/`batcat` preview). User-defined values — including explicit empty strings (e.g., `export FZF_CTRL_T_COMMAND=''` to disable a shortcut) — are always preserved.

## Project version

`VERSION` is the canonical version source. Runtime `version` and `install.sh` use it.
