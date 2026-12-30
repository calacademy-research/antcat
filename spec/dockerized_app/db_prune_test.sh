#!/usr/bin/env bash
# Tests for dockerized_app/db-prune/antcat-db-prune without a server: a fake `logger` on PATH and temporary
# directories. Run: spec/dockerized_app/db_prune_test.sh (exit 0 = all pass)
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/dockerized_app/db-prune/antcat-db-prune"
FAILS=0
TESTS=0

fail() { echo "  FAIL: $*"; FAILS=$((FAILS + 1)); }
ok() { echo "  ok: $*"; }
check() { local desc="$1"; shift; if "$@"; then ok "$desc"; else fail "$desc"; fi; }

# setup NAME: a folder with an old and a new manual dump, an old nightly dump, and a good S3 copy of today.
setup() {
  TESTS=$((TESTS + 1))
  echo "TEST: $1"
  T="$(mktemp -d)"
  mkdir -p "$T/bin" "$T/dumps" "$T/state"
  export DB_PRUNE_DUMPS="$T/dumps" DB_PRUNE_STATE_DIR="$T/state" DB_PRUNE_HOLD="$T/hold" DB_PRUNE_OFFSITE="$T/offsite"
  printf 'result=OK\ndate=%s 02:45:12 PST\n' "$(date +%F)" > "$T/offsite"
  printf '#!/usr/bin/env bash\nexit 0\n' > "$T/bin/logger"
  chmod +x "$T/bin/logger"
  export PATH="$T/bin:$PATH"
  dump antcat-manual-pre-old_1.sql.gz "73 hours ago"
  dump antcat-manual-pre-new_1.sql.gz "71 hours ago"
  dump antcat-2026-01-01.sql.gz "90 days ago"
}
dump() { touch -d "$2" "$T/dumps/$1"; }
run() { bash "$SCRIPT" "$@" > "$T/out" 2>&1; echo $? > "$T/rc"; }
rc_is() { [ "$(cat "$T/rc")" = "$1" ]; }
there() { [ -e "$T/dumps/$1" ]; }
gone() { [ ! -e "$T/dumps/$1" ]; }
state_has() { grep -qx -- "$1" "$T/state/last-run"; }
nothing_deleted() { there antcat-manual-pre-old_1.sql.gz && there antcat-manual-pre-new_1.sql.gz && there antcat-2026-01-01.sql.gz; }

setup "normal night"
run
check "exit 0" rc_is 0
check "manual dump over 3 days deleted" gone antcat-manual-pre-old_1.sql.gz
check "manual dump under 3 days kept" there antcat-manual-pre-new_1.sql.gz
check "nightly dump kept, however old" there antcat-2026-01-01.sql.gz
check "last-run OK" state_has "result=OK"
check "one deleted" state_has "deleted=1"
check "one left" state_has "left=1"

setup "other names and folders are left alone"
dump antcat-manual-other.sql.gz "90 days ago"
dump antcat-manual-pre-notes.txt "90 days ago"
mkdir "$T/dumps/antcat-manual-pre-folder.sql.gz" "$T/dumps/sub"
touch -d "90 days ago" "$T/dumps/antcat-manual-pre-folder.sql.gz"
dump sub/antcat-manual-pre-deep.sql.gz "90 days ago"
run
check "exit 0" rc_is 0
check "another name kept" there antcat-manual-other.sql.gz
check "another extension kept" there antcat-manual-pre-notes.txt
check "folder kept" there antcat-manual-pre-folder.sql.gz
check "subfolder not entered" there sub/antcat-manual-pre-deep.sql.gz

setup "marked .keep"
touch "$T/dumps/antcat-manual-pre-old_1.sql.gz.keep"
run
check "exit 0" rc_is 0
check "nothing deleted" nothing_deleted
check "says so" grep -q "kept, marked .keep: antcat-manual-pre-old_1.sql.gz" "$T/out"

