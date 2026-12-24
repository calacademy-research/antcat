#!/usr/bin/env bash
# Tests for dockerized_app/antweb-export/antcat-antweb-export without a server: a fake `docker` and
# `logger` on PATH, temporary directories for the checkout, state, hold file and /proc/meminfo.
# Run: spec/dockerized_app/antweb_export_test.sh   (exit 0 = all pass)
#
# What is checked: the run uses a separate container with a hard memory limit sized from
# MemAvailable (never docker exec in antcat-app); it skips when memory is short or the hold file
# stays non-empty; an OOM kill, a failed rake or a short file is an ERROR; last-run records each.
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/dockerized_app/antweb-export/antcat-antweb-export"
FAILS=0
TESTS=0

fail() { echo "  FAIL: $*"; FAILS=$((FAILS + 1)); }
ok() { echo "  ok: $*"; }
check() { # check "description" command...
  local desc="$1"; shift
  if "$@"; then ok "$desc"; else fail "$desc"; fi
}

# Fresh sandbox. Input: test name, MemAvailable in MB. Sets T, BIN, DOCKER_LOG and the ANTWEB_EXPORT_* paths.
setup() {
  TESTS=$((TESTS + 1))
  echo "TEST: $1"
  T="$(mktemp -d)"
  BIN="$T/bin"; mkdir -p "$BIN" "$T/checkout/data/output" "$T/state" "$T/run" "$T/cgroup"
  printf 'MemTotal:        4009000 kB\nMemAvailable:    %d kB\n' "$(( $2 * 1024 ))" > "$T/meminfo"
  export ANTWEB_EXPORT_CHECKOUT="$T/checkout" ANTWEB_EXPORT_STATE_DIR="$T/state" ANTWEB_EXPORT_RUN_DIR="$T/run"
  export ANTWEB_EXPORT_MEMINFO="$T/meminfo" ANTWEB_EXPORT_CGROUP_DIR="$T/cgroup" ANTWEB_EXPORT_HOLD="$T/hold"
  export ANTWEB_EXPORT_HOLD_POLL_S=0 ANTWEB_EXPORT_POLL_S=0 ANTWEB_EXPORT_HOLD_WAIT_MIN=2
  export DOCKER_LOG="$T/docker.log" FAKE_LINES=36391 FAKE_RC=0 FAKE_OOM=false
  : > "$DOCKER_LOG"
  printf '#!/usr/bin/env bash\nexit 0\n' > "$BIN/logger"
  cat > "$BIN/docker" <<'FAKE'
#!/usr/bin/env bash
echo "docker $*" >> "$DOCKER_LOG"
case "$1" in
  inspect)
    case "$*" in
      *'{{.Image}}'*) echo "sha256:0123456789abcdef0123" ;;
      *'.Config.Env'*) printf 'RAILS_ENV=production\nDB_HOST=antcat-db\nDB_PASSWORD=secret\nPATH=/usr/bin\n' ;;
      *'.State.Running'*) echo false ;;
      *'.State.ExitCode'*) echo "$FAKE_RC" ;;
      *'.State.OOMKilled'*) echo "$FAKE_OOM" ;;
    esac ;;
  run)
    # Write the export where the container's data/output is mounted, as rake would.
    out=""; name=""
    for a in "$@"; do
      case "$a" in *:/app/data/output:rw) out="${a%%:/app/data/output:rw}" ;; esac
      case "$a" in *'antweb:export['*) name="${a#*data/output/}"; name="${name%]}" ;; esac
    done
    if [ "$FAKE_RC" = 0 ] && [ "$FAKE_OOM" = false ]; then
      { echo "antcat id	status"; for ((i = 1; i < FAKE_LINES; i++)); do echo "$i	valid"; done; } > "$out/$name"
    fi
    echo "cid123" ;;
  logs|rm) exit 0 ;;
esac
FAKE
  chmod +x "$BIN/docker" "$BIN/logger"
  export PATH="$BIN:$PATH"
}

