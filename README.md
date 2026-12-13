# dotfiles

Personal macOS configuration files and setup automation. The `linux/` folder holds the separate Linux (Arch/Omarchy) setup.

## What's included

| Path                                      | Description                                                                            |
| ----------------------------------------- | -------------------------------------------------------------------------------------- |
| `Brewfile`                                | Homebrew packages, casks, and Mac App Store apps                                       |
| `install.sh`                              | Setup script — installs Brewfile, creates symlinks, installs Cursor extensions         |
| `zsh/.zshrc`                              | Zsh shell configuration                                                                |
| `git/.gitconfig`                          | Git configuration                                                                      |
| `cursor/settings.json`                    | Cursor editor settings                                                                 |
| `cursor/keybindings.json`                 | Cursor keybindings                                                                     |
| `cursor/extensions.txt`                   | Cursor extension list                                                                  |
| `scripts/auto-backup.sh`                  | Daily auto-backup script (exports Brewfile + extensions + .env files, commits, pushes) |
| `scripts/env-backup.sh`                   | Encrypts all `.env` files from `~/Dev/` to iCloud Drive                                |
| `scripts/env-restore.sh`                  | Restores `.env` files from encrypted iCloud backup                                     |
| `com.juancamiloqhz.dotfiles-backup.plist` | macOS LaunchAgent that runs the backup script daily                                    |
| `crontab/README.md`                       | Crontab job documentation                                                              |

## Install (new machine)

```bash
# Install Homebrew
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
echo 'eval "$(/opt/homebrew/bin/brew shellenv)"' >> ~/.zprofile
eval "$(/opt/homebrew/bin/brew shellenv)"

# Clone and run
git clone https://github.com/juancamiloqhz/dotfiles.git ~/Dev/dotfiles
cd ~/Dev/dotfiles && chmod +x install.sh && ./install.sh
```

`install.sh` backs up existing configs, creates symlinks, installs Brewfile packages, and installs Cursor extensions.

## Linux (Arch / Omarchy)

The macOS `install.sh` does not apply on Linux. Use the separate Linux setup:

```bash
git clone https://github.com/juancamiloqhz/dotfiles.git ~/Dev/dotfiles
cd ~/Dev/dotfiles && ./linux/install.sh
```

| Path                          | Description                                                                                       |
| ----------------------------- | ------------------------------------------------------------------------------------------------- |
| `linux/install.sh`            | Installs the pacman packages, then links `linux/bin/*` into `~/.local/bin`                        |
| `linux/packages.txt`          | Arch packages to install (one per line; comments start with `#`)                                  |
| `linux/bin/offload`           | Imports iPhone footage with SHA-256 manifests, backs it up with restic, and shows what is safe to delete from the phone |
| `linux/offload/*.example`     | Example `offload` config and secrets files (placeholders only)                                    |
| `linux/tests/offload-test.sh` | End-to-end test for `offload` in a temp folder                                                    |

Run `./linux/install.sh --links-only` to link the scripts without installing packages. Existing files at the link targets are moved to `~/.dotfiles-backup/<timestamp>/`.

### offload: iPhone footage import and backup

`offload` never deletes or changes anything on the phone. It mounts the phone read-only. You delete clips yourself in the Photos app after `offload status --hash` lists them as safe.

**Phone setup:** in Settings → Photos, set Transfer to Mac or PC to Keep Originals. Plug in the phone, unlock it and tap Trust.

