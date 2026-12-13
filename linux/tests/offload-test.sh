#!/usr/bin/env bash
# End-to-end test for linux/bin/offload. Everything happens in a temp folder:
# a fake DCIM folder instead of the phone, a local restic repository, secrets
# from the environment instead of 1Password, and HOME inside the temp folder so
# no real folder is touched. Exits 77 (skipped) when restic is not installed,
# after running every step that does not need it.
set -euo pipefail

OFFLOAD="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/bin/offload"
T=$(mktemp -d)
cleanup() { rm -rf -- "$T"; }
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

for c in ffmpeg ffprobe exiftool jq sha256sum; do
  command -v "$c" >/dev/null || { echo "offload-test: $c is required" >&2; exit 1; }
done
HAVE_RESTIC=0
if command -v restic >/dev/null; then HAVE_RESTIC=1; fi

export HOME="$T/home" TZ=UTC
unset XDG_CONFIG_HOME XDG_STATE_HOME XDG_CACHE_HOME RESTIC_REPOSITORY RESTIC_PASSWORD_FILE RESTIC_PASSWORD_COMMAND
export OFFLOAD_PHONE_DIR="$T/phone" OFFLOAD_SECRETS=env RESTIC_PASSWORD=offload-test-only
EP="$T/media/episodes"
mkdir -p "$HOME/.config/offload" "$EP/E001-test" "$EP/E000-old/originals"
cat > "$HOME/.config/offload/config" <<EOF
# offload test config
EPISODES_ROOT=$EP
VLOG_ROOT="~/vlog"
RESTIC_REPOSITORY=$T/restic-repo
EOF
chmod 600 "$HOME/.config/offload/config"
cd "$T"

fail() { printf '%s\n' "${OUT:-}" >&2; printf 'FAIL: %s\n' "$*" >&2; exit 1; }
ok() { printf 'ok - %s\n' "$*"; }
# Run offload without a terminal (no prompts); keep its output in OUT.
run() { set +e; OUT=$("$OFFLOAD" "$@" < /dev/null 2>&1); RC=$?; set -e; }
expect_ok() { run "$@"; [ "$RC" -eq 0 ] || fail "offload $* exited $RC"; }
expect_fail() { run "$@"; [ "$RC" -ne 0 ] || fail "offload $* should have failed"; }
has() { grep -qF -- "$1" <<< "$OUT" || fail "output lacks: $1"; }
lacks() { ! grep -qF -- "$1" <<< "$OUT" || fail "output has: $1"; }
# The status or list line of one phone file must contain $2.
row_has() { grep -E "^$1 " <<< "$OUT" | grep -qF -- "$2" || fail "line for $1 lacks: $2"; }
safe_count() { has "Safe to delete from the phone: $1 files"; }
# Plain status (no --hash) never lists files as safe to delete.
backed_count() {
  lacks "Safe to delete"
  has "Backed up and verified: $1 files"
  has "Run offload status --hash before deleting"
}
check_sums() { (cd "$1" && sha256sum -c --quiet SHA256SUMS) || fail "sha256sum -c in $1"; }

D="$T/phone/DCIM"
mkdir -p "$D/100APPLE" "$D/101APPLE"
mkmov() {  # file, Apple creation date, colour
  ffmpeg -v error -nostdin -f lavfi -i "color=c=$3:s=16x16:d=0.2" -c:v mpeg4 \
    -movflags use_metadata_tags -metadata "com.apple.quicktime.creationdate=$2" -y "$1"
}
mkmov "$D/100APPLE/IMG_0001.MOV" 2026-11-13T09:59:17-0500 black
mkmov "$D/100APPLE/IMG_0002.MOV" 2025-12-31T23:30:00-0500 blue
mkmov "$D/100APPLE/IMG_0003.MOV" 2026-11-14T10:00:00-0500 green  # Live Photo motion
printf 'not a real HEIC\n' > "$D/100APPLE/IMG_0003.HEIC"          # named by file time
touch -d '2026-11-14 10:00:00' "$D/100APPLE/IMG_0003.HEIC"
ffmpeg -v error -nostdin -f lavfi -i color=c=red:s=16x16 -frames:v 1 -y "$D/100APPLE/IMG_0004.JPG"
exiftool -q -overwrite_original '-DateTimeOriginal=2026:11:15 08:15:30' "$D/100APPLE/IMG_0004.JPG"
mkmov "$D/101APPLE/IMG_0005.MOV" 2026-11-20T18:45:00-0500 red
mkmov "$D/101APPLE/IMG_0006.MOV" 2026-10-01T12:00:00-0500 white
# An older clip copied by other means: plain name, no manifest.
OLD="$EP/E000-old/originals"
cp "$D/101APPLE/IMG_0006.MOV" "$OLD/IMG_0006.MOV"

