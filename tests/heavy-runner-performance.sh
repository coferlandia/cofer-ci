#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET="$ROOT/scripts/compare-heavy-runners.sh"

fail() { printf 'FAIL  %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS  %s\n' "$*"; }

[[ -f "$TARGET" ]] || fail "missing scripts/compare-heavy-runners.sh"

# shellcheck source=../scripts/compare-heavy-runners.sh
source "$TARGET"

declare -F relative_status >/dev/null || fail "relative_status helper missing"
declare -F all_heavy_runners_idle >/dev/null || fail "idle safety gate missing"
declare -F with_all_heavy_runner_leases >/dev/null || fail "shared runner lease wrapper missing"
declare -F compose_timeout >/dev/null || fail "compose timeout helper missing"

[[ "$(relative_status 100 149 1.50)" == "OK" ]] || fail "relative status flags sub-threshold sample"
[[ "$(relative_status 100 150 1.50)" == "OK" ]] || fail "relative status must allow exact threshold"
[[ "$(relative_status 100 151 1.50)" == "SLOW" ]] || fail "relative status misses material slowdown"
pass "relative classifier is deterministic"

grep -Fq 'with_runner_lease runner-01' "$TARGET" ||
  fail "comparison does not lease runner-01"
grep -Fq 'with_runner_lease runner-02' "$TARGET" ||
  fail "comparison does not lease runner-02"
grep -Fq 'with_runner_lease runner-03' "$TARGET" ||
  fail "comparison does not lease runner-03"
grep -Fq 'runner_activity "$runner"' "$TARGET" ||
  fail "comparison does not fail closed on runner activity"
pass "comparison is serialized against jobs and cleanup"

PROJECT_DIR=/tmp/cofer-ci-test-project
ENV_FILE=/tmp/cofer-ci-test.env
timeout() {
  [[ "$1" == "7" ]] || return 90
  shift
  [[ "$1" == "docker" && "$2" == "compose" ]] || return 91
  [[ "$3" == "--project-directory" && "$4" == "$PROJECT_DIR" ]] || return 92
  [[ "$5" == "--env-file" && "$6" == "$ENV_FILE" ]] || return 93
  [[ "$7" == "ps" ]] || return 94
}
compose_timeout 7 ps || fail "compose timeout does not execute docker compose externally"
unset -f timeout

grep -Fq 'compose_timeout "$CONTROL_TIMEOUT_SECONDS" exec' "$TARGET" ||
  fail "control probes bypass executable compose timeout helper"
grep -Fq 'compose_timeout "$IO_PROBE_TIMEOUT_SECONDS" exec' "$TARGET" ||
  fail "storage probe bypasses executable compose timeout helper"
grep -Fq 'compose_timeout "$POSTGRES_PROBE_TIMEOUT_SECONDS" exec' "$TARGET" ||
  fail "PostgreSQL probe bypasses executable compose timeout helper"
pass "operational probes are time-bounded around executable docker compose"

grep -Fq 'exec -T "$runner" bash -s -- "$file"' "$TARGET" ||
  fail "storage probe must execute explicitly with Bash"
pass "storage probe shell runtime is explicit"

grep -Fq 'POSTGRES_READY_TIMEOUT_SECONDS=20' "$TARGET" ||
  fail "PostgreSQL readiness timeout must be explicit"
grep -Fq 'compose_timeout "$CONTROL_TIMEOUT_SECONDS" exec -T "$runner" \' "$TARGET" ||
  fail "PostgreSQL container start must use the control timeout"
grep -Fq 'compose_timeout "$POSTGRES_READY_TIMEOUT_SECONDS" exec -T "$runner" bash -s -- "$name"' "$TARGET" ||
  fail "PostgreSQL readiness must have its own timeout"
grep -Fq "PostgreSQL init process complete; ready for start up." "$TARGET" ||
  fail "PostgreSQL readiness must wait for official init-complete marker"
grep -Fq 'stable=$((stable + 1))' "$TARGET" ||
  fail "PostgreSQL readiness must require stable final-server readiness"

marker_scan_count="$(grep -Fc 'docker logs "$name" 2>&1 | grep -F "$marker" >/dev/null' "$TARGET" || true)"
[[ "$marker_scan_count" -eq 2 ]] ||
  fail "PostgreSQL init marker scans must consume docker logs fully under pipefail"
if grep -Fq 'docker logs "$name" 2>&1 | grep -Fq "$marker"' "$TARGET"; then
  fail "PostgreSQL init marker scan still permits grep -q SIGPIPE under pipefail"
