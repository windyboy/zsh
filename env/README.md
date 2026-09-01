# Local environment overrides

Machine-specific config lives in gitignored files: `env/local/environment.env`,
`env/local/hosts/<hostname>.env`, and `local.zsh` at the repo root. `zshrc`
sources each when present. Create them from the tracked templates:

```bash
cd "${ZSH_CONFIG_DIR:-$HOME/.config/zsh}/env"
./init-env.sh
```

## Which file?

| Change | File |
| --- | --- |
| Machine-specific exports: tokens, API keys, proxy, mirrors | `env/local/environment.env` |
| Feature toggles (`ZSH_ENABLE_PLUGINS`, `ZSH_POSH_THEME`, `ZSH_PROFILE`) | `env/local/environment.env` |
| Per-machine PATH additions (`add_to_path`) | `env/local/hosts/<hostname>.env` |
| Aliases, functions, personal tweaks | `local.zsh` |
| Overrides of module defaults (`PAGER`, `LANG`) | `local.zsh` or the per-host file — both load after modules |
| Repo-wide defaults (XDG dirs, history) | `zshenv` |
| Standard tool bin dirs, `add_to_path`, runtime defaults | `modules/env.zsh` |

Rule of thumb: **pure `export`s → `environment.env`; code → `local.zsh`.**

## Tool initialization

Version-manager and runtime init scripts are code, not exports:

| Setup | Where |
| --- | --- |
| Standard tool bins (`~/.bun`, `~/.deno`, `~/.cargo`, `~/.local/bin`, go) | Already handled by `modules/env.zsh` (`_env_user_bins`): existence-checked and deduped, missing tools are skipped |
| Init needed on every machine | `modules/env.zsh`, following the lazy NVM loader there |
| Init for this machine only | `local.zsh` |

Lazy-load single-machine tools to keep startup fast — sdkman in `local.zsh`:

```zsh
sdk() {
    unfunction sdk
    [[ -s "$HOME/.sdkman/bin/sdkman-init.sh" ]] && source "$HOME/.sdkman/bin/sdkman-init.sh"
    sdk "$@"
}
```

Source an init eagerly only if you need its commands (e.g. `java`) in every
shell — sdkman's PATH is set by the init script itself.

## After running an installer

Installers (sdkman, nvm, rustup, …) append init lines to `~/.zshrc`,
`~/.bashrc`, or `~/.profile`. This framework redirects `ZDOTDIR` (`zshenv`),
so zsh never reads `~/.zshrc`: appended lines are inert — they cannot pollute
the framework, but the tool stays uninitialized. Migrate them by hand:

1. `tail ~/.zshrc` — see what the installer appended.
2. Translate each line using the tables above (exports → `environment.env`,
   init code and PATH → `local.zsh` or `modules/env.zsh`).
3. Delete the appended lines.
4. Verify `ls -la ~/.zshenv` still points to this framework — an installer
   appending there would write into the tracked file.
5. `reload`, then verify (`nvm --version`, `sdk version`, …).

## Loading order (zshrc)

1. `zshenv` — XDG paths, history
2. `env/local/environment.env` — exports only; modules read toggles at load time
3. `modules/` — `add_to_path`, PAGER/LANG defaults, lazy NVM
4. `themes/prompt.zsh` and `local.zsh` — personal tweaks; can override module defaults
5. `env/local/hosts/<hostname>.env` — per-machine overrides; `add_to_path` available

## Apply and verify

1. Use `export NAME=value` — without `export`, child processes won't see it.
2. Run `reload` (alias `zreload`) or open a new terminal.
3. Verify with `echo $MY_VAR` or `env | grep MY_VAR`.
4. Syntax-check an override: `zsh -n local/environment.env`.

Nothing under `env/local/` is committed. To migrate legacy
`env/development.zsh` or `env/local.zsh`, run `./migrate-env.sh` from here.