# 1. The list hides photos and Live Photo motion, and marks copies.
expect_ok import E001-test --list
has "100APPLE/IMG_0001.MOV"
lacks "IMG_0003"
lacks "IMG_0004"
row_has 101APPLE/IMG_0006.MOV "✓ imported"
grep -E '^100APPLE/IMG_0001.MOV ' <<< "$OUT" | grep -qv "imported" || fail "IMG_0001 marked too early"
ok "list hides photos and Live Photo motion, marks copies"

# 2. Import into an episode, named by recording date, with a manifest.
E="$EP/E001-test/originals"
expect_ok import E001-test --files IMG_0001.MOV,101APPLE/IMG_0005.MOV
cmp "$D/100APPLE/IMG_0001.MOV" "$E/20261113_095917_IMG_0001.MOV"
cmp "$D/101APPLE/IMG_0005.MOV" "$E/20261120_184500_IMG_0005.MOV"
[ "$(stat -c %Y "$E/20261113_095917_IMG_0001.MOV")" = "$(stat -c %Y "$D/100APPLE/IMG_0001.MOV")" ] \
  || fail "modification time not kept"
has "| IMG_0001.MOV | 20261113_095917_IMG_0001.MOV | 2026-11-13 09:59:17 |"
check_sums "$E"
[ "$(wc -l < "$E/SHA256SUMS")" -eq 2 ] || fail "expected 2 manifest lines"
ok "episode import: names, mtime, summary table, sha256sum -c"

expect_fail import E001-test --files IMG_0003.MOV
has "need --photos"
expect_ok import E001-test --photos --files IMG_0003.HEIC,IMG_0003.MOV
[ -f "$E/20261114_100000_IMG_0003.HEIC" ] && [ -f "$E/20261114_100000_IMG_0003.MOV" ] \
  || fail "Live Photo pair not imported"
check_sums "$E"
ok "Live Photo pair needs --photos and imports both halves"

cp "$E/SHA256SUMS" "$T/sums.before"
expect_ok import E001-test --files IMG_0001.MOV
has "skipped (already in originals)"
cmp "$E/SHA256SUMS" "$T/sums.before"
ok "importing again skips and leaves the manifest alone"

# 3. Vlog import goes to VLOG_ROOT/<recording year>.
V="$HOME/vlog/2025"
expect_ok import --vlog --files IMG_0002.MOV
cmp "$D/100APPLE/IMG_0002.MOV" "$V/20251231_233000_IMG_0002.MOV"
check_sums "$V"
expect_ok import --vlog --list
row_has 100APPLE/IMG_0002.MOV "✓ imported"
row_has 100APPLE/IMG_0001.MOV "✓ imported"
[ -z "$(find "$EP" "$HOME/vlog" -name '.*.partial')" ] || fail ".partial left behind"
ok "vlog import into the year folder; marks find both roots"

# 4. manifest adds missing entries, never rewrites, and reports mismatches.
expect_ok manifest E000-old
has "IMG_0006.MOV: added"
check_sums "$OLD"
cp "$OLD/SHA256SUMS" "$T/old.before"
expect_ok manifest "$OLD"
has "0 added, 1 matched"
cmp "$OLD/SHA256SUMS" "$T/old.before"
M="$T/misc"
mkdir -p "$M"
printf 'one\n' > "$M/a.txt"
printf 'two\n' > "$M/b.txt"
printf '%064d  a.txt\n' 0 > "$M/SHA256SUMS"
expect_fail manifest "$M"
has "MISMATCH: $M/a.txt"
has "b.txt: added"
[ "$(head -n1 "$M/SHA256SUMS")" = "$(printf '%064d  a.txt' 0)" ] || fail "wrong entry was rewritten"
[ "$(wc -l < "$M/SHA256SUMS")" -eq 2 ] || fail "b.txt entry missing"
ok "manifest: adds, keeps existing entries, reports mismatch loudly"

# 5. Before a backup nothing is safe; --hash compares phone and laptop.
expect_ok status --hash
safe_count 0
row_has 100APPLE/IMG_0001.MOV "ok"
row_has 101APPLE/IMG_0006.MOV "ok"
has "Optimize iPhone Storage"
expect_ok status
backed_count 0
expect_fail verify --subset abc
has "--subset takes a percentage"
expect_fail verify --subset 0%
expect_fail verify --subset 101%
ok "status before backup: nothing safe; plain status has no safe list; bad --subset refused"

