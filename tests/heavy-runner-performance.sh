#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET="$ROOT/scripts/compare-heavy-runners.sh"

fail() { printf 'FAIL  %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS  %s\n' "$*"; }

[[ -f "$TARGET" ]] || fail "missing scripts/compare-heavy-runners.sh"

# shellcheck source=../scripts/compare-heavy-runners.sh
source "$TARGET"

declare -F median_ms >/dev/null || fail "median_ms helper missing"
declare -F relative_status >/dev/null || fail "relative_status helper missing"
declare -F all_heavy_runners_idle >/dev/null || fail "idle safety gate missing"
declare -F with_all_heavy_runner_leases >/dev/null || fail "shared runner lease wrapper missing"

[[ "$(median_ms 30 10 20)" == "20" ]] || fail "median_ms does not sort samples"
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

grep -Fq 'SAMPLES=1' "$TARGET" ||
  fail "default comparison must stay bounded to one interleaved round"
grep -Fq 'timeout "$IO_PROBE_TIMEOUT_SECONDS"' "$TARGET" ||
  fail "storage probe has no execution timeout"
grep -Fq 'timeout "$POSTGRES_PROBE_TIMEOUT_SECONDS"' "$TARGET" ||
  fail "PostgreSQL probe has no execution timeout"
pass "operational probes are time-bounded under runner leases"

grep -Fq 'pgvector/pgvector:pg16' "$TARGET" ||
  fail "default PostgreSQL probe does not match the consumer image"
grep -Fq 'docker image inspect "$POSTGRES_IMAGE"' "$TARGET" ||
  fail "PostgreSQL probe does not require a locally cached image"
grep -Fq 'pg_isready' "$TARGET" ||
  fail "PostgreSQL probe does not wait for readiness"
grep -Fq 'generate_series(1, 100000)' "$TARGET" ||
  fail "PostgreSQL probe is not representative of the 100k-row latency surface"
if grep -Eq 'docker[[:space:]]+pull' "$TARGET"; then
  fail "comparison must not pull images inside the timed/safety-critical probe"
fi
pass "PostgreSQL probe is bounded and cache-only"

grep -Fq 'cpu.stat' "$TARGET" || fail "CPU throttling evidence missing"
grep -Fq 'memory.events' "$TARGET" || fail "memory cgroup evidence missing"
grep -Fq '/cache/tmp' "$TARGET" || fail "runner storage latency probe missing"
pass "comparison records requested infrastructure evidence"

printf '\nheavy runner performance tests passed\n'
