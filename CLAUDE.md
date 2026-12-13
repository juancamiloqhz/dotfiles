# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repo is

macOS dotfiles — config files, an install script, a Brewfile, and a daily auto-backup system. Everything is symlinked from this repo to its expected location on disk.

## Key commands

```bash
# Full setup (symlinks, brew, cursor extensions, LaunchAgent)
./install.sh

# Manual backup (same thing the LaunchAgent runs daily at noon)
bash scripts/auto-backup.sh

# End-to-end backup health check without committing or pushing
DOTFILES_AUTO_BACKUP_SKIP_GIT=true bash scripts/auto-backup.sh

# Re-export after installing new brew packages
brew bundle dump --file=~/Dev/dotfiles/Brewfile --force

# Re-export after changing Cursor extensions
cursor --list-extensions > ~/Dev/dotfiles/cursor/extensions.txt

# Check LaunchAgent status
launchctl list | grep dotfiles

# View backup log
tail -20 ~/.local/share/dotfiles-backup/backup.log

# Verify encrypted backup and restore in an isolated temp directory
bash scripts/test-env-backup.sh

# End-to-end test of linux/bin/offload in a temp directory (fake phone, local restic repo)
bash linux/tests/offload-test.sh

```

## Architecture

- **`install.sh`** — idempotent setup script. Creates symlinks (backing up existing files), loads the LaunchAgent, runs `brew bundle`, and installs Cursor extensions. Safe to re-run.
- **`scripts/auto-backup.sh`** — run daily by the LaunchAgent. Re-exports Brewfile and Cursor extensions, runs env-backup, and only auto-commits those two generated snapshots. Manual configuration is never auto-staged. The job exits nonzero if any component fails.
- **`scripts/env-backup.sh`** — finds all `.env*` files under `~/Dev/`, encrypts them into a validated archive with openssl, then atomically publishes it to iCloud Drive while retaining the previous generation. Passphrase comes from `ENV_BACKUP_PASSPHRASE` in `~/.secrets`.
- **`scripts/env-restore.sh`** — decrypts the iCloud archive, rejects unsafe archive paths, and restores `.env` files to `~/Dev/`. Skips existing files unless `--force` is passed.
- **`com.juancamiloqhz.dotfiles-backup.plist`** — macOS LaunchAgent definition. Gets symlinked into `~/Library/LaunchAgents/` by install.sh. Runs the backup script at noon; if asleep, runs on wake.
- **`iterm2/install.sh`** — standalone installer for iTerm2 + Cobalt2 theme. Installs Oh My Zsh, Powerline fonts, Cobalt2 ZSH theme, tmux, and it2 CLI. Called automatically by the main install.sh. The iTerm2 JSON profile must be imported manually.
- **`iterm2/juancamiloqhz-cobalt2.json`** — pre-configured iTerm2 profile with Cobalt2 colors, Menlo Regular 15 font, Powerline glyphs, and word-navigation key mappings.
- **`linux/install.sh`** — Linux (Arch/Omarchy) counterpart to `install.sh`; it does not run on macOS. Installs the packages in `linux/packages.txt` with pacman (needs sudo) and symlinks `linux/bin/*` into `~/.local/bin`, backing up conflicts like the macOS script. `--links-only` skips packages. The Linux side has no LaunchAgent, Brewfile or Cursor symlinks.
- **`linux/bin/offload`** — iPhone footage import and backup. `offload mount`/`unmount` mount the phone read-only with `ifuse` at `~/iphone`. `offload import <episode>` (or `--vlog`; `--from <dir>` reads a local folder, such as iCloud.com downloads, instead of the phone) copies picked files into `<episode>/originals` (or `VLOG_ROOT/<year>`) as `YYYYMMDD_HHMMSS_<phone name>`, verifies each copy by SHA-256 and appends it to `SHA256SUMS`. `manifest`, `init`, `backup`, `verify`, `find`, `restore` and `status` manage manifests and a restic repository; `backup` backs up the `BACKUP_ROOTS` folders (a repeatable config key; default `EPISODES_ROOT` and `VLOG_ROOT`), skipping `.*.partial` files and the contents of folders named in `BACKUP_EXCLUDES` (repeatable; default `derived`); only `status --hash` lists files as safe to delete, and only a full `verify` (not `--subset`) writes the verified record; a command that needs the repository runs itself again once under `op run --env-file` (one 1Password approval per command) and passes the secrets only to restic, so they never touch disk. Config is `~/.config/offload/config` (parsed, never sourced; examples in `linux/offload/`). `offload help` prints the workflow recipes from the README's Workflows section (keep the two in step, within 80 columns); `offload` alone and `--help` print the usage. It never deletes from the phone, and never forgets or prunes snapshots.

## Symlink mapping

| Repo path                                 | Symlinked to                                                 |
| ----------------------------------------- | ------------------------------------------------------------ |
| `zsh/.zshrc`                              | `~/.zshrc`                                                   |
| `git/.gitconfig`                          | `~/.gitconfig`                                               |
| `cursor/settings.json`                    | `~/Library/Application Support/Cursor/User/settings.json`    |
| `cursor/keybindings.json`                 | `~/Library/Application Support/Cursor/User/keybindings.json` |
| `com.juancamiloqhz.dotfiles-backup.plist` | `~/Library/LaunchAgents/`                                    |

## Secrets

Secrets are **not** stored in this repo. The `.zshrc` sources `~/.secrets` (a local-only file) for shell tokens. Project `.env` files are encrypted and backed up to iCloud Drive by `scripts/env-backup.sh`; the passphrase is `ENV_BACKUP_PASSPHRASE` in `~/.secrets`.

## Conventions

- Paths assume the repo lives at `~/Dev/dotfiles`. The LaunchAgent plist hardcodes this; repository scripts derive their paths at runtime.
- Shell scripts use `set -euo pipefail`.
- `install.sh` uses a `link_file` helper that checks for existing symlinks before acting and backs up conflicts to `~/.dotfiles-backup/<timestamp>/`.