# 6. init, backup and verify against a local repository.
if [ "$HAVE_RESTIC" -eq 1 ]; then
  expect_ok init --yes
  expect_fail init --yes
  has "already exists"
  printf 'half a copy' > "$E/.20261201_000000_IMG_9999.MOV.partial"
  expect_ok backup
  has "Backup done"
  restic -r "$T/restic-repo" ls latest | grep -q '\.partial' && fail ".partial file was backed up"
  rm -f "$E/.20261201_000000_IMG_9999.MOV.partial"
  VERIFIED="$HOME/.local/state/offload/verified"
  expect_ok verify --subset 50%
  has "restic check --read-data-subset 50%"
  has "Restored copy matches SHA256SUMS"
  has "verified record for status was not changed"
  [ ! -e "$VERIFIED" ] || fail "subset verify wrote the verified record"
  expect_ok status --hash
  safe_count 0
  expect_ok verify
  has "restic check --read-data)"
  has "Restored copy matches SHA256SUMS"
  grep -qE '^snapshot=[0-9a-f]{64}$' "$VERIFIED" || fail "no verified state"
  cp "$VERIFIED" "$T/verified.before"
  expect_ok verify --subset=25%
  has "Restored copy matches SHA256SUMS"
  cmp "$VERIFIED" "$T/verified.before" || fail "subset verify changed the verified record"
  ok "init refuses an existing repo; backup skips .partial; subset verify leaves the record alone; verify restores a file"

  # 7. Imported, in the manifest, backed up and verified: safe.
  expect_ok status
  backed_count 4
  row_has 100APPLE/IMG_0001.MOV "backed up (run status --hash before deleting)"
  expect_ok status --photos
  backed_count 6
  row_has 100APPLE/IMG_0004.JPG "not imported"
  expect_ok status --hash
  safe_count 4
  row_has 100APPLE/IMG_0001.MOV "yes"
  has "  100APPLE/IMG_0001.MOV  ("
  ok "status: backed up and verified files; only --hash lists them as safe"
fi

# 8. A corrupted laptop copy (same size) is not safe, and --hash flags it.
F="$E/20261120_184500_IMG_0005.MOV"
size=$(stat -c %s "$F")
mtime=$(stat -c %Y "$F")
printf 'X' | dd of="$F" bs=1 seek=200 conv=notrunc status=none
[ "$(stat -c %s "$F")" = "$size" ] || fail "corruption changed the size"
if [ "$HAVE_RESTIC" -eq 1 ]; then
  expect_ok status
  row_has 101APPLE/IMG_0005.MOV "changed since"
  backed_count 3
fi
expect_fail status --hash
row_has 101APPLE/IMG_0005.MOV "LAPTOP DIFFERS"
has "do not match SHA256SUMS"
# Same corruption with the old date put back: only --hash can tell.
touch -d "@$mtime" "$F"
expect_fail status --hash
row_has 101APPLE/IMG_0005.MOV "LAPTOP DIFFERS"
if [ "$HAVE_RESTIC" -eq 1 ]; then safe_count 3; fi
ok "corrupted laptop copy: not safe, --hash flags it"

# 9. A new phone file is neither imported nor backed up.
mkmov "$D/101APPLE/IMG_0007.MOV" 2026-12-01T09:00:00-0500 yellow
expect_ok status
row_has 101APPLE/IMG_0007.MOV "not imported"
lacks "  101APPLE/IMG_0007.MOV  ("
lacks "Safe to delete"
ok "new phone file shows as not imported"

# Fake tools for the 1Password tests. The fake op logs each call and supplies
# a value for every op:// line of the env file; nothing talks to 1Password.
mkdir -p "$T/fake-op" "$T/fail-check"
cat > "$T/fake-op/op" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "$FAKE_OP_LOG"
[ "$1" = run ] || exit 1
shift
envfile=""
while [ $# -gt 0 ]; do
  case $1 in
    --env-file) envfile=$2; shift 2 ;;
    --no-masking) shift ;;
    --) shift; break ;;
    *) exit 1 ;;
  esac
done
while IFS= read -r line; do
  case $line in
    RESTIC_PASSWORD=op://*) export RESTIC_PASSWORD=offload-test-only ;;
    [A-Z]*=op://*) export "${line%%=*}=fake-value" ;;
  esac