| Command                        | What it does                                                                                     |
| ------------------------------ | ------------------------------------------------------------------------------------------------ |
| `offload mount`                | Mounts the phone's photo library read-only at `~/iphone`. Videos are in `~/iphone/DCIM/101APPLE/` (older: `100APPLE`). |
| `offload unmount`              | Unmounts `~/iphone`. Run it before you unplug the phone.                                         |
| `offload import <episode>`     | Copies the files you pick into `<episode>/originals/`                                            |
| `offload import --vlog`        | Copies the files you pick into `VLOG_ROOT/<year>/`, by recording year                            |
| `offload import ... --from <dir>` | Imports from a folder on the laptop instead of the phone, for example originals downloaded from iCloud.com |
| `offload manifest <folder>...` | Adds `SHA256SUMS` entries for files that have none                                               |
| `offload init`                 | Creates the restic repository (asks first, refuses if one exists)                                |
| `offload backup`               | Backs up the `BACKUP_ROOTS` folders (default: `EPISODES_ROOT` and `VLOG_ROOT`), then runs a quick `restic check` |
| `offload verify [--subset <N%>]` | Reads the whole backup back (or N% of it) and test-restores one file                         |
| `offload find <name>`          | Lists the backed-up files whose name contains `<name>` (any case) and whether they are still on the laptop |
| `offload restore <name>`       | Restores one file from the latest backup (or `--snapshot <ID>`) to `~/Restore/<today>/` (or `--to <dir>`) |
| `offload status [--hash]`      | Lists every phone file: on the laptop, in the backup and verified. Only `--hash` lists the files that are safe to delete |
| `offload help`                 | Prints the workflows below: what to run in each situation, in order (`offload --help` lists every command and flag) |

`import` and `status` mount the phone if it isn't mounted and unmount it when they finish.

#### Workflows

`offload help` prints these recipes in the terminal. Plug in the phone, unlock it and tap Trust if asked. Each command that uses the backup (`backup`, `verify`, `status`, `find`, `restore`) asks 1Password once.

A **snapshot** is restic's record of the backed-up folders at the moment `offload backup` ran. Each backup adds one, uploads only data the repository doesn't have yet, and keeps the older snapshots, so an older version of a file can be restored by its snapshot ID. offload never forgets or prunes snapshots.

offload never deletes anything from the phone. It mounts the phone read-only, and you delete clips yourself in the Photos app.

**1. After recording an episode clip**

```bash
offload mount
offload import <episode>     # for example: offload import E001-robotaxis
offload unmount
```

`<episode>` is a folder in `EPISODES_ROOT` or a path. Pick the clips with x and confirm with Enter. It worked when each clip prints `ok, sha256 ...` and a summary table for the episode's `media.md` follows; `unmount` then prints `Safe to unplug.`

**2. After recording a personal vlog**

```bash
offload import --vlog
# or, for originals downloaded from iCloud.com as "Unmodified Original":
offload import --vlog --from ~/Downloads/<folder>
```

`import --vlog` mounts the phone itself and unmounts it when it finishes. It worked when each file prints `ok, sha256 ...`; the copies are in `VLOG_ROOT/<year>/`.

**3. Routine backup, after imports**

```bash
offload backup && offload verify --subset 10%
```

`backup` saves a new snapshot, then runs a quick `restic check`. `verify --subset 10%` reads a random 10% of the repository data and test-restores one file. It worked when `backup` prints `Backup done.` and `verify` prints `Restored copy matches SHA256SUMS` and `Subset verify of snapshot ... passed`. That is two 1Password approvals, one per command. A subset verify never marks a snapshot as verified, so it never makes a file count as safe to delete.

**4. Before freeing space on the phone**

```bash
offload backup
offload verify
offload status --hash
```

A subset verify reads only part of the data, so a damaged pack outside that part goes unnoticed. Only a full `offload verify` reads every byte of the backup back and records the snapshot as verified, and `status` marks a file as verified only when it is in that snapshot. `status --hash` then reads every phone file over USB and compares it, and the laptop copy, with the manifest. Both are slow. It worked when `verify` prints `Verified snapshot ...` and `status --hash` ends with `Safe to delete from the phone: N files` and lists them.

Delete only the listed files, by hand in the Photos app, then empty Recently Deleted. iCloud Photos is sync, not a backup: deleting a clip on the phone deletes it from iCloud too.

**5. Getting a file back**

```bash
offload find <name>
offload restore <name>
offload restore <name> --snapshot <ID>    # an older version; the ID comes from find
offload restore <name> --to <dir>         # into <dir>/<today>/ instead of ~/Restore/<today>/
```

`find` lists each backed-up version of the matching files with its snapshot ID and whether the file is still on the laptop. `restore` writes the file from the latest snapshot (or `--snapshot <ID>`) to `~/Restore/<today>/<name>` and never overwrites a file. It worked when it prints `Restored to ...` and then `Matches the SHA256SUMS entry ...`, or `No manifest entry` with the file's SHA-256 when the original folder has no entry for it.

**Troubleshooting**