state() { grep -E "^$1=" "$T/state/last-run" | cut -d= -f2-; }
ran_container() { grep -q '^docker run ' "$DOCKER_LOG"; }
no_exec() { ! grep -q '^docker exec ' "$DOCKER_LOG"; }
no_env_file() { ! compgen -G "$T/run/*env*" > /dev/null; }
run_has() { grep -q -- "$1" < <(grep '^docker run ' "$DOCKER_LOG"); }

setup "plenty of memory: separate container, limit capped at 768 MB, OK" 2000
"$SCRIPT" > "$T/out" 2>&1; rc=$?
check "exit 0" [ "$rc" = 0 ]
check "result OK" [ "$(state result)" = OK ]
check "limit 768 MB" [ "$(state limit_mb)" = 768 ]
check "docker run with --memory 768m and --memory-swap 768m" run_has "--memory 768m --memory-swap 768m"
check "checkout mounted read-only" run_has ":/app:ro"
check "gems from vendor/bundle" run_has "BUNDLE_PATH=vendor/bundle"
check "rake antweb:export at nice 19" run_has "nice -n 19 bundle exec rake antweb:export\[data/output/antcat.antweb.txt\]"
check "no docker exec" no_exec
check "file written with 36391 lines" [ "$(wc -l < "$T/checkout/data/output/antcat.antweb.txt")" = 36391 ]
check "env file removed" no_env_file

setup "limit sized from MemAvailable: 1600 MB available -> 576 MB" 1600
"$SCRIPT" > "$T/out" 2>&1
check "limit 576 MB" [ "$(state limit_mb)" = 576 ]
check "docker run with --memory 576m" run_has "--memory 576m --memory-swap 576m"

setup "short memory: 1500 MB available leaves 476 MB, under 512: skipped" 1500
"$SCRIPT" > "$T/out" 2>&1; rc=$?
check "exit 1" [ "$rc" = 1 ]
check "result SKIPPED" [ "$(state result)" = SKIPPED ]
check "no container started" eval '! ran_container'

setup "hold file not empty: waits, then skipped" 2000
echo "import running" > "$T/hold"
"$SCRIPT" > "$T/out" 2>&1; rc=$?
check "exit 1" [ "$rc" = 1 ]
check "result SKIPPED" [ "$(state result)" = SKIPPED ]
check "message names the hold file" grep -q "hold file" "$T/out"
check "no container started" eval '! ran_container'

setup "empty hold file does not hold" 2000
: > "$T/hold"
"$SCRIPT" > "$T/out" 2>&1
check "result OK" [ "$(state result)" = OK ]

setup "container killed at its memory limit: ERROR, previous file kept" 2000
echo "old" > "$T/checkout/data/output/antcat.antweb.txt"
FAKE_OOM=true "$SCRIPT" > "$T/out" 2>&1; rc=$?
check "exit 1" [ "$rc" = 1 ]
check "result ERROR" [ "$(state result)" = ERROR ]
check "message says memory limit" grep -q "memory limit" "$T/out"
check "previous file kept" [ "$(cat "$T/checkout/data/output/antcat.antweb.txt")" = old ]

setup "rake fails: ERROR" 2000
FAKE_RC=1 "$SCRIPT" > "$T/out" 2>&1; rc=$?
check "exit 1" [ "$rc" = 1 ]
check "result ERROR" [ "$(state result)" = ERROR ]

setup "short file (AntWeb refuses 29,000 lines or fewer): ERROR" 2000
FAKE_LINES=29000 "$SCRIPT" > "$T/out" 2>&1; rc=$?
check "exit 1" [ "$rc" = 1 ]
check "result ERROR" [ "$(state result)" = ERROR ]

setup "test-run file name is written under data/output" 2000
"$SCRIPT" antcat.antweb.measure.txt > "$T/out" 2>&1
check "file written" [ -s "$T/checkout/data/output/antcat.antweb.measure.txt" ]

setup "file name with a slash is refused" 2000
"$SCRIPT" ../x.txt > "$T/out" 2>&1; rc=$?
check "exit 1" [ "$rc" = 1 ]
check "no container started" eval '! ran_container'

echo
echo "$TESTS tests, $FAILS failed checks"
[ "$FAILS" = 0 ]