done < "$envfile"
exec "$@"
EOF
# jq stand-in that records whether it was given the restic password.
cat > "$T/fake-op/jq" <<EOF
#!/usr/bin/env bash
if [ -n "\${RESTIC_PASSWORD:-}" ]; then echo leaked >> "$T/leaked"; fi
exec $(command -v jq) "\$@"
EOF
# restic stand-in whose check always fails.
cat > "$T/fail-check/restic" <<EOF
#!/usr/bin/env bash
for a in "\$@"; do if [ "\$a" = check ]; then echo "fake check failure" >&2; exit 1; fi; done
exec $(command -v restic) "\$@"
EOF
chmod +x "$T/fake-op/op" "$T/fake-op/jq" "$T/fail-check/restic"
printf 'RESTIC_PASSWORD=op://test-vault/offload-restic/password\n' > "$HOME/.config/offload/secrets.env"
chmod 600 "$HOME/.config/offload/secrets.env"
export FAKE_OP_LOG="$T/op.log"
# Run offload in 1Password mode with the fake op, and no password in the environment.
run_op() {
  : > "$FAKE_OP_LOG"
  set +e
  OUT=$(env -u RESTIC_PASSWORD OFFLOAD_SECRETS=op PATH="$T/fake-op:$PATH" "$OFFLOAD" "$@" < /dev/null 2>&1)
  RC=$?
  set -e
}
op_calls() { [ "$(wc -l < "$FAKE_OP_LOG")" -eq "$1" ] || fail "expected $1 op call(s), got: $(cat "$FAKE_OP_LOG")"; }

# Put back the copy corrupted in step 8, so later backups hold good data.
cp --preserve=timestamps "$D/101APPLE/IMG_0005.MOV" "$F"
check_sums "$E"