- **A clip doesn't show over USB.** With Optimize iPhone Storage on, the original may be only in iCloud. Open the clip in Photos, tap Edit, wait for it to load, tap Cancel, then run the import again. Or download it from iCloud.com and use `--from`.
- **The 1Password prompt was dismissed or timed out.** offload asks before it uses the backup, so it stopped without changing anything there. Run the same command again.
- **restic says "repository is already locked" after a crash or power loss.** offload has no unlock command; run restic directly, with the secrets from 1Password. First make sure no offload or restic is running (`pgrep -a restic` prints nothing). Then:

  ```bash
  op run --env-file ~/.config/offload/secrets.env -- \
    restic -r <RESTIC_REPOSITORY> -o s3.region=auto unlock
  ```

  Use the `RESTIC_REPOSITORY` value from `~/.config/offload/config`, and your `SECRETS_FILE` and `S3_REGION` if you set them (offload passes `-o s3.region=...` only for `s3:` repositories). Without `--remove-all`, `restic unlock` removes only stale locks. Then run the offload command again.
- **"No iPhone detected", or the phone is not mounted.** Unlock the phone, tap Trust, check the cable, then run `offload unmount` and `offload mount`.
- **The Videos folder is not found.** `offload mount` points to `~/iphone/DCIM/101APPLE`, but the folder may be `100APPLE` or another number: run `ls ~/iphone/DCIM`. `import` and `status` read every folder in `DCIM`, so you don't need the name.

#### Commands in detail

**Importing:** run `offload import <episode>`, for example `offload import E001-robotaxis`, or `offload import --vlog`. It asks whether to include photos, shows the newest files first with date, size and kind, and lets you tick the ones to copy (x selects, Enter confirms, Esc cancels). Live Photo video parts are hidden unless you include photos. Files already anywhere under `EPISODES_ROOT` or `VLOG_ROOT` are marked "✓ imported". Each file is copied as `YYYYMMDD_HHMMSS_<phone name>` using the recording date. The phone file is read once: the same bytes are written to a `.partial` file and hashed, then the copy is hashed again. Only a copy whose hashes match is renamed into place, and an existing file is never overwritten. The tool checks for free space first and prints a summary table for the episode's `media.md`. `<episode>` is a folder under `EPISODES_ROOT` or a path.

**Importing from a folder:** for clips that are only in iCloud, download them on iCloud.com with Download → Unmodified Original, then run `offload import <episode> --from ~/Downloads/<folder>` (or `offload import --vlog --from ...`). It works like a phone import, with the same picker, names, `SHA256SUMS` entries and skipping of files already in the destination, but reads the folder and its subfolders instead of the phone (hidden files are skipped). A browser sets a download's modification time to the download time, so offload takes the recording time from the file's metadata: Apple's creation date or `creation_time` (ffprobe) for videos, `DateTimeOriginal` (exiftool) for photos. The copy is named by that time and gets it as its modification time. A file without a recording time is named by its modification time, with a warning that this may be the download time. Files in the folder are only read: never changed, moved or deleted. The folder must not be inside, or contain, `EPISODES_ROOT` or `VLOG_ROOT`.

**Manifests:** after each verified copy, `import` appends `<sha256>  <file name>` to `SHA256SUMS` in the destination folder, so `cd <folder> && sha256sum -c SHA256SUMS` checks every file there. For footage imported before manifests existed, run `offload manifest <folder>` (an episode name means its `originals/` folder). It hashes every file in the folder (not subfolders), adds entries for files that have none, never rewrites an existing entry, and reports loudly, with a nonzero exit, when a file no longer matches its entry.

**Backup:** `offload backup` runs `restic backup` of the `BACKUP_ROOTS` folders with the tag `offload`, skipping `.*.partial` files and the contents of every folder named in `BACKUP_EXCLUDES` (default: `derived`, the folders of reproducible copies such as proxies and renders, at any depth), then `restic check`. Such a folder is kept in the snapshot, empty; a file with that name is backed up. Without `BACKUP_ROOTS` it backs up `EPISODES_ROOT` and `VLOG_ROOT`; set it to back up the whole media workspace, for example `~/Videos/Prisma-Media` with its `library/` next to `episodes/`. A folder that doesn't exist is skipped with a notice, a folder inside another one is backed up with it, and offload warns when `EPISODES_ROOT` or `VLOG_ROOT` exists but is not inside any of them. It prints the snapshot ID and a summary. If the check fails, the snapshot is still saved: offload says so and tells you to run `offload verify`. offload never forgets, prunes or deletes snapshots.

