# Makefile for the ZSH configuration project.
# Thin wrappers around ./test.sh, install.sh, and update.sh.

.DEFAULT_GOAL := help
SHELL := /bin/bash

.PHONY: help test all syntax environment modules installer update install lint shellcheck zsh-syntax tools-arch

help: ## Show available targets
	@grep -hE '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) \
		| awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-12s\033[0m %s\n", $$1, $$2}'

test: ## Run full test suite (./test.sh)
	./test.sh

all: test ## Alias for full test suite (./test.sh runs every group)

syntax: ## Syntax checks only
	./test.sh syntax

environment: ## Environment tests only
	./test.sh environment

modules: ## Module tests only
	./test.sh modules

installer: ## Installer tests only
	./test.sh installer

update: ## Run update.sh (pull plugins, refresh config)
	./update.sh

install: ## Run installer against this checkout
	./install.sh

lint: shellcheck syntax ## ShellCheck + zsh syntax checks

shellcheck: ## ShellCheck on supported shell scripts
	@if command -v shellcheck >/dev/null 2>&1; then \
		shellcheck install.sh test.sh update.sh scripts/lib/*.sh env/*.sh; \
	else \
		echo "shellcheck not installed; skipping (CI runs it)"; \
	fi

zsh-syntax: ## zsh -n over every .zsh file
	@set -e; for f in zshrc zshenv modules/*.zsh modules/lib/*.zsh themes/*.zsh; do \
		[ -e "$$f" ] || continue; zsh -n "$$f"; done

tools-arch: ## Install recommended CLI tools on Arch Linux
	sudo pacman -S --needed \
		fzf ripgrep fd zoxide bat \
		atuin jq eza btop git-delta