if [ "$HAVE_RESTIC" -eq 1 ]; then
  # 10. One 1Password approval per command, and only restic sees the values.
  run_op backup
  [ "$RC" -eq 0 ] || fail "op backup exited $RC"
  has "Backup done"
  op_calls 1
  grep -q -- '--env-file' "$FAKE_OP_LOG" || fail "op run without --env-file"
  run_op verify --subset 50%
  [ "$RC" -eq 0 ] || fail "op verify exited $RC"
  has "Restored copy matches SHA256SUMS"
  op_calls 1
  run_op status
  [ "$RC" -eq 0 ] || fail "op status exited $RC"
  has "Backup: latest offload snapshot"
  op_calls 1
  lacks "offload-test-only"
  [ ! -e "$T/leaked" ] || fail "a tool other than restic got the restic password"
  run_op verify --subset abc
  [ "$RC" -ne 0 ] || fail "bad --subset accepted"
  op_calls 0
  set +e
  OUT=$(env -u RESTIC_PASSWORD OFFLOAD_SECRETS=op OFFLOAD_UNDER_OP_RUN=1 PATH="$T/fake-op:$PATH" "$OFFLOAD" verify < /dev/null 2>&1)
  RC=$?
  set -e
  [ "$RC" -ne 0 ] || fail "verify ran without a password"
  has "1Password did not supply RESTIC_PASSWORD"
  ok "1Password mode: one op run per command, secrets only in restic's environment"

  # 11. A failed check after the backup says the snapshot was saved.
  set +e
  OUT=$(PATH="$T/fail-check:$PATH" "$OFFLOAD" backup < /dev/null 2>&1)
  RC=$?
  set -e
  [ "$RC" -ne 0 ] || fail "backup with a failed check exited 0"
  has "was saved"
  has "Run offload verify"
  ok "failed check after backup: snapshot saved, run offload verify"

  # 12. find: any case, every version once, and whether the path is still here.
  printf 'gone soon\n' > "$HOME/vlog/Notes-Deleted [1].txt"
  expect_ok backup
  rm -f "$HOME/vlog/Notes-Deleted [1].txt"
  expect_ok find img_0005
  row_has "[0-9a-f]{8}" "$E/20261120_184500_IMG_0005.MOV"
  grep -F "$E/20261120_184500_IMG_0005.MOV" <<< "$OUT" | grep -qF "exists" || fail "IMG_0005 not shown as on the laptop"
  [ "$(grep -cF "20261120_184500_IMG_0005.MOV" <<< "$OUT")" -eq 1 ] || fail "one version listed more than once"
  expect_ok find 'DELETED [1]'
  grep -F "Notes-Deleted [1].txt" <<< "$OUT" | grep -qF "missing" || fail "deleted file not shown as missing"
  expect_fail find 'deleted [2]'
  has "No file whose name contains"
  expect_fail find no-such-clip
  has "No file whose name contains \"no-such-clip\""
  expect_fail find originals/IMG_0005
  has "not a path"
  run_op find img_0005
  [ "$RC" -eq 0 ] || fail "op find exited $RC"
  op_calls 1
  ok "find: case-insensitive, literal names, laptop state, clear miss"

  # 13. restore: one file, never overwriting, with its mtime and a manifest check.
  R="$HOME/Restore/$(date +%F)"
  expect_fail restore img_000
  has "files whose name contains \"img_000\" are in snapshot"
  has "20261113_095917_IMG_0001.MOV"
  has "--path"
  [ ! -e "$HOME/Restore" ] || [ -z "$(find "$HOME/Restore" -type f)" ] || fail "restore wrote a file for an ambiguous name"
  expect_ok restore 20261120_184500_img_0005
  cmp "$D/101APPLE/IMG_0005.MOV" "$R/20261120_184500_IMG_0005.MOV"
  [ "$(stat -c %Y "$R/20261120_184500_IMG_0005.MOV")" = "$(stat -c %Y "$D/101APPLE/IMG_0005.MOV")" ] \
    || fail "restore did not set the backed-up modification time"
  has "Matches the SHA256SUMS entry in $E"
  printf 'keep me' > "$R/20261120_184500_IMG_0005.MOV"
  expect_fail restore 20261120_184500_img_0005
  has "already exists"
  [ "$(cat "$R/20261120_184500_IMG_0005.MOV")" = "keep me" ] || fail "restore overwrote a file"
  expect_ok restore 'deleted [1]' --to "$T/restored"
  [ "$(cat "$T/restored/$(date +%F)/Notes-Deleted [1].txt")" = "gone soon" ] || fail "deleted file not restored"
  has "No manifest entry"
  first=$(restic -r "$T/restic-repo" snapshots --json | jq -r '.[0].short_id')
  expect_ok restore --path "$E/20261113_095917_IMG_0001.MOV" --snapshot "$first" --to "$T/restored"
  has "from snapshot $first"
  cmp "$D/100APPLE/IMG_0001.MOV" "$T/restored/$(date +%F)/20261113_095917_IMG_0001.MOV"
  expect_fail restore 'deleted [1]' --snapshot "$first" --to "$T/restored2"
  has "No file whose name contains"
  expect_fail restore --path "$E/IMG_0001.MOV"
  has "No file $E/IMG_0001.MOV in snapshot"
  expect_fail restore img_0001 --snapshot deadbeef
  has "Snapshot deadbeef not found"
  expect_fail restore img_0001 --snapshot 'latest;x'
  has "--snapshot takes a snapshot ID"
  expect_fail restore no-such-clip
  has "No file whose name contains \"no-such-clip\""
  # A manifest entry that disagrees with the backup is reported, and the file kept.
  cp "$V/SHA256SUMS" "$T/vsums.before"
  printf '%064d  20251231_233000_IMG_0002.MOV\n' 0 > "$V/SHA256SUMS"
  expect_fail restore 20251231_233000_IMG_0002 --to "$T/restored3"
  has "MISMATCH"
  [ -f "$T/restored3/$(date +%F)/20251231_233000_IMG_0002.MOV" ] || fail "mismatching restore not kept"
  cp "$T/vsums.before" "$V/SHA256SUMS"
  run_op restore 20251231_233000_IMG_0002 --to "$T/restored4"
  [ "$RC" -eq 0 ] || fail "op restore exited $RC"
  has "Matches the SHA256SUMS entry in $V"
  op_calls 1
  [ -z "$(find "$HOME/Restore" "$T"/restored* -name '*.partial')" ] || fail ".partial left behind by restore"
  ok "restore: latest or --snapshot, --path, --to, no overwrite, mtime, manifest check"
fi

