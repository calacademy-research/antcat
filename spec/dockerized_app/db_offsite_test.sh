#!/usr/bin/env bash
# Tests for dockerized_app/db-offsite/antcat-db-offsite without a server: a fake `docker` and `logger`
# on PATH and temporary directories. Run: spec/dockerized_app/db_offsite_test.sh (exit 0 = all pass)
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/dockerized_app/db-offsite/antcat-db-offsite"
FAILS=0
TESTS=0

fail() { echo "  FAIL: $*"; FAILS=$((FAILS + 1)); }
ok() { echo "  ok: $*"; }
check() { local desc="$1"; shift; if "$@"; then ok "$desc"; else fail "$desc"; fi; }

# setup NAME DATE DUMP_BYTES: sandbox with a gzip dump of about DUMP_BYTES for DATE (0 = no dump).
setup() {
  TESTS=$((TESTS + 1))
  echo "TEST: $1"
  T="$(mktemp -d)"
  mkdir -p "$T/bin" "$T/dumps" "$T/state" "$T/aws"
  : > "$T/aws/credentials"
  export DB_OFFSITE_DUMPS="$T/dumps" DB_OFFSITE_STATE_DIR="$T/state" DB_OFFSITE_AWS_DIR="$T/aws"
  export DB_OFFSITE_TODAY="$2" DOCKER_LOG="$T/docker.log" FAKE_RC=0
  : > "$DOCKER_LOG"
  if [ "$3" -gt 0 ]; then
    head -c "$3" /dev/urandom | gzip -1 > "$T/dumps/antcat-$2.sql.gz"
  fi
  printf '#!/usr/bin/env bash\nexit 0\n' > "$T/bin/logger"
  cat > "$T/bin/docker" <<'FAKE'
#!/usr/bin/env bash
echo "docker $*" >> "$DOCKER_LOG"
exit "$FAKE_RC"
FAKE
  chmod +x "$T/bin/logger" "$T/bin/docker"
  export PATH="$T/bin:$PATH"
}

run() { bash "$SCRIPT" "$@" > "$T/out" 2>&1; echo $? > "$T/rc"; }
rc_is() { [ "$(cat "$T/rc")" = "$1" ]; }
state_has() { grep -q -- "$1" "$T/state/last-run"; }
uploads() { grep -c ' s3 cp ' "$DOCKER_LOG"; }
upload_has() { grep -q -- "$1" < <(grep ' s3 cp ' "$DOCKER_LOG"); }

BIG=60000000

setup "normal night" 2026-12-25 $BIG
run
check "exit 0" rc_is 0
check "one upload" [ "$(uploads)" = 1 ]
check "to daily/" upload_has "s3://antcat-db-backups/daily/antcat-2026-12-25.sql.gz"
check "with checksum and md5 metadata" upload_has "--checksum-algorithm SHA256 --metadata md5="
check "aws dir read-only" upload_has ":/root/.aws:ro"
check "profile antcat-backup" upload_has "--profile antcat-backup"
check "last-run OK" state_has "result=OK"
check "md5 recorded" grep -q "md5=$(md5sum "$T/dumps/antcat-2026-12-25.sql.gz" | cut -d' ' -f1)" "$T/state/last-run"

setup "first of the month also goes to monthly/" 2027-01-01 $BIG
run
check "exit 0" rc_is 0
check "two uploads" [ "$(uploads)" = 2 ]
check "to monthly/" upload_has "s3://antcat-db-backups/monthly/antcat-2027-01-01.sql.gz"
check "monthly=yes" state_has "monthly=yes"

setup "no dump tonight" 2026-12-26 0
run
check "exit 1" rc_is 1
check "no upload" [ "$(uploads)" = 0 ]
check "last-run ERROR" state_has "result=ERROR"
check "says no dump" grep -q "ERROR: no dump" "$T/out"

setup "dump too small" 2026-12-27 1000
run
check "exit 1" rc_is 1
check "no upload" [ "$(uploads)" = 0 ]
check "says too small" grep -q "under 50000000" "$T/out"

setup "dump not gzip" 2026-12-28 0
head -c $BIG /dev/zero > "$T/dumps/antcat-2026-12-28.sql.gz"
run
check "exit 1" rc_is 1
check "no upload" [ "$(uploads)" = 0 ]
check "says gzip" grep -q "fails gzip -t" "$T/out"

setup "upload fails" 2026-12-29 $BIG
export FAKE_RC=1
run
check "exit 1" rc_is 1
check "last-run ERROR" state_has "result=ERROR"
check "says upload failed" grep -q "upload of antcat-2026-12-29.sql.gz to daily/ failed" "$T/out"

setup "no credentials" 2026-12-30 $BIG
rm "$T/aws/credentials"
run
check "exit 1" rc_is 1
check "no upload" [ "$(uploads)" = 0 ]

setup "named file (manual run)" 2026-12-31 0
head -c $BIG /dev/urandom | gzip -1 > "$T/dumps/antcat-manual-x.sql.gz"
run antcat-manual-x.sql.gz
check "exit 0" rc_is 0
check "uploads the named file" upload_has "daily/antcat-manual-x.sql.gz"

echo
echo "$TESTS tests, $FAILS failed checks"
[ "$FAILS" = 0 ]