**Verify:** `offload verify` runs `restic check --read-data`, which downloads and checks the whole repository (R2 charges no egress fee, but it takes as long as the download). Then it picks a random file from the latest snapshot that has a `SHA256SUMS` entry (in any folder under `BACKUP_ROOTS`, `EPISODES_ROOT` or `VLOG_ROOT`), restores it with `restic dump` and compares its SHA-256 with the manifest. Every such file is equally likely (`shuf`), and the output says how many there were to pick from: files without an entry, such as `SHA256SUMS` itself or editing project files, are never picked. On success it writes the time and snapshot ID to `~/.local/state/offload/verified`, the record `status` uses for the Verified column.

`offload verify --subset 5%` is for routine runs: it runs `restic check --read-data-subset 5%`, which reads a random 5% of the data, then does the same restore test. It reports the result but never changes the verified record, so it cannot make a file look safe to delete. **Run a full `offload verify` before any big deletion from the phone.**

**Find:** `offload find <name>` runs `restic find --ignore-case` over the offload snapshots and lists every file whose name contains `<name>`, for example `offload find img_0412`. `<name>` is matched literally, so `*` and `[` are ordinary characters. Each version of a file (same path, size and modification time) is listed once, with the newest snapshot that has it, the backup time, how many snapshots have it, its size, and whether that path is on the laptop now (`exists`, `size differs` or `missing`). It exits nonzero when nothing matches.

**Restore:** `offload restore <name>` restores one file from the latest offload snapshot. `<name>` is matched like `find`, but only in that snapshot; `--snapshot <ID>` (an ID from `find`) picks another one. If several files match, it lets you pick one on a terminal; otherwise it lists them and asks for a longer name or the full path with `--path <path>`. It writes the file with `restic dump` to `~/Restore/<YYYY-MM-DD>/<name>`, where the date is the day you restore (`--to <dir>` replaces `~/Restore`). It writes to a `.partial` file first, then renames it, and refuses to overwrite an existing file. The restored file gets the modification time stored in the snapshot. If the file's original folder on the laptop has a `SHA256SUMS` entry for that name, offload compares the restored file with it and reports a match, or a mismatch loudly with a nonzero exit (the file is kept). Otherwise it says there is no manifest entry and prints the file's SHA-256.

**Safe to delete:** `offload status` and `offload status --hash` show each phone file (videos, or photos too with the same prompt or `--photos`) with its recording date and size, and:

- **Laptop:** a copy is under `EPISODES_ROOT`, `VLOG_ROOT` or a `BACKUP_ROOTS` folder, has a `SHA256SUMS` entry and the phone file's size.
- **Backup:** the copy is in the latest offload snapshot with the same size and modification time.
- **Verified:** the copy is in the snapshot of the last successful `offload verify`.
- **Hash** (only with `--hash`): the phone file, read over USB, and the laptop copy both match the manifest. This is slow, but it proves the phone copy matches, which matters for older clips copied by other means.

Only `offload status --hash` lists files as safe to delete: a file is safe when all columns, Hash included, are ok. Photos deletes both halves of a Live Photo, so they count only when both halves are safe. Plain `offload status` is quick, but a laptop copy that was damaged without changing its size or date still looks fine there. So it shows the same columns, calls a file with every column ok "backed up (run status --hash before deleting)", and ends with how many files are backed up and verified. Run `offload status --hash` before you delete anything from the phone. The status output also reminds you:

- With Optimize iPhone Storage on, some clips are kept only in iCloud and don't show over USB.
- iCloud Photos is sync, so deleting a clip on the phone deletes it from iCloud too.
- Deleting is done by hand in the Photos app.

#### Config

`~/.config/offload/config` holds `KEY=VALUE` lines (see [`linux/offload/config.example`](linux/offload/config.example)). offload parses it and never runs it: only `~` and `$HOME` are expanded, and an unknown key is an error. Create it with `chmod 600`; it is not in this repo.