# 14. import --from: a downloads folder, named by the embedded recording time.
DL="$T/downloads"
mkdir -p "$DL/sub"
mkmov "$DL/IMG_0101.MOV" 2026-11-25T14:20:05-0500 purple
ffmpeg -v error -nostdin -f lavfi -i color=c=gray:s=16x16:d=0.2 -c:v mpeg4 -y "$DL/sub/IMG_0102.MP4"
ffmpeg -v error -nostdin -f lavfi -i color=c=cyan:s=16x16 -frames:v 1 -y "$DL/IMG_0103.JPG"
exiftool -q -overwrite_original '-DateTimeOriginal=2026:11:26 09:00:00' '-OffsetTimeOriginal=-05:00' "$DL/IMG_0103.JPG"
cp "$DL/IMG_0101.MOV" "$DL/._IMG_0101.MOV"   # macOS metadata file: skipped
printf 'not footage\n' > "$DL/notes.txt"
# Browser downloads carry the download time.
touch -d '2026-12-08 10:00:00' "$DL/IMG_0101.MOV" "$DL/IMG_0103.JPG"
touch -d '2026-12-08 10:05:00' "$DL/sub/IMG_0102.MP4"
snap_dl() { (cd "$DL" && find . -printf '%P %s %T@ %m\n' | sort && find . -type f -exec sha256sum {} + | sort); }
snap_dl > "$T/dl.before"
expect_ok import E001-test --from "$DL" --list
has "IMG_0101.MOV"
has "sub/IMG_0102.MP4"
lacks "._IMG_0101"
lacks "IMG_0103"
expect_ok import E001-test --from "$DL" --photos --all
cmp "$DL/IMG_0101.MOV" "$E/20261125_142005_IMG_0101.MOV"
[ "$(stat -c %Y "$E/20261125_142005_IMG_0101.MOV")" = "$(date -d 2026-11-25T14:20:05-0500 +%s)" ] \
  || fail "--from video copy does not have the recording time as mtime"
cmp "$DL/IMG_0103.JPG" "$E/20261126_090000_IMG_0103.JPG"
[ "$(stat -c %Y "$E/20261126_090000_IMG_0103.JPG")" = "$(date -d '2026-11-26 09:00:00 -05:00' +%s)" ] \
  || fail "--from photo copy does not have the recording time as mtime"
cmp "$DL/sub/IMG_0102.MP4" "$E/20261208_100500_IMG_0102.MP4"
[ "$(stat -c %Y "$E/20261208_100500_IMG_0102.MP4")" = "$(stat -c %Y "$DL/sub/IMG_0102.MP4")" ] \
  || fail "--from fallback copy does not keep the file time"
has "Warning: sub/IMG_0102.MP4 has no recording time in its metadata"
has "may be the download time"
lacks "Warning: IMG_0101.MOV"
lacks "notes.txt"
has "| Source file | Saved as |"
has "| IMG_0101.MOV | 20261125_142005_IMG_0101.MOV | 2026-11-25 14:20:05 |"
has "Nothing in $DL was changed or deleted."
check_sums "$E"
cp "$E/SHA256SUMS" "$T/sums.before"
expect_ok import E001-test --from "$DL" --photos --all
has "IMG_0101.MOV: skipped (already in originals)"
cmp "$E/SHA256SUMS" "$T/sums.before"
expect_ok import E001-test --from "$DL" --list
row_has IMG_0101.MOV "✓ imported"
expect_ok import --vlog --from "$DL" --files IMG_0101.MOV
cmp "$DL/IMG_0101.MOV" "$HOME/vlog/2026/20261125_142005_IMG_0101.MOV"
check_sums "$HOME/vlog/2026"
snap_dl > "$T/dl.after"
cmp "$T/dl.before" "$T/dl.after" || fail "import --from changed the source folder"
expect_fail import E001-test --from "$T/no-such-folder" --list
has "Folder not found"
expect_fail import E001-test --from "$E" --list
has "Import from a folder outside"
expect_fail import E001-test --from "$T" --list
has "Import from a folder outside"
[ -z "$(find "$EP" "$HOME/vlog" -name '.*.partial')" ] || fail ".partial left behind"
ok "import --from: embedded recording time, fallback warning, skip, vlog, source untouched"

# 15. Without a config, episodes are in ~/Videos/Prisma-Media/episodes.
mkdir -p "$HOME/Videos/Prisma-Media/episodes/E900-default"
run_default() { XDG_CONFIG_HOME="$T/no-config" run "$@"; }
run_default import E900-default --list
[ "$RC" -eq 0 ] || fail "import into the default EPISODES_ROOT exited $RC"
has "100APPLE/IMG_0001.MOV"
run_default import E901-missing --list
[ "$RC" -ne 0 ] || fail "import into a missing episode exited 0"
has "Episodes in $HOME/Videos/Prisma-Media/episodes:"
has "E900-default"
ok "default EPISODES_ROOT is ~/Videos/Prisma-Media/episodes"

