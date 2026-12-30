# Zsh Configuration v5.6.3

A personal, modular Zsh configuration for macOS, Linux, and WSL.

## Requirements

- Zsh 5.8 or newer
- Git

### Recommended CLI tools (optional)

All optional integrations are detected at runtime and degrade gracefully when absent — the shell starts cleanly with only Zsh and Git:

| Tool | Integration |
| --- | --- |
| `fzf` | Official key-bindings (`Ctrl+T` file search, `Alt+C` directory jump, `Ctrl+R` fallback) |
| `fd` (`fdfind`) | Default `fzf` file/directory backend; accelerates `ff` and `fdir` |
| `ripgrep` (`rg`) | Accelerates `grepc` context search |
| `zoxide` | Immediate `z` / `zi` directory jumping with tab completion |
| `bat` (`batcat`) | `c` viewer alias and `fzf` `Ctrl+T` file preview |
| `eza` | Conditional `l`/`ll`/`la`/`lla`/`lt` aliases and `fzf-tab` preview (`ls` stays unshadowed) |
| `atuin` | `Ctrl+R` history search (`--disable-up-arrow` preserves Up/Down substring search) |
| `jq`, `btop` | Standalone CLI utilities |
| `delta` | Git pager (managed in Git config / dotfiles) |
| `oh-my-posh` | Prompt theme engine with built-in fallback prompt |

On Arch Linux you can install the recommended CLI tools via:

```bash
make tools-arch
```

Plugins via zinit are opt-in: set `ZSH_ENABLE_PLUGINS=1` in `env/local/environment.env` to load the entries in `plugins/core.list` (off by default).

## Install

Clone the repository to the configuration directory, then run the only supported installer:

```bash
git clone https://github.com/windyboy/zsh.git ~/.config/zsh
cd ~/.config/zsh
./install.sh
exec zsh
```

The installer verifies Zsh and Git, then creates a `~/.zshenv` symlink pointing at this configuration only when one does not already exist. If `~/.zshenv` already exists and does not point here, the installer stops without modifying it; run `./install.sh --force` to back it up to `~/.zshenv.bak.<timestamp>` and replace it. It never installs system packages.

Before linking, the installer warns about any existing `~/.zshrc`, `~/.zprofile`, or `~/.zlogin`: after ZDOTDIR redirection these files are ignored, so back them up if you want to keep them. After a successful install, restart your terminal or run `exec zsh`.

### Plugins

Plugins are opt-in and load synchronously so completion plugins are available before `compinit`. After install, add `export ZSH_ENABLE_PLUGINS=1` to `env/local/environment.env` and start a new shell. The first enabled startup can take longer while zinit, every entry in `plugins/core.list`, and fzf-tab are cloned. Registry plugins load before completion initialization; the tracked completion module loads fzf-tab afterward so it can wrap the initialized completion widgets. A fresh installation prints the enablement hint once while plugins remain disabled.

## Configuration

`zshenv` sets XDG paths and `ZDOTDIR`; `.zshenv` re-sources it for shells that inherit `ZDOTDIR` (nested shells would otherwise skip it); `zshrc` loads modules, an optional `env/local/environment.env`, optional `local.zsh` personalizations, and an optional per-host file.

Main areas:

- `modules/` — shell behaviour, environment/PATH management (`env`), aliases, navigation, plugins, completion, and utilities
- `themes/prompt.zsh` — Oh My Posh integration with a fallback prompt
- `plugins/core.list` — plugin registry parsed by `modules/plugins.zsh`
- `env/templates/environment.env.template` — optional local environment template
- `env/templates/local.zsh.template` — starting point for a machine-specific `local.zsh`

### Framework vs per-machine configuration

The tracked files (`zshenv`, `zshrc`, `modules/`, `themes/`) are the shared framework: `git pull` (or `./update.sh`) keeps every machine in sync. Keep machine-specific settings out of the tracked files so they are not pushed to other servers:

- `local.zsh` — personal shell customizations (aliases, functions, exports). Not tracked by git; copy it from `env/templates/local.zsh.template`.
- `env/local/environment.env` — machine-specific environment exports. Not tracked by git; create it with `env/init-env.sh`.
- `env/local/hosts/<hostname>.env` — per-host overrides, sourced only on the matching host. Not tracked by git.

This separation is what makes the same repo usable across multiple servers: the framework updates everywhere, while each machine keeps its own settings.

See [REFERENCE.md](REFERENCE.md) for the available shell functions and configuration files.

### PATH Management

PATH is managed centrally by `modules/env.zsh`. All directories are added through the `add_to_path` helper, which **existence-checks** and **deduplicates** before inserting — a directory is only added if it exists on disk and is not already in `$PATH`.

**Standard user binaries** are prepended automatically (lowest-priority first, so the last entry wins):

| Directory | Purpose |
|-----------|---------|
| `$HOME/.atuin/bin` | Atuin |
| `$HOME/.bun/bin` | Bun |
| `$HOME/.deno/bin` | Deno |
| `$GOPATH/bin` | Go |
| `$HOME/.go/bin` | Go (fallback) |
| `$HOME/.cargo/bin` | Rust / Cargo |
| `$HOME/bin` | User scripts |
| `$HOME/.local/bin` | pipx, pnpm, local installs |

**Adding custom PATH entries** — use the per-host file so they stay out of git:

```bash
# env/local/hosts/<hostname>.env
add_to_path "/opt/my-tool/bin" prepend   # highest priority
add_to_path "/opt/other/bin"  append     # lowest priority
```

Do **not** add `export PATH=...` directly in `local.zsh` or `environment.env` — those bypass the dedup guard and can create duplicate entries.

**Inspection and cleanup:**

```bash
path-status   # print PATH with line numbers (one entry per line)
path-clean    # remove duplicate entries from PATH
```

## Verify changes

```bash
./test.sh
./test.sh syntax
./test.sh environment
./test.sh modules
./test.sh installer
./test.sh update
```

Unknown test groups fail deliberately. `zsh -n <file>` remains useful for a targeted syntax check.

## Maintenance

`./update.sh` updates the framework repo itself (`git pull --ff-only`) and any installed optional components. Review its output carefully: it may download software, use package managers, or create backups.

- `./update.sh --skip-self` (or `-S`) updates components but skips the framework repo pull. Set `ZSH_UPDATE_SELF_SKIP=1` for the same effect.
- `./update.sh --skip-backup` skips the defensive backup.

## Release

Releases are manual annotated git tags — there is no release script:

1. Move the `Unreleased` section of [CHANGELOG.md](CHANGELOG.md) under a new `## vX.Y.Z` heading and bump `VERSION` to `X.Y.Z`.
2. Commit: `git commit -am "release: vX.Y.Z"`.
3. Tag and push: `git tag -a vX.Y.Z -m "vX.Y.Z" && git push --follow-tags`.

## Documentation

- [REFERENCE.md](REFERENCE.md) — runtime commands and configuration reference
- [CHANGELOG.md](CHANGELOG.md) — release history and maintenance notes

## License

[MIT](LICENSE)