Each key takes one value, except `BACKUP_ROOTS` and `BACKUP_EXCLUDES`: repeat them, one value per line, for example to back up the whole media workspace without its `derived/` and `cache/` folders:

```bash
BACKUP_ROOTS=~/Videos/Prisma-Media
BACKUP_ROOTS=~/Videos/Personal-Vlog
BACKUP_EXCLUDES=derived
BACKUP_EXCLUDES=cache
```

An empty `BACKUP_EXCLUDES=` line skips no folder.

| Key                 | Default                             | Meaning                                                                     |
| ------------------- | ----------------------------------- | --------------------------------------------------------------------------- |
| `EPISODES_ROOT`     | `~/Videos/Prisma-Media/episodes`    | Episode folders                                                             |
| `VLOG_ROOT`         | `~/Videos/Personal-Vlog`            | Vlog footage, one folder per year                                           |
| `RESTIC_REPOSITORY` | none                                | restic repository. For R2: `s3:https://<ACCOUNT_ID>.r2.cloudflarestorage.com/<BUCKET>` |
| `SECRETS_FILE`      | `~/.config/offload/secrets.env`     | 1Password references for restic                                             |
| `S3_REGION`         | `auto`                              | Passed to restic as `-o s3.region=...` for `s3:` repositories               |
| `BACKUP_ROOTS`      | `EPISODES_ROOT` and `VLOG_ROOT`     | A folder for `offload backup`. One folder per line: repeat the key for each one |
| `BACKUP_EXCLUDES`   | `derived`                           | A folder name (not a path) whose contents `backup` skips anywhere under `BACKUP_ROOTS`. One per line |

#### Secrets and 1Password

`SECRETS_FILE` holds only 1Password references, never values (see [`linux/offload/secrets.env.example`](linux/offload/secrets.env.example)):

```bash
AWS_ACCESS_KEY_ID=op://<vault>/offload-r2/access_key_id
AWS_SECRET_ACCESS_KEY=op://<vault>/offload-r2/secret_access_key
RESTIC_PASSWORD=op://<vault>/offload-restic/password
```

Each command that uses the repository (`init`, `backup`, `verify`, `find`, `restore`, `status`) asks 1Password once. offload checks its arguments, then runs itself again as `op run --no-masking --env-file "$SECRETS_FILE" -- offload ...`, so all restic calls of that command share one approval. This matters for `backup`: an approval asked for after a long upload can time out. In that second run, offload unexports the values at once and passes them only to restic, so ffprobe, jq and the other tools never see them. The values are never written to disk or printed, and they never reach your shell. `--no-masking` keeps the terminal attached for progress and prompts. offload refuses a secrets file with a line that is not an `op://` reference. The 1Password CLI must be signed in, for example through the desktop app (Settings → Developer → Integrate with 1Password CLI).

#### Cloudflare R2

restic's documentation for S3-compatible storage (restic 0.19) says to use `s3:https://server/bucket`, and that the region comes from `AWS_DEFAULT_REGION` or `-o s3.region=...` (default `us-east-1`). R2's region is `auto`, so offload passes `-o s3.region=auto` for `s3:` repositories (change it with `S3_REGION`). For endpoints other than Amazon and Google, restic uses path-style bucket access by default, which R2 supports. Create the bucket in the R2 dashboard first, and an R2 API token with Object Read & Write on that bucket only.

#### First setup

1. Install the packages: `sudo pacman -S restic jq 1password-cli` (or `./linux/install.sh`).
2. In the R2 dashboard, create the bucket `<BUCKET>` and an API token with Object Read & Write on that bucket only. Note the Access Key ID, the Secret Access Key and the account ID.
3. In 1Password, create an item `offload-r2` with the fields `access_key_id` and `secret_access_key`, and a password item `offload-restic` with a long generated password in its `password` field. Without that password the backup cannot be read, so keep your 1Password Emergency Kit safe.
4. Create the config and secrets files from the examples, fill in the account ID and the vault name, and restrict them:
   ```bash
   mkdir -p ~/.config/offload
   cp linux/offload/config.example ~/.config/offload/config
   cp linux/offload/secrets.env.example ~/.config/offload/secrets.env
   chmod 600 ~/.config/offload/config ~/.config/offload/secrets.env
   ```
