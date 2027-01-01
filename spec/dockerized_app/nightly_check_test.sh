#!/usr/bin/env bash
# Tests for dockerized_app/nightly-check/antcat-nightly-check without a server: fake `docker`, `logger` and `df`
# on PATH and temporary directories. Run: spec/dockerized_app/nightly_check_test.sh (exit 0 = all pass)
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/dockerized_app/nightly-check/antcat-nightly-check"
FAILS=0
TESTS=0
TUESDAY=2026-12-29
MONDAY=2026-12-28

fail() { echo "  FAIL: $*"; FAILS=$((FAILS + 1)); }
ok() { echo "  ok: $*"; }
check() { local desc="$1"; shift; if "$@"; then ok "$desc"; else fail "$desc"; fi; }

# export_file N: an export of 13,100 names, N of them with a status line.
export_file() {
  awk -v n="$1" 'BEGIN { print "antcat id\tstatus act html\tlast"; for (i = 1; i <= 13100; i++) print i "\t" (i <= n ? "Synonym" : "") "\tx" }' > "$T/export.txt"
}

# setup NAME DATE: a night on which everything went well.
# shellcheck disable=SC2016
setup() {
  TESTS=$((TESTS + 1))
  echo "TEST: $1"
  T="$(mktemp -d)"
  mkdir -p "$T/bin" "$T/dumps" "$T"/state/antcat-{antweb-export,db-offsite,db-prune}
  export NIGHTLY_CHECK_STATE="$T/state" NIGHTLY_CHECK_DUMPS="$T/dumps" NIGHTLY_CHECK_TODAY="$2" NIGHTLY_CHECK_EXPORT="$T/export.txt"
  export_file 13000
  export MAIL="$T/mail" ARGS="$T/args" FAKE_RC=0 FAKE_FREE=6100
  printf 'result=OK\nstart=%s 00:45:01 PST\n' "$2" > "$T/state/antcat-antweb-export/last-run"
  printf 'result=OK\ndate=%s 02:45:12 PST\n' "$2" > "$T/state/antcat-db-offsite/last-run"
  printf 'result=OK\ndate=%s 04:00:01 PST\ndetail=2 deleted\n' "$2" > "$T/state/antcat-db-prune/last-run"
  truncate -s 60000000 "$T/dumps/antcat-$2.sql.gz"
  printf '#!/usr/bin/env bash\nexit 0\n' > "$T/bin/logger"
  printf '#!/usr/bin/env bash\necho Avail; echo " ${FAKE_FREE}M"\n' > "$T/bin/df"
  printf '#!/usr/bin/env bash\necho "$*" > "$ARGS"; cat > "$MAIL"; exit "$FAKE_RC"\n' > "$T/bin/docker"
  chmod +x "$T"/bin/*
  export PATH="$T/bin:$PATH"
}
run() { bash "$SCRIPT" "$@" > "$T/out" 2>&1; echo $? > "$T/rc"; }
rc_is() { [ "$(cat "$T/rc")" = "$1" ]; }
no_mail() { [ ! -e "$MAIL" ]; }
mail_has() { grep -q -- "$1" "$MAIL"; }

setup "all well on a Tuesday" $TUESDAY
run
check "exit 0" rc_is 0
check "no email" no_mail
check "six lines OK" [ "$(grep -c '^OK ' "$T/out")" = 6 ]

setup "all well on a Monday" $MONDAY
run
check "exit 0" rc_is 0
check "email says all well" mail_has "^AntCat nightly jobs $MONDAY: all well"
check "to Brian" grep -q "CHECK_TO=bfisher@calacademy.org" "$ARGS"

setup "the S3 copy failed" $TUESDAY
printf 'result=ERROR\ndate=%s 02:45:12 PST\n' $TUESDAY > "$T/state/antcat-db-offsite/last-run"
run
check "exit 1" rc_is 1
check "subject counts it" mail_has "^AntCat nightly jobs $TUESDAY: 1 PROBLEM(S)"
check "names it" mail_has "PROBLEM  Copy of the dump to S3 (02:45): ERROR"

setup "a job did not run" $TUESDAY
printf 'result=OK\nstart=%s 00:45:01 PST\n' $MONDAY > "$T/state/antcat-antweb-export/last-run"
run
check "exit 1" rc_is 1
check "says since when" mail_has "PROBLEM  AntWeb export (00:45): did not run today, last run $MONDAY"

setup "the status column is mostly empty" $TUESDAY
export_file 12999
run
check "exit 1" rc_is 1
check "gives the count" mail_has "PROBLEM  Status column of the AntWeb export: only 12999 names filled, under 13000"
export_file 0
run
check "all empty" mail_has "PROBLEM  Status column of the AntWeb export: only 0 names filled"

setup "the status column or the file is missing" $TUESDAY
printf 'antcat id\tlast\n1\tx\n' > "$T/export.txt"
run
check "no column" mail_has "PROBLEM  Status column of the AntWeb export: not found in"
rm "$T/export.txt"
run
check "no file" mail_has "PROBLEM  Status column of the AntWeb export: not found in"

setup "the delete job skipped" $TUESDAY
printf 'result=SKIPPED\ndate=%s 04:00:01 PST\ndetail=a write holds production: x\n' $TUESDAY > "$T/state/antcat-db-prune/last-run"
run
check "gives the reason" mail_has "PROBLEM  Deleting old manual dumps (04:00): SKIPPED a write holds production: x"

setup "no record of a job" $TUESDAY
rm "$T/state/antcat-db-prune/last-run"
run
check "says no record" mail_has "PROBLEM  Deleting old manual dumps (04:00): no record"

setup "no dump, and a small one" $TUESDAY
rm "$T/dumps/antcat-$TUESDAY.sql.gz"
run
check "no dump" mail_has "PROBLEM  Database dump (02:15): no "
truncate -s 1000 "$T/dumps/antcat-$TUESDAY.sql.gz"
run
check "small dump" mail_has "PROBLEM  Database dump (02:15): only 1000 bytes"

setup "disk nearly full" $TUESDAY
export FAKE_FREE=3999
run
check "disk" mail_has "PROBLEM  Disk: 3999 MB free, under 4000"

setup "the disk cannot be read" $TUESDAY
printf '#!/usr/bin/env bash\nexit 1\n' > "$T/bin/df"
run
check "exit 1" rc_is 1
check "is a problem, not OK" mail_has "PROBLEM  Disk: unknown MB free"

setup "--print sends nothing" $MONDAY
export FAKE_FREE=10
run --print
check "exit 1" rc_is 1
check "no email" no_mail

setup "--test always sends" $TUESDAY
run --test
check "exit 0" rc_is 0
check "email" mail_has "all well"

setup "the email cannot be sent" $MONDAY
export FAKE_RC=1
run
check "exit 2" rc_is 2
check "says so" grep -q "ERROR: the email could not be sent" "$T/out"

setup "unknown argument" $MONDAY
run --x
check "exit 1" rc_is 1
check "no email" no_mail

echo
echo "$TESTS tests, $FAILS failed checks"
[ "$FAILS" = 0 ]