setup "more than 10 young dumps: only the 10 newest stay"
for i in $(seq 1 12); do dump "antcat-manual-pre-run_$i.sql.gz" "$i hours ago"; done
run
check "exit 0" rc_is 0
check "the newest kept" there antcat-manual-pre-run_1.sql.gz
check "the 10th newest kept" there antcat-manual-pre-run_10.sql.gz
check "the 11th newest deleted, though young" gone antcat-manual-pre-run_11.sql.gz
check "the 12th newest deleted, though young" gone antcat-manual-pre-run_12.sql.gz
check "one of 71 hours deleted, though under 3 days" gone antcat-manual-pre-new_1.sql.gz
check "one over 3 days deleted" gone antcat-manual-pre-old_1.sql.gz
check "nightly dump kept" there antcat-2026-01-01.sql.gz
check "ten left" state_has "left=10"
check "four deleted" state_has "deleted=4"

setup "exactly 10 young dumps all stay"
rm "$T"/dumps/antcat-manual-pre-*
for i in $(seq 1 10); do dump "antcat-manual-pre-run_$i.sql.gz" "$i hours ago"; done
run
check "ten left" state_has "left=10"
check "none deleted" state_has "deleted=0"

setup "a dump marked .keep is not counted in the 10"
rm "$T"/dumps/antcat-manual-pre-*
for i in $(seq 1 11); do dump "antcat-manual-pre-run_$i.sql.gz" "$i hours ago"; done
touch "$T/dumps/antcat-manual-pre-run_1.sql.gz.keep"
run
check "none deleted" state_has "deleted=0"
check "eleven left" state_has "left=11"

setup "dry run names the ones beyond 10"
for i in $(seq 1 10); do dump "antcat-manual-pre-run_$i.sql.gz" "$i hours ago"; done
run --dry-run
check "names the old one and why" grep -q "would delete antcat-manual-pre-old_1.sql.gz (older than 3 days)" "$T/out"
check "names the 11th" grep -q "would delete antcat-manual-pre-new_1.sql.gz (not among the 10 newest)" "$T/out"
check "deletes nothing" nothing_deleted

setup "the dates cannot be read"
printf '#!/usr/bin/env bash\nexit 1\n' > "$T/bin/stat"
chmod +x "$T/bin/stat"
run
rm "$T/bin/stat" # Still on PATH for the tests below.
check "exit 1" rc_is 1
check "nothing deleted" nothing_deleted
check "last-run ERROR" state_has "result=ERROR"

setup "a write holds production"
echo "AntCat chat: grouped write x" > "$T/hold"
run
check "exit 0" rc_is 0
check "nothing deleted" nothing_deleted
check "last-run SKIPPED" state_has "result=SKIPPED"

setup "an empty hold file does not stop it"
: > "$T/hold"
run
check "old one deleted" gone antcat-manual-pre-old_1.sql.gz

setup "last night's S3 copy failed"
printf 'result=ERROR\ndate=%s 02:45:12 PST\n' "$(date +%F)" > "$T/offsite"
run
check "nothing deleted" nothing_deleted
check "last-run SKIPPED" state_has "result=SKIPPED"

setup "the S3 copy is from another day"
printf 'result=OK\ndate=%s 02:45:12 PST\n' "$(date -d yesterday +%F)" > "$T/offsite"
run
check "nothing deleted" nothing_deleted
check "last-run SKIPPED" state_has "result=SKIPPED"

setup "no S3 record at all"
rm "$T/offsite"
run
check "nothing deleted" nothing_deleted
check "last-run SKIPPED" state_has "result=SKIPPED"

setup "dry run"
run --dry-run
check "exit 0" rc_is 0
check "nothing deleted" nothing_deleted
check "names the old one" grep -q "would delete antcat-manual-pre-old_1.sql.gz" "$T/out"
check "not the new one" [ "$(grep -c 'would delete' "$T/out")" = 1 ]
check "no last-run written" [ ! -e "$T/state/last-run" ]

setup "unknown argument"
run --force
check "exit 1" rc_is 1
check "nothing deleted" nothing_deleted

setup "no manual dumps"
rm "$T"/dumps/antcat-manual-pre-*
run
check "exit 0" rc_is 0
check "none left" state_has "left=0"

setup "no dump folder"
rm -r "$T/dumps"
run
check "exit 1" rc_is 1
check "last-run ERROR" state_has "result=ERROR"

echo
echo "$TESTS tests, $FAILS failed checks"
[ "$FAILS" = 0 ]