5. Run `offload init`, then `offload backup`, then `offload verify`.
6. Run `offload status` to see what is backed up, then `offload status --hash` to see what is safe to delete from the phone.

#### Testing

`bash linux/tests/offload-test.sh` runs every command end to end in a temp folder, with a fake phone and a local restic repository. These options exist for tests:

- `OFFLOAD_PHONE_DIR=<dir>` uses `<dir>/DCIM` instead of mounting the phone.
- `OFFLOAD_SECRETS=env` takes `RESTIC_PASSWORD` (and the R2 keys) from the environment instead of 1Password.
- `import --all` or `import --files <name,...>` picks files without the picker and skips the prompts. `import --list` prints the list.
- `init --yes` skips the confirmation.
- `OFFLOAD_RANDOM_SEED=<number>` makes the file `verify` picks for its restore test repeatable: the same seed and the same candidate files give the same pick.

The test exits 77 (skipped) if restic is not installed, after it runs every step that doesn't need restic.

## Secrets management

**Shell tokens** (e.g. `GITHUB_REGISTRY_TOKEN`) live in `~/.secrets`, which is sourced by `.zshrc` but never committed to git.

**Project `.env` files** are backed up automatically by `scripts/env-backup.sh`. It scans `~/Dev/` for all `.env*` files, encrypts them with `openssl aes-256-cbc`, and stores the archive in iCloud Drive (`~/Library/Mobile Documents/com~apple~CloudDocs/Backups/env-backup.enc`).

The job exits with an error if the encrypted archive cannot be updated. Check
the log after setup to confirm that the LaunchAgent can write to iCloud Drive;
a successful Git commit does not prove that the secret backup succeeded.

```bash
# Manual backup
bash scripts/env-backup.sh

# Restore on a new machine (skips files that already exist)
bash scripts/env-restore.sh

# Restore and overwrite existing files
bash scripts/env-restore.sh --force
```

The passphrase is read from `ENV_BACKUP_PASSPHRASE` in `~/.secrets`. On restore, if not set, it will prompt interactively.

## SSH keys

Generated fresh per machine (not backed up).

```bash
ssh-keygen -t ed25519 -C "juancamiloqhz@gmail.com"
eval "$(ssh-agent -s)"
ssh-add ~/.ssh/id_ed25519
pbcopy < ~/.ssh/id_ed25519.pub
# Add at https://github.com/settings/keys
```

## Maintenance

```bash
# After installing new apps
brew bundle dump --file=~/Dev/dotfiles/Brewfile --force

# After changing Cursor extensions
cursor --list-extensions > ~/Dev/dotfiles/cursor/extensions.txt

# After changing tracked configuration — review before committing
cd ~/Dev/dotfiles
git status --short
git add <reviewed-files>
git commit -m "update configs"
git push
```

## Auto-backup

A LaunchAgent runs `scripts/auto-backup.sh` daily at 12:00 noon. If the machine is asleep, macOS runs it on the next wake.

**What it does:**

1. Re-exports `Brewfile` via `brew bundle dump`
2. Re-exports Cursor extensions to `cursor/extensions.txt`
3. Encrypts all `.env` files from `~/Dev/` to iCloud Drive
4. Commits and pushes only the generated `Brewfile` and Cursor extension list

Manual configuration changes are deliberately left for review. The job exits
nonzero and records `finished with errors` when any backup component fails.

**Logs:** `~/.local/share/dotfiles-backup/backup.log`

**Check status:**

```bash
launchctl list | grep dotfiles
tail -20 ~/.local/share/dotfiles-backup/backup.log
```

**Disable/enable:**

```bash
launchctl unload ~/Library/LaunchAgents/com.juancamiloqhz.dotfiles-backup.plist
launchctl load   ~/Library/LaunchAgents/com.juancamiloqhz.dotfiles-backup.plist
```

## New machine checklist

1. Install Homebrew
2. Clone repo and run `./install.sh`
3. Add `ENV_BACKUP_PASSPHRASE="..."` to `~/.secrets`
4. Run `bash scripts/env-restore.sh` to restore all `.env` files
5. Generate SSH keys and add to GitHub
6. Set up crontab jobs (see `crontab/README.md`)
7. Sign into apps manually: 1Password, Cursor, Raycast, Slack, Figma