fi
grep -Fq 'compose_timeout "$POSTGRES_PROBE_TIMEOUT_SECONDS" exec -T "$runner" bash -s -- "$name"' "$TARGET" ||
  fail "PostgreSQL workload must have its own timeout"
declare -F postgres_probe_cleanup >/dev/null ||
  fail "PostgreSQL probe cleanup helper missing"
pass "PostgreSQL startup, readiness and workload are independently bounded"

grep -Fq 'pgvector/pgvector:pg16' "$TARGET" ||
  fail "default PostgreSQL probe does not match the consumer image"
grep -Fq 'docker image inspect "$POSTGRES_IMAGE"' "$TARGET" ||
  fail "PostgreSQL probe does not require a locally cached image"
grep -Fq 'pg_isready' "$TARGET" ||
  fail "PostgreSQL probe does not wait for readiness"
grep -Fq 'generate_series(1, 100000)' "$TARGET" ||
  fail "PostgreSQL probe is not representative of the 100k-row latency surface"
grep -Fq 'docker exec -i "$name" psql -v ON_ERROR_STOP=1' "$TARGET" ||
  fail "PostgreSQL setup SQL must keep docker exec stdin open"
if grep -Eq 'docker[[:space:]]+pull' "$TARGET"; then
  fail "comparison must not pull images inside the timed/safety-critical probe"
fi
pass "PostgreSQL probe is bounded and cache-only"

grep -Fq 'cpu.stat' "$TARGET" || fail "CPU throttling evidence missing"
grep -Fq 'memory.events' "$TARGET" || fail "memory cgroup evidence missing"
grep -Fq '/cache/tmp' "$TARGET" || fail "runner storage latency probe missing"
pass "comparison records requested infrastructure evidence"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin"

cat > "$tmp/bin/dd" <<'FAKE_DD'
#!/usr/bin/env bash
exit 0
FAKE_DD

cat > "$tmp/bin/docker" <<'FAKE_DOCKER'
#!/usr/bin/env bash
set -Eeuo pipefail

log="${FAKE_DOCKER_LOG:?}"
printf '%s\n' "$*" >> "$log"

case "${1:-}" in
  run)
    shift
    name=""
    while (( $# )); do
      case "$1" in
        --name)
          name="${2:-}"
          shift 2
          ;;
        *)
          shift
          ;;
      esac
    done
    [[ "$name" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*$ ]] || {
      printf 'invalid fake container name: %s\n' "$name" >&2
      exit 125
    }
    printf 'fake-container-id\n'
    ;;
  logs)
    printf '%s\n' 'PostgreSQL init process complete; ready for start up.'
    exit 0
    ;;
  exec|rm)
    exit 0
    ;;
  *)
    exit 0
    ;;
esac
FAKE_DOCKER

chmod +x "$tmp/bin/dd" "$tmp/bin/docker"

real_path="$PATH"
export FAKE_DOCKER_LOG="$tmp/docker.log"
: > "$FAKE_DOCKER_LOG"
PATH="$tmp/bin:$PATH"

compose_timeout() {
  local seconds="$1"
  shift
  [[ "$1" == exec && "$2" == -T ]] || return 96
  shift 3
  timeout "$seconds" "$@"
}

io_ms="$(io_probe_ms runner-01)" ||
  fail "storage probe body does not execute under the test harness"
[[ "$io_ms" =~ ^[0-9]+$ ]] ||
  fail "storage probe did not return numeric milliseconds"

pg_ms="$(postgres_probe_ms runner-01)" ||
  fail "PostgreSQL probe lifecycle does not execute under the test harness"
[[ "$pg_ms" =~ ^[0-9]+$ ]] ||
  fail "PostgreSQL probe did not return numeric milliseconds"
grep -Fq 'run -d --rm --name coferlandia-parity-pg-01-' "$FAKE_DOCKER_LOG" ||
  fail "PostgreSQL probe did not start a disposable container"
grep -Fq 'logs coferlandia-parity-pg-01-' "$FAKE_DOCKER_LOG" ||
  fail "PostgreSQL probe did not wait for init-complete log marker"
grep -Fq 'exec coferlandia-parity-pg-01-' "$FAKE_DOCKER_LOG" ||
  fail "PostgreSQL probe did not execute final readiness/workload commands"
grep -Fq 'rm -f coferlandia-parity-pg-01-' "$FAKE_DOCKER_LOG" ||
  fail "PostgreSQL probe did not clean up its disposable container"

PATH="$real_path"
pass "timed probe bodies execute with valid identifiers and cleanup"

printf '\nheavy runner performance tests passed\n'