CONF="$HOME/.config/offload/config"
# Is path $1 in the latest snapshot? (No pipe into grep -q: pipefail and SIGPIPE.)
in_snapshot() { restic -r "$T/restic-repo" ls latest > "$T/ls.txt" && grep -qxF -- "$1" "$T/ls.txt"; }
if [ "$HAVE_RESTIC" -eq 1 ]; then
  # 16. BACKUP_ROOTS: back up the whole media folder, library included.
  LIB="$T/media/library/music"
  mkdir -p "$LIB"
  printf 'a song\n' > "$LIB/Song One.wav"
  expect_ok manifest "$LIB"
  expect_ok backup
  in_snapshot "$E/20261113_095917_IMG_0001.MOV" || fail "default backup lacks EPISODES_ROOT"
  in_snapshot "$HOME/vlog/2025/20251231_233000_IMG_0002.MOV" || fail "default backup lacks VLOG_ROOT"
  ! in_snapshot "$LIB/Song One.wav" || fail "library backed up without BACKUP_ROOTS"
  expect_ok status
  before=$(grep -F "Backed up and verified:" <<< "$OUT")
  cp "$CONF" "$T/config.before"
  printf 'BACKUP_ROOTS=%s\nBACKUP_ROOTS="~/vlog"\nBACKUP_ROOTS=%s\nBACKUP_ROOTS=%s\n' \
    "$T/media" "$EP" "$T/no-such-folder" >> "$CONF"
  expect_ok backup
  has "Skipping $T/no-such-folder: not found."
  has "Backing up $T/media $HOME/vlog"
  lacks "Warning:"
  in_snapshot "$LIB/Song One.wav" || fail "library not backed up"
  in_snapshot "$E/20261113_095917_IMG_0001.MOV" || fail "EPISODES_ROOT not backed up"
  in_snapshot "$HOME/vlog/2025/20251231_233000_IMG_0002.MOV" || fail "VLOG_ROOT not backed up"
  # status, verify, find and restore with a file outside EPISODES_ROOT and VLOG_ROOT.
  expect_ok status
  has "Laptop: $T/media $HOME/vlog"
  has "$before"
  expect_ok verify --subset 50%
  has "Restored copy matches SHA256SUMS"
  expect_ok find "song one"
  grep -F "$LIB/Song One.wav" <<< "$OUT" | grep -qF "exists" || fail "library file not found"
  expect_ok restore "song one" --to "$T/restored5"
  has "Matches the SHA256SUMS entry in $LIB"
  cmp "$LIB/Song One.wav" "$T/restored5/$(date +%F)/Song One.wav"
  # A root left out is reported; a relative root is refused.
  cp "$T/config.before" "$CONF"
  printf 'BACKUP_ROOTS=%s\n' "$T/media" >> "$CONF"
  expect_ok backup
  has "Warning: $HOME/vlog is not in BACKUP_ROOTS, so it is not backed up."
  printf 'BACKUP_ROOTS=media\n' >> "$CONF"
  expect_fail backup
  has "BACKUP_ROOTS must be an absolute path"
  cp "$T/config.before" "$CONF"
  ok "BACKUP_ROOTS: several folders, nested and missing ones skipped; status, verify, find and restore outside the roots"

  # 17. BACKUP_EXCLUDES: derived/ folders are skipped by default, anywhere.
  mkdir -p "$EP/E001-test/derived/proxies" "$T/media/library/derived" "$T/media/library/notes" "$T/media/cache"
  printf 'proxy\n' > "$EP/E001-test/derived/proxies/IMG_0001_proxy.mp4"
  printf 'render\n' > "$T/media/library/derived/render.mov"
  printf 'a file named derived\n' > "$T/media/library/notes/derived"
  printf 'thumb\n' > "$T/media/cache/thumb.jpg"
  printf 'half\n' > "$T/media/library/music/.Song Two.wav.partial"
  printf 'BACKUP_ROOTS=%s\nBACKUP_ROOTS="~/vlog"\n' "$T/media" >> "$CONF"
  cp "$CONF" "$T/config.roots"
  expect_ok backup
  has "Skipping the contents of folders named: derived"
  ! in_snapshot "$EP/E001-test/derived/proxies/IMG_0001_proxy.mp4" || fail "episode derived/ file backed up"
  ! in_snapshot "$T/media/library/derived/render.mov" || fail "library derived/ file backed up"
  ! in_snapshot "$T/media/library/music/.Song Two.wav.partial" || fail ".partial file backed up"
  in_snapshot "$E/20261113_095917_IMG_0001.MOV" || fail "originals/ not backed up"
  in_snapshot "$LIB/Song One.wav" || fail "library file not backed up"
  in_snapshot "$T/media/library/notes/derived" || fail "a file named derived was skipped"
  in_snapshot "$T/media/cache/thumb.jpg" || fail "cache/ skipped without BACKUP_EXCLUDES"
  expect_ok verify --subset 50%
  has "Restored copy matches SHA256SUMS"
  # An empty BACKUP_EXCLUDES skips nothing; several lines skip several names.
  printf 'BACKUP_EXCLUDES=\n' >> "$CONF"
  expect_ok backup
  lacks "Skipping the contents"
  in_snapshot "$EP/E001-test/derived/proxies/IMG_0001_proxy.mp4" || fail "derived/ skipped with an empty BACKUP_EXCLUDES"
  ! in_snapshot "$T/media/library/music/.Song Two.wav.partial" || fail ".partial file backed up"
  cp "$T/config.roots" "$CONF"
  printf 'BACKUP_EXCLUDES=derived\nBACKUP_EXCLUDES=cache\n' >> "$CONF"
  expect_ok backup
  has "Skipping the contents of folders named: derived cache"
  ! in_snapshot "$T/media/cache/thumb.jpg" || fail "cache/ backed up"
  ! in_snapshot "$T/media/library/derived/render.mov" || fail "derived/ backed up"
  in_snapshot "$LIB/Song One.wav" || fail "library file not backed up"
  printf 'BACKUP_EXCLUDES=library/derived\n' >> "$CONF"
  expect_fail backup
  has "BACKUP_EXCLUDES takes a folder name"
  cp "$T/config.roots" "$CONF"
  rm -f "$T/media/library/music/.Song Two.wav.partial"
  ok "BACKUP_EXCLUDES: derived/ skipped anywhere by default, files named derived kept, .partial still skipped"

  # 18. The restore test picks among every file with a manifest entry, and
  # different runs pick different files. OFFLOAD_RANDOM_SEED makes it repeatable.
  expect_ok backup
  entries=$(find "$T/media" "$HOME/vlog" -name SHA256SUMS -exec cat {} + | wc -l)
  [ "$entries" -ge 10 ] || fail "expected at least 10 manifest entries, got $entries"
  restore_pick() { OFFLOAD_RANDOM_SEED=$1 run verify --subset 1%; [ "$RC" -eq 0 ] || fail "verify with seed $1 exited $RC"; \
    has "picked at random from $entries files with a SHA256SUMS entry"; \
    has "Restored copy matches SHA256SUMS"; PICK=$(grep -F "Restore test:" <<< "$OUT"); }
  restore_pick 1
  first_pick=$PICK
  restore_pick 1
  [ "$PICK" = "$first_pick" ] || fail "the same seed picked different files: $first_pick / $PICK"
  declare -A picks=(["$first_pick"]=1)
  for seed in 2 3 4 5 6 7 8; do
    restore_pick "$seed"
    picks[$PICK]=1
    [ ${#picks[@]} -lt 3 ] || break
  done
  [ ${#picks[@]} -ge 3 ] || fail "the restore test picked only: ${!picks[*]}"
  OFFLOAD_RANDOM_SEED=abc run verify --subset 1%
  [ "$RC" -ne 0 ] || fail "a seed that is not a number was accepted"
  has "OFFLOAD_RANDOM_SEED must be a number"
  ok "verify restore test: picks among all $entries manifest entries, different seeds pick different files"
fi

# 19. offload help lists the recipes; offload alone still prints the usage.
expect_ok help
for recipe in "After recording an episode clip" "After recording a personal vlog" \
  "Routine backup, after imports" "Before freeing space on the phone" "Getting a file back" \
  "Troubleshooting"; do
  has "$recipe"
done
has "offload backup && offload verify --subset 10%"
has "restic -r <RESTIC_REPOSITORY> -o s3.region=auto unlock"
[ "$(awk 'length > 79' <<< "$OUT")" = "" ] || fail "offload help has lines over 79 columns"
run
[ "$RC" -eq 2 ] || fail "offload with no arguments exited $RC, not 2"
has "usage: offload mount | unmount"
has "What to run when: offload help"
ok "help prints the five recipes and troubleshooting; no arguments prints the usage"

if [ "$HAVE_RESTIC" -eq 0 ]; then
  echo "SKIPPED: restic is not installed (sudo pacman -S restic). init, backup, verify, verify --subset and the backed-up and safe-to-delete counts did not run."
  exit 77
fi
echo "offload end-to-end test passed"
